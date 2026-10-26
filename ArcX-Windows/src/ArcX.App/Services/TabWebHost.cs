using System.Globalization;
using ArcX.ViewModels;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.Web.WebView2.Core;
using Windows.Graphics.Imaging;
using Windows.Storage.Streams;

namespace ArcX.Services;

/// <summary>Callbacks from a tab's web content into the browser view model.</summary>
public interface IWebHostEvents
{
    void HostNavigated(TabViewModel tab, string url, string title);
    void HostPageLoaded(TabViewModel tab);
    Task HostNewWindowAsync(TabViewModel opener, CoreWebView2NewWindowRequestedEventArgs args);
    void HostDownloadStarting(TabViewModel tab, CoreWebView2DownloadStartingEventArgs args);
    void HostCloseRequested(TabViewModel tab);
    void HostFullScreenChanged(TabViewModel tab, bool isFullScreen);
    void HostFindChanged(TabViewModel tab);
    void HostProcessFailed(TabViewModel tab, CoreWebView2ProcessFailedKind kind);
}

/// <summary>Places WebView2 controls in the window. Implemented by MainWindow.</summary>
public interface IWebViewPresenter
{
    void AddView(WebView2 view);
    void RemoveView(WebView2 view);
}

/// <summary>Wraps one tab's WebView2: creation in the space's profile, event wiring, content
/// blocking, find, zoom, snapshots, suspend/resume and disposal.</summary>
public sealed class TabWebHost
{
    private readonly WebContentService _service;
    private readonly IWebHostEvents _events;
    private readonly IWebViewPresenter _presenter;
    private string? _pendingNavigation;
    private bool _blockingFiltersAdded;
    private bool _disposed;

    private TabWebHost(WebContentService service, TabViewModel tab, IWebHostEvents events, IWebViewPresenter presenter)
    {
        _service = service;
        _events = events;
        _presenter = presenter;
        Tab = tab;
        View = new WebView2
        {
            Visibility = Visibility.Collapsed,
            HorizontalAlignment = HorizontalAlignment.Stretch,
            VerticalAlignment = VerticalAlignment.Stretch,
        };
    }

    public TabViewModel Tab { get; }
    public WebView2 View { get; }
    public CoreWebView2? Core => View.CoreWebView2;
    public bool IsReady => Core is not null && !_disposed;

    public string? CurrentUrl
    {
        get
        {
            try
            {
                var source = Core?.Source;
                return string.IsNullOrEmpty(source) || source == "about:blank" ? null : source;
            }
            catch (Exception) { return null; }
        }
    }

    public bool IsPlayingAudio
    {
        get
        {
            try { return Core?.IsDocumentPlayingAudio ?? false; }
            catch (Exception) { return false; }
        }
    }

    public static async Task<TabWebHost> CreateAsync(WebContentService service, TabViewModel tab, string profileName,
                                                     IWebHostEvents events, IWebViewPresenter presenter)
    {
        var host = new TabWebHost(service, tab, events, presenter);
        presenter.AddView(host.View);
        try
        {
            var env = await service.GetEnvironmentAsync();
            var options = await service.ControllerOptionsAsync(profileName);
            await host.View.EnsureCoreWebView2Async(env, options);
        }
        catch
        {
            presenter.RemoveView(host.View);
            throw;
        }
        host.Configure();
        service.LiveHosts.Add(host);
        return host;
    }

    private void Configure()
    {
        var core = Core!;
        var settings = core.Settings;
        settings.AreDevToolsEnabled = true;
        settings.IsStatusBarEnabled = true;
        settings.IsSwipeNavigationEnabled = true;
        settings.IsZoomControlEnabled = true;
        settings.AreBrowserAcceleratorKeysEnabled = true;

        core.NavigationStarting += OnNavigationStarting;
        core.ContentLoading += (_, _) => Tab.Progress = 0.6;
        core.NavigationCompleted += OnNavigationCompleted;
        core.SourceChanged += (_, _) => { if (CurrentUrl is { } url) Tab.Url = url; };
        core.HistoryChanged += (_, _) => UpdateHistoryState();
        core.DocumentTitleChanged += (_, _) => Tab.Title = core.DocumentTitle ?? "";
        core.FaviconChanged += (_, _) => Tab.FaviconUrl = string.IsNullOrEmpty(core.FaviconUri) ? null : core.FaviconUri;
        core.IsDocumentPlayingAudioChanged += (_, _) => Tab.IsPlayingAudio = core.IsDocumentPlayingAudio;
        core.IsMutedChanged += (_, _) => Tab.IsMuted = core.IsMuted;
        core.NewWindowRequested += OnNewWindowRequested;
        core.DownloadStarting += (_, e) => _events.HostDownloadStarting(Tab, e);
        core.WindowCloseRequested += (_, _) => _events.HostCloseRequested(Tab);
        core.ContainsFullScreenElementChanged += (_, _) => _events.HostFullScreenChanged(Tab, core.ContainsFullScreenElement);
        core.ProcessFailed += (_, e) => _events.HostProcessFailed(Tab, e.ProcessFailedKind);
        core.WebResourceRequested += OnWebResourceRequested;
        core.Find.MatchCountChanged += (_, _) => _events.HostFindChanged(Tab);
        core.Find.ActiveMatchIndexChanged += (_, _) => _events.HostFindChanged(Tab);

        if (_service.Settings.ContentBlockingEnabled) ApplyBlockingFilters(true);
        Tab.IsMuted = core.IsMuted;
    }

    // MARK: Navigation

    public void Navigate(string url)
    {
        if (!IsReady) return;
        try { Core!.Navigate(url); }
        catch (ArgumentException) { Core!.Navigate("about:blank"); }
    }

    public void GoBack() { if (IsReady && Core!.CanGoBack) Core.GoBack(); }
    public void GoForward() { if (IsReady && Core!.CanGoForward) Core.GoForward(); }
    public void Reload() { if (IsReady) Core!.Reload(); }
    public void Stop() { if (IsReady) Core!.Stop(); }

    public void SetMuted(bool muted) { if (IsReady) Core!.IsMuted = muted; }

    public void OpenDevTools() { if (IsReady) Core!.OpenDevToolsWindow(); }

    private void OnNavigationStarting(CoreWebView2 sender, CoreWebView2NavigationStartingEventArgs e)
    {
        _pendingNavigation = e.Uri;
        Tab.IsLoading = true;
        Tab.Progress = 0.15;
    }

    private void OnNavigationCompleted(CoreWebView2 sender, CoreWebView2NavigationCompletedEventArgs e)
    {
        _pendingNavigation = null;
        Tab.IsLoading = false;
        Tab.Progress = 1;
        Tab.ShowSnapshotOverlay = false;
        UpdateHistoryState();
        if (Math.Abs(Tab.Zoom - 1) > 0.001) _ = ApplyZoomAsync(Tab.Zoom);
        if (e.IsSuccess && CurrentUrl is { } url)
        {
            _events.HostNavigated(Tab, url, sender.DocumentTitle ?? "");
            _events.HostPageLoaded(Tab);
        }
    }

    private void UpdateHistoryState()
    {
        if (!IsReady) return;
        Tab.CanGoBack = Core!.CanGoBack;
        Tab.CanGoForward = Core.CanGoForward;
    }

    private async void OnNewWindowRequested(CoreWebView2 sender, CoreWebView2NewWindowRequestedEventArgs e)
    {
        var deferral = e.GetDeferral();
        try { await _events.HostNewWindowAsync(Tab, e); }
        finally { deferral.Complete(); }
    }

    // MARK: Content blocking (WebResourceRequested; no injected JavaScript)

    public void ApplyBlockingFilters(bool enabled)
    {
        if (!IsReady || enabled == _blockingFiltersAdded) return;
        foreach (var filter in _service.BlockList.WebView2Filters())
        {
            if (enabled)
                Core!.AddWebResourceRequestedFilter(filter, CoreWebView2WebResourceContext.All, CoreWebView2WebResourceRequestSourceKinds.All);
            else
                Core!.RemoveWebResourceRequestedFilter(filter, CoreWebView2WebResourceContext.All, CoreWebView2WebResourceRequestSourceKinds.All);
        }
        _blockingFiltersAdded = enabled;
    }

    private void OnWebResourceRequested(CoreWebView2 sender, CoreWebView2WebResourceRequestedEventArgs e)
    {
        if (!_blockingFiltersAdded) return;
        var uri = e.Request.Uri;
        // A top-level navigation to a listed site (typed or clicked) is first-party: allow it.
        if (e.ResourceContext == CoreWebView2WebResourceContext.Document && uri == _pendingNavigation) return;
        if (!_service.BlockList.ShouldBlock(uri, CurrentUrl ?? _pendingNavigation)) return;
        e.Response = sender.Environment.CreateWebResourceResponse(null, 403, "Blocked by ArcX", "Content-Type: text/plain");
        Tab.BlockedRequests++;
        _service.BlockedTotal++;
    }

    // MARK: Zoom
    // The WinUI 3 WebView2 control does not expose the controller's ZoomFactor, so ArcX zooms the
    // page with CSS zoom (re-applied after each navigation). Ctrl+mouse wheel still uses the
    // engine's native zoom.

    public async Task ApplyZoomAsync(double zoom)
    {
        if (!IsReady) return;
        var value = zoom.ToString("0.###", CultureInfo.InvariantCulture);
        try { await Core!.ExecuteScriptAsync($"document.documentElement.style.zoom = '{value}';"); }
        catch (Exception) { }
    }

    // MARK: Find

    public async Task FindAsync(string term)
    {
        if (!IsReady) return;
        if (string.IsNullOrEmpty(term))
        {
            Core!.Find.Stop();
            return;
        }
        var options = Core!.Environment.CreateFindOptions();
        options.FindTerm = term;
        options.IsCaseSensitive = false;
        options.ShouldHighlightAllMatches = true;
        options.SuppressDefaultFindDialog = true;
        try { await Core.Find.StartAsync(options); }
        catch (Exception) { }
    }

    public void FindNext() { if (IsReady) Core!.Find.FindNext(); }
    public void FindPrevious() { if (IsReady) Core!.Find.FindPrevious(); }
    public void StopFind() { if (IsReady) Core!.Find.Stop(); }
    public int FindMatchCount => IsReady ? Core!.Find.MatchCount : 0;
    public int FindActiveIndex => IsReady ? Core!.Find.ActiveMatchIndex : -1;

    // MARK: Snapshots

    /// <summary>JPEG snapshot scaled to 700 px wide (like the macOS build), or null if capture failed.</summary>
    public async Task<byte[]?> CaptureSnapshotAsync()
    {
        if (!IsReady || View.ActualWidth < 1) return null;
        try
        {
            using var raw = new InMemoryRandomAccessStream();
            await Core!.CapturePreviewAsync(CoreWebView2CapturePreviewImageFormat.Jpeg, raw);
            raw.Seek(0);
            var decoder = await BitmapDecoder.CreateAsync(raw);
            if (decoder.PixelWidth == 0) return null;

            var width = Math.Min(700u, decoder.PixelWidth);
            var transform = new BitmapTransform
            {
                ScaledWidth = width,
                ScaledHeight = (uint)Math.Max(1, decoder.PixelHeight * (double)width / decoder.PixelWidth),
                InterpolationMode = BitmapInterpolationMode.Fant,
            };
            using var bitmap = await decoder.GetSoftwareBitmapAsync(BitmapPixelFormat.Bgra8, BitmapAlphaMode.Ignore, transform,
                ExifOrientationMode.IgnoreExifOrientation, ColorManagementMode.DoNotColorManage);

            using var output = new InMemoryRandomAccessStream();
            var properties = new BitmapPropertySet { ["ImageQuality"] = new BitmapTypedValue(0.6f, Windows.Foundation.PropertyType.Single) };
            var encoder = await BitmapEncoder.CreateAsync(BitmapEncoder.JpegEncoderId, output, properties);
            encoder.SetSoftwareBitmap(bitmap);
            await encoder.FlushAsync();

            var bytes = new byte[output.Size];
            output.Seek(0);
            using var reader = new DataReader(output.GetInputStreamAt(0));
            await reader.LoadAsync((uint)output.Size);
            reader.ReadBytes(bytes);
            return bytes;
        }
        catch (Exception)
        {
            return null;
        }
    }

    // MARK: Sleep

    /// <summary>Suspends the renderer (TrySuspendAsync needs the WebView2 to be hidden).</summary>
    public async Task<bool> TrySuspendAsync()
    {
        if (!IsReady) return false;
        try
        {
            if (Core!.IsSuspended) return true;
            Core.MemoryUsageTargetLevel = CoreWebView2MemoryUsageTargetLevel.Low;
            return await Core.TrySuspendAsync();
        }
        catch (Exception)
        {
            // Throws if the WebView2 is still visible; the tab simply stays awake.
            return false;
        }
    }

    public void Resume()
    {
        if (!IsReady) return;
        try
        {
            Core!.MemoryUsageTargetLevel = CoreWebView2MemoryUsageTargetLevel.Normal;
            if (Core.IsSuspended) Core.Resume();
        }
        catch (Exception) { }
    }

    public bool IsSuspended
    {
        get
        {
            try { return IsReady && Core!.IsSuspended; }
            catch (Exception) { return false; }
        }
    }

    public uint MainFrameId
    {
        get
        {
            try { return IsReady ? Core!.FrameId : 0; }
            catch (Exception) { return 0; }
        }
    }

    public string? ProfilePath
    {
        get
        {
            try { return IsReady ? Core!.Profile.ProfilePath : null; }
            catch (Exception) { return null; }
        }
    }

    /// <summary>Destroys the WebView2. Its renderer processes exit once no other tab shares them.</summary>
    public void Dispose()
    {
        if (_disposed) return;
        _disposed = true;
        _service.LiveHosts.Remove(this);
        try { Core?.Stop(); }
        catch (Exception) { }
        _presenter.RemoveView(View);
        try { View.Close(); }
        catch (Exception) { }
    }
}
