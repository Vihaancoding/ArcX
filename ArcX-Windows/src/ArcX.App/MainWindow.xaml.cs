using ArcX.Core.Models;
using ArcX.Core.Services;
using ArcX.Services;
using ArcX.Themes;
using ArcX.ViewModels;
using ArcX.Views;
using Microsoft.UI;
using Microsoft.UI.Composition.SystemBackdrops;
using Microsoft.UI.Input;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Windows.ApplicationModel.DataTransfer;
using Windows.System;

namespace ArcX;

/// <summary>The browser window: Mica backdrop, custom title bar, sidebar, content panel with
/// web views, command bar overlay and keyboard shortcuts.</summary>
public sealed partial class MainWindow : Window, IBrowserShell
{
    private const double WideSidebar = 264;
    private const double MediumSidebar = 236;
    private const double OverlayBreakpoint = 860;
    private const double WideBreakpoint = 1200;

    private readonly DispatcherQueueTimerHolder _peekTimer;
    private readonly DispatcherQueueTimerHolder _toastTimer;
    private LibraryWindow? _library;
    private MemoryWindow? _memory;
    private bool _dialogOpen;
    private bool _started;
    private bool _peeking;

    public MainWindow(BrowserViewModel viewModel)
    {
        ViewModel = viewModel;
        InitializeComponent();

        AppWindow.SetIcon(Path.Combine(AppContext.BaseDirectory, "Assets", "ArcX.ico"));
        AppWindow.Resize(new Windows.Graphics.SizeInt32(1440, 920));
        ConfigureBackdrop();
        ConfigureTitleBar();
        ApplyTheme();

        Sidebar.Initialize(viewModel, this);
        StartPage.Initialize(viewModel);
        CommandBarLayer.Initialize(viewModel.CommandBar);

        _peekTimer = new DispatcherQueueTimerHolder(DispatcherQueue, TimeSpan.FromMilliseconds(350), HidePeek);
        _toastTimer = new DispatcherQueueTimerHolder(DispatcherQueue, TimeSpan.FromSeconds(2.2), () => Toast.Visibility = Visibility.Collapsed);

        viewModel.Attach(this);
        viewModel.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName is nameof(BrowserViewModel.IsSidebarVisible) or nameof(BrowserViewModel.IsFullScreen)) UpdateSidebarLayout();
        };
        viewModel.SettingsChanged += (_, _) => ApplyTheme();
        viewModel.DownloadStarted += (_, _) => ShowToast("Download started · Ctrl+J shows downloads");
        viewModel.WebViewFailed += (_, message) => _ = ShowWebViewErrorAsync(message);
        viewModel.CommandBar.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName == nameof(CommandBarViewModel.IsOpen) && !viewModel.CommandBar.IsOpen) FocusContent();
        };
        viewModel.Find.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName == nameof(FindViewModel.FocusToken)) FindBox.Focus(FocusState.Programmatic);
        };

        Root.SizeChanged += (_, _) =>
        {
            UpdateSidebarLayout();
            UpdateTitleBarRegions();
        };
        Root.ActualThemeChanged += (_, _) => UpdateCaptionButtonColors();
        NavButtons.SizeChanged += (_, _) => UpdateTitleBarRegions();
        Activated += OnActivated;
        VisibilityChanged += (_, e) => viewModel.Sleep.SetWindowVisible(e.Visible);
        AppWindow.Changed += (_, e) =>
        {
            if ((e.DidPresenterChange || e.DidSizeChange) && AppWindow.Presenter is OverlappedPresenter p)
                viewModel.Sleep.SetWindowVisible(p.State != OverlappedPresenterState.Minimized);
        };
        Closed += (_, _) =>
        {
            viewModel.SaveNow();
            _library?.Close();
            _memory?.Close();
        };

        RegisterShortcuts();
    }

    public BrowserViewModel ViewModel { get; }

    private void OnActivated(object sender, WindowActivatedEventArgs args)
    {
        if (_started) return;
        _started = true;
        ViewModel.Start();
        ViewModel.Sleep.SetWindowVisible(true);
        UpdateSidebarLayout();
        UpdateTitleBarRegions();
        if (WebContentService.RuntimeVersion() is null) _ = ShowWebViewErrorAsync("The Microsoft Edge WebView2 Runtime is not installed.");
    }

    // MARK: Window chrome

    private void ConfigureBackdrop()
    {
        if (MicaController.IsSupported())
            SystemBackdrop = new MicaBackdrop { Kind = MicaKind.Base };
        else if (DesktopAcrylicController.IsSupported())
            SystemBackdrop = new DesktopAcrylicBackdrop();
        else
            Root.Background = Helpers.Ui.Resource<Brush>("ArcWindowFallbackBrush", new SolidColorBrush(Colors.WhiteSmoke));
    }

    private void ConfigureTitleBar()
    {
        ExtendsContentIntoTitleBar = true;
        SetTitleBar(TitleBar);
        AppWindow.TitleBar.PreferredHeightOption = TitleBarHeightOption.Standard;
        AppWindow.TitleBar.ButtonBackgroundColor = Colors.Transparent;
        AppWindow.TitleBar.ButtonInactiveBackgroundColor = Colors.Transparent;
        UpdateCaptionButtonColors();
    }

    private void UpdateCaptionButtonColors()
    {
        var dark = Root.ActualTheme == ElementTheme.Dark;
        var foreground = dark ? Windows.UI.Color.FromArgb(255, 0xED, 0xED, 0xED) : Windows.UI.Color.FromArgb(255, 0x1F, 0x1F, 0x1F);
        AppWindow.TitleBar.ButtonForegroundColor = foreground;
        AppWindow.TitleBar.ButtonHoverBackgroundColor = dark ? Windows.UI.Color.FromArgb(0x1A, 255, 255, 255) : Windows.UI.Color.FromArgb(0x13, 0, 0, 0);
        AppWindow.TitleBar.ButtonHoverForegroundColor = foreground;
        AppWindow.TitleBar.ButtonInactiveForegroundColor = dark ? Windows.UI.Color.FromArgb(255, 0x73, 0x73, 0x73) : Windows.UI.Color.FromArgb(255, 0x9E, 0x9E, 0x9E);
    }

    /// <summary>The title bar strip drags the window; the navigation buttons stay clickable.</summary>
    private void UpdateTitleBarRegions()
    {
        if (Root.XamlRoot is null || NavButtons.ActualWidth < 1) return;
        var scale = Root.XamlRoot.RasterizationScale;
        var bounds = NavButtons.TransformToVisual(null).TransformBounds(new Windows.Foundation.Rect(0, 0, NavButtons.ActualWidth, NavButtons.ActualHeight));
        var rect = new Windows.Graphics.RectInt32(
            (int)Math.Round(bounds.X * scale), (int)Math.Round(bounds.Y * scale),
            (int)Math.Round(bounds.Width * scale), (int)Math.Round(bounds.Height * scale));
        var source = InputNonClientPointerSource.GetForWindowId(AppWindow.Id);
        source.SetRegionRects(NonClientRegionKind.Passthrough, new[] { rect });
    }

    private void ApplyTheme()
    {
        Root.RequestedTheme = ViewModel.Settings.Theme switch
        {
            AppTheme.Light => ElementTheme.Light,
            AppTheme.Dark => ElementTheme.Dark,
            _ => ElementTheme.Default,
        };
        UpdateCaptionButtonColors();
    }

    // MARK: Responsive sidebar
    // Wide windows get a 264 px sidebar and medium ones 236 px. Below 860 px (or when hidden with
    // Ctrl+S) it becomes a hover overlay from the left edge.

    private void UpdateSidebarLayout()
    {
        var width = Root.ActualWidth;
        if (width < 1) return;
        var sidebarWidth = width >= WideBreakpoint ? WideSidebar : MediumSidebar;
        var fullScreen = ViewModel.IsFullScreen;
        var docked = ViewModel.IsSidebarVisible && width >= OverlayBreakpoint && !fullScreen;

        TitleRow.Height = new GridLength(fullScreen ? 0 : 40);
        TitleBar.Visibility = fullScreen ? Visibility.Collapsed : Visibility.Visible;
        SidebarColumn.Width = new GridLength(docked ? sidebarWidth : 0);
        PeekHost.Width = sidebarWidth;
        PeekEdge.Visibility = docked || fullScreen ? Visibility.Collapsed : Visibility.Visible;
        ContentFrame.Margin = fullScreen ? new Thickness(0) : docked ? new Thickness(0, 0, 8, 8) : new Thickness(8, 0, 8, 8);
        ContentFrame.CornerRadius = fullScreen ? new CornerRadius(0) : Helpers.Ui.Resource("RadiusPanel", new CornerRadius(12));
        ContentFrame.BorderThickness = new Thickness(fullScreen ? 0 : 1);
        if (docked && _peeking) HidePeek();
    }

    private void OnPeekEdgeEntered(object sender, PointerRoutedEventArgs e)
    {
        if (_peeking) return;
        _peeking = true;
        SidebarHost.Child = null;
        PeekHost.Child = Sidebar;
        PeekHost.Visibility = Visibility.Visible;
        Motion.SlideIn(PeekHost, -24);
    }

    private void OnPeekExited(object sender, PointerRoutedEventArgs e) => _peekTimer.Restart();

    private void HidePeek()
    {
        if (!_peeking || Sidebar.HasOpenFlyout) return;
        _peeking = false;
        PeekHost.Visibility = Visibility.Collapsed;
        PeekHost.Child = null;
        SidebarHost.Child = Sidebar;
    }

    // MARK: IBrowserShell

    public void AddView(WebView2 view)
    {
        // Visible but underneath everything while it initializes; ShowWebViews places it once ready.
        Grid.SetColumn(view, 0);
        Canvas.SetZIndex(view, -1);
        view.Visibility = Visibility.Visible;
        WebArea.Children.Insert(0, view);
    }

    public void RemoveView(WebView2 view) => WebArea.Children.Remove(view);

    public void ShowWebViews(TabViewModel? primary, TabViewModel? split, TabViewModel? lingering)
    {
        var isSplit = split?.Host is not null && primary is not null;
        SplitterColumn.Width = new GridLength(isSplit ? 9 : 0);
        SplitColumn.Width = isSplit ? new GridLength(1, GridUnitType.Star) : new GridLength(0);
        Splitter.Visibility = isSplit ? Visibility.Visible : Visibility.Collapsed;

        foreach (var host in ViewModel.Web.LiveHosts)
        {
            var view = host.View;
            if (host.Tab == primary)
            {
                Grid.SetColumn(view, 0);
                Canvas.SetZIndex(view, 2);
                view.Visibility = Visibility.Visible;
            }
            else if (isSplit && host.Tab == split)
            {
                Grid.SetColumn(view, 2);
                Canvas.SetZIndex(view, 2);
                view.Visibility = Visibility.Visible;
            }
            else if (host.Tab == lingering)
            {
                Grid.SetColumn(view, 0);
                Canvas.SetZIndex(view, 1);
                view.Visibility = Visibility.Visible;
            }
            else
            {
                Canvas.SetZIndex(view, 0);
                view.Visibility = Visibility.Collapsed;
            }
        }
    }

    public void SpaceChanged(int direction) => Sidebar.AnimateSpaceChange(direction);

    public void ShowLibrary(string section)
    {
        _library ??= CreateLibrary();
        _library.Show(section);
    }

    private LibraryWindow CreateLibrary()
    {
        var window = new LibraryWindow(ViewModel);
        window.Closed += (_, _) => _library = null;
        return window;
    }

    public void ShowMemory()
    {
        if (_memory is null)
        {
            _memory = new MemoryWindow(ViewModel.Memory);
            _memory.Closed += (_, _) => _memory = null;
        }
        _memory.Activate();
        _ = ViewModel.Memory.RefreshAsync();
    }

    public void ShowSettings() => _ = ShowDialogAsync(new SettingsDialog(new SettingsViewModel(ViewModel)));

    public void EditSpace(SpaceViewModel? space) => _ = ShowDialogAsync(new SpaceEditorDialog(ViewModel, space));

    public void ShowArcImport() => _ = ShowDialogAsync(new ArcImportDialog(ViewModel, this));

    public void SetFullScreen(bool fullScreen)
    {
        AppWindow.SetPresenter(fullScreen ? AppWindowPresenterKind.FullScreen : AppWindowPresenterKind.Overlapped);
        UpdateSidebarLayout();
    }

    public void CopyText(string text)
    {
        var package = new DataPackage();
        package.SetText(text);
        Clipboard.SetContent(package);
        ShowToast("Link copied");
    }

    public void CloseWindow() => Close();

    private async Task ShowDialogAsync(ContentDialog dialog)
    {
        if (_dialogOpen || Root.XamlRoot is null) return;
        _dialogOpen = true;
        try
        {
            dialog.XamlRoot = Root.XamlRoot;
            dialog.RequestedTheme = Root.ActualTheme;
            await dialog.ShowAsync();
        }
        finally
        {
            _dialogOpen = false;
        }
    }

    private async Task ShowWebViewErrorAsync(string message)
    {
        var dialog = new ContentDialog
        {
            Title = "WebView2 couldn't start",
            Content = message + "\n\nArcX shows web pages with the free Microsoft Edge WebView2 Runtime. " +
                      "It is part of Windows 11; on Windows 10 install the Evergreen runtime from " +
                      "https://developer.microsoft.com/microsoft-edge/webview2/ and restart ArcX.",
            CloseButtonText = "OK",
        };
        await ShowDialogAsync(dialog);
    }

    private void ShowToast(string text)
    {
        ToastText.Text = text;
        Toast.Visibility = Visibility.Visible;
        Motion.PopIn(Toast);
        _toastTimer.Restart();
    }

    private void FocusContent()
    {
        if (ViewModel.SelectedTab?.Host?.View is { } view) view.Focus(FocusState.Programmatic);
        else StartPage.FocusSearch();
    }

    // MARK: Title bar buttons and find bar

    private void OnToggleSidebar(object sender, RoutedEventArgs e) => ViewModel.ToggleSidebar();
    private void OnBack(object sender, RoutedEventArgs e) => ViewModel.GoBack();
    private void OnForward(object sender, RoutedEventArgs e) => ViewModel.GoForward();

    private void OnReload(object sender, RoutedEventArgs e)
    {
        if (ViewModel.SelectedTab?.IsLoading == true) ViewModel.StopLoading();
        else ViewModel.Reload();
    }

    private void OnFindKeyDown(object sender, KeyRoutedEventArgs e)
    {
        var shift = InputKeyboardSource.GetKeyStateForCurrentThread(VirtualKey.Shift).HasFlag(Windows.UI.Core.CoreVirtualKeyStates.Down);
        switch (e.Key)
        {
            case VirtualKey.Enter:
                if (shift) ViewModel.Find.Previous(); else ViewModel.Find.Next();
                e.Handled = true;
                break;
            case VirtualKey.Escape:
                ViewModel.Find.Hide();
                FocusContent();
                e.Handled = true;
                break;
        }
    }

    private void OnFindPrevious(object sender, RoutedEventArgs e) => ViewModel.Find.Previous();
    private void OnFindNext(object sender, RoutedEventArgs e) => ViewModel.Find.Next();

    private void OnFindClose(object sender, RoutedEventArgs e)
    {
        ViewModel.Find.Hide();
        FocusContent();
    }

    // MARK: Keyboard shortcuts

    private void RegisterShortcuts()
    {
        const VirtualKeyModifiers ctrl = VirtualKeyModifiers.Control;
        const VirtualKeyModifiers shift = VirtualKeyModifiers.Shift;
        const VirtualKeyModifiers alt = VirtualKeyModifiers.Menu;
        const VirtualKey plus = (VirtualKey)187, minus = (VirtualKey)189, comma = (VirtualKey)188;
        const VirtualKey openBracket = (VirtualKey)219, closeBracket = (VirtualKey)221;
        var vm = ViewModel;

        Add(VirtualKey.T, ctrl, () => vm.CommandBar.Open(newTab: true));
        Add(VirtualKey.L, ctrl, () => vm.CommandBar.Open(newTab: false));
        Add(VirtualKey.K, ctrl, () => vm.CommandBar.Open(newTab: false));
        Add(VirtualKey.P, ctrl | shift, () => vm.CommandBar.Open(newTab: false, CommandScope.Spaces));
        Add(VirtualKey.W, ctrl, vm.CloseSelectedTab);
        Add(VirtualKey.T, ctrl | shift, vm.ReopenClosedTab);
        Add(VirtualKey.Tab, ctrl, () => vm.SelectAdjacentTab(1));
        Add(VirtualKey.Tab, ctrl | shift, () => vm.SelectAdjacentTab(-1));
        Add(VirtualKey.PageDown, ctrl, () => vm.SelectAdjacentTab(1));
        Add(VirtualKey.PageUp, ctrl, () => vm.SelectAdjacentTab(-1));
        for (var i = 0; i < 9; i++)
        {
            var index = i;
            Add(VirtualKey.Number1 + i, ctrl, () => vm.SelectTab(index));
            Add(VirtualKey.Number1 + i, alt, () => vm.SelectSpace(index));
        }
        Add(VirtualKey.Right, ctrl | alt, () => vm.SelectAdjacentSpace(1));
        Add(VirtualKey.Left, ctrl | alt, () => vm.SelectAdjacentSpace(-1));
        Add(VirtualKey.S, ctrl, vm.ToggleSidebar);
        Add(VirtualKey.D, ctrl, () => { if (vm.SelectedTab is { } t) vm.TogglePin(t); });
        Add(VirtualKey.C, ctrl | shift, vm.CopyCurrentLink);
        Add(VirtualKey.F, ctrl, vm.Find.Show);
        Add(VirtualKey.G, ctrl, vm.Find.Next);
        Add(VirtualKey.G, ctrl | shift, vm.Find.Previous);
        Add(VirtualKey.F3, VirtualKeyModifiers.None, vm.Find.Next);
        Add(VirtualKey.F3, shift, vm.Find.Previous);
        Add(plus, ctrl, () => vm.Zoom(0.1));
        Add(VirtualKey.Add, ctrl, () => vm.Zoom(0.1));
        Add(minus, ctrl, () => vm.Zoom(-0.1));
        Add(VirtualKey.Subtract, ctrl, () => vm.Zoom(-0.1));
        Add(VirtualKey.Number0, ctrl, () => vm.Zoom(null));
        Add(VirtualKey.Left, alt, vm.GoBack);
        Add(VirtualKey.Right, alt, vm.GoForward);
        Add(openBracket, ctrl, vm.GoBack);
        Add(closeBracket, ctrl, vm.GoForward);
        Add(VirtualKey.R, ctrl, vm.Reload);
        Add(VirtualKey.F5, VirtualKeyModifiers.None, vm.Reload);
        Add(plus, ctrl | shift, vm.ToggleSplit);
        Add(VirtualKey.H, ctrl, () => ShowLibrary("history"));
        Add(VirtualKey.Y, ctrl, () => ShowLibrary("history"));
        Add(VirtualKey.J, ctrl, () => ShowLibrary("downloads"));
        Add(VirtualKey.M, ctrl | alt, ShowMemory);
        Add(comma, ctrl, ShowSettings);
        Add(VirtualKey.N, ctrl | shift, () => EditSpace(null));
    }

    private void Add(VirtualKey key, VirtualKeyModifiers modifiers, Action action)
    {
        var accelerator = new KeyboardAccelerator { Key = key, Modifiers = modifiers };
        accelerator.Invoked += (_, args) =>
        {
            args.Handled = true;
            action();
        };
        Root.KeyboardAccelerators.Add(accelerator);
        Root.KeyboardAcceleratorPlacementMode = KeyboardAcceleratorPlacementMode.Hidden;
    }
}

/// <summary>One-shot restartable DispatcherQueue timer.</summary>
internal sealed class DispatcherQueueTimerHolder
{
    private readonly Microsoft.UI.Dispatching.DispatcherQueueTimer _timer;

    public DispatcherQueueTimerHolder(Microsoft.UI.Dispatching.DispatcherQueue queue, TimeSpan interval, Action action)
    {
        _timer = queue.CreateTimer();
        _timer.Interval = interval;
        _timer.IsRepeating = false;
        _timer.Tick += (_, _) => action();
    }

    public void Restart()
    {
        _timer.Stop();
        _timer.Start();
    }

    public void Stop() => _timer.Stop();
}
