using ArcX.Core.Models;
using ArcX.Core.Services;
using CommunityToolkit.Mvvm.ComponentModel;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;

namespace ArcX.ViewModels;

/// <summary>A tile in the favorites grid at the top of the sidebar (global across spaces, like Arc).</summary>
public sealed partial class FavoriteViewModel : ObservableObject
{
    public FavoriteViewModel(Bookmark bookmark) => Bookmark = bookmark;

    public Bookmark Bookmark { get; }
    public string Title => string.IsNullOrEmpty(Bookmark.Title) ? UrlParser.DisplayHost(Bookmark.Url) : Bookmark.Title;
    public string Initial => UrlParser.DisplayHost(Bookmark.Url) is { Length: > 0 } h ? h[..1].ToUpperInvariant() : "?";

    [ObservableProperty] private bool _isOpen;

    public ImageSource? Favicon
    {
        get
        {
            var host = UrlParser.Host(Bookmark.Url);
            if (host is null) return null;
            return new BitmapImage(new Uri($"https://{host}/favicon.ico")) { DecodePixelWidth = 32, DecodePixelHeight = 32 };
        }
    }
}
