using ArcX.Core.Models;
using ArcX.Core.Services;
using ArcX.Services;
using CommunityToolkit.Mvvm.ComponentModel;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;

namespace ArcX.ViewModels;

/// <summary>A browser tab. The WebView2 (<see cref="Host"/>) is optional: a discarded tab keeps only
/// its URL, title, favicon and a JPEG snapshot.</summary>
public sealed partial class TabViewModel : ObservableObject
{
    public TabViewModel(TabRecord record, bool isPinned)
    {
        Id = record.Id;
        _url = record.Url;
        _title = record.Title;
        _faviconUrl = record.FaviconUrl;
        _folder = record.Folder;
        _zoom = record.Zoom ?? 1;
        _isPinned = isPinned;
        LastActive = record.LastActive;
    }

    public Guid Id { get; }

    [ObservableProperty] [NotifyPropertyChangedFor(nameof(DisplayTitle), nameof(SiteHost))] private string? _url;
    [ObservableProperty] [NotifyPropertyChangedFor(nameof(DisplayTitle))] private string _title;
    [ObservableProperty] [NotifyPropertyChangedFor(nameof(Favicon), nameof(HasFavicon))] private string? _faviconUrl;
    [ObservableProperty] private string? _folder;
    [ObservableProperty] private bool _isPinned;
    [ObservableProperty] private bool _isSelected;
    [ObservableProperty] private bool _isLoading;
    [ObservableProperty] private double _progress;
    [ObservableProperty] private bool _canGoBack;
    [ObservableProperty] private bool _canGoForward;
    [ObservableProperty] private double _zoom;
    [ObservableProperty] [NotifyPropertyChangedFor(nameof(ShowAudioButton))] private bool _isPlayingAudio;
    [ObservableProperty] [NotifyPropertyChangedFor(nameof(AudioGlyph), nameof(ShowAudioButton))] private bool _isMuted;
    [ObservableProperty] [NotifyPropertyChangedFor(nameof(IsAsleep), nameof(LifecycleLabel), nameof(RowOpacity))] private TabLifecycle _lifecycle = TabLifecycle.Discarded;
    [ObservableProperty] private ImageSource? _snapshot;
    [ObservableProperty] private int _activeDownloads;
    [ObservableProperty] private int _blockedRequests;
    /// <summary>Shows the last snapshot over a waking tab until its page has loaded.</summary>
    [ObservableProperty] private bool _showSnapshotOverlay;

    public DateTimeOffset LastActive { get; set; }
    public byte[]? SnapshotBytes { get; private set; }
    public DateTimeOffset? SleptAt { get; set; }

    /// <summary>The live WebView2 wrapper, or null while discarded.</summary>
    public TabWebHost? Host { get; set; }

    public string DisplayTitle => !string.IsNullOrWhiteSpace(Title) ? Title : (Url is null ? "New Tab" : UrlParser.DisplayHost(Url));
    public string SiteHost => UrlParser.DisplayHost(Url);
    public bool IsAsleep => Lifecycle != TabLifecycle.Awake;
    public double RowOpacity => Lifecycle == TabLifecycle.Discarded ? 0.72 : 1.0;
    public bool HasFavicon => !string.IsNullOrEmpty(FaviconUrl);
    public bool ShowAudioButton => IsPlayingAudio || IsMuted;
    public string AudioGlyph => IsMuted ? Helpers.Glyphs.Mute : Helpers.Glyphs.Volume;

    public string LifecycleLabel => Lifecycle switch
    {
        TabLifecycle.Awake => "Awake",
        TabLifecycle.Suspended => "Suspended",
        _ => "Discarded",
    };

    public ImageSource? Favicon
    {
        get
        {
            if (string.IsNullOrEmpty(FaviconUrl) || !Uri.TryCreate(FaviconUrl, UriKind.Absolute, out var uri)) return null;
            return new BitmapImage(uri) { DecodePixelWidth = 32, DecodePixelHeight = 32 };
        }
    }

    public async Task SetSnapshotAsync(byte[]? jpeg)
    {
        SnapshotBytes = jpeg;
        if (jpeg is null || jpeg.Length == 0)
        {
            Snapshot = null;
            return;
        }
        var image = new BitmapImage();
        using var stream = new Windows.Storage.Streams.InMemoryRandomAccessStream();
        using (var writer = new Windows.Storage.Streams.DataWriter(stream.GetOutputStreamAt(0)))
        {
            writer.WriteBytes(jpeg);
            await writer.StoreAsync();
            await writer.FlushAsync();
            writer.DetachStream();
        }
        stream.Seek(0);
        await image.SetSourceAsync(stream);
        Snapshot = image;
    }

    public TabRecord ToRecord() => new()
    {
        Id = Id,
        Url = Host?.CurrentUrl ?? Url,
        Title = Title,
        FaviconUrl = FaviconUrl,
        Folder = IsPinned ? Folder : null,
        Zoom = Math.Abs(Zoom - 1) < 0.001 ? null : Zoom,
        LastActive = LastActive,
    };
}
