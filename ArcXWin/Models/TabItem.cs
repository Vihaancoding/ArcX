using System.ComponentModel;
using System.Runtime.CompilerServices;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;

namespace ArcXWin.Models;

/// <summary>
/// A browser tab. <see cref="View"/> is null while the tab sleeps: a sleeping tab keeps only its
/// URL and title, so it costs no renderer process (same idea as the macOS app's sleeping tabs).
/// </summary>
public sealed class TabItem : INotifyPropertyChanged
{
    private string _title = "New Tab";
    private string _url = "";
    private bool _isPinned;

    public Guid Id { get; init; } = Guid.NewGuid();

    public string Title { get => _title; set => Set(ref _title, value); }
    public string Url { get => _url; set => Set(ref _url, value); }

    public bool IsPinned
    {
        get => _isPinned;
        set { if (Set(ref _isPinned, value)) OnChanged(nameof(PinGlyph)); }
    }

    public string PinGlyph => IsPinned ? "" : "";   // Segoe Fluent "Pinned"

    private ImageSource? _favicon;
    public ImageSource? Favicon { get => _favicon; set => Set(ref _favicon, value); }

    public DateTime LastActive { get; set; } = DateTime.UtcNow;
    public WebView2? View { get; set; }
    public bool IsAwake => View is not null;

    public event PropertyChangedEventHandler? PropertyChanged;
    private void OnChanged([CallerMemberName] string? n = null) => PropertyChanged?.Invoke(this, new(n));
    private bool Set<T>(ref T field, T value, [CallerMemberName] string? n = null)
    {
        if (EqualityComparer<T>.Default.Equals(field, value)) return false;
        field = value; OnChanged(n); return true;
    }
}
