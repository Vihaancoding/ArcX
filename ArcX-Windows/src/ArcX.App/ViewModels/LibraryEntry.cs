using ArcX.Core.Models;
using ArcX.Core.Services;

namespace ArcX.ViewModels;

/// <summary>A row in the Library window (history, bookmark or archived tab).</summary>
public sealed class LibraryEntry
{
    public required string Title { get; init; }
    public required string Subtitle { get; init; }
    public required string Detail { get; init; }
    public required string Url { get; init; }
    public object? Source { get; init; }

    public static LibraryEntry From(HistoryEntry e) => new()
    {
        Title = string.IsNullOrEmpty(e.Title) ? e.Url : e.Title,
        Subtitle = UrlParser.DisplayHost(e.Url),
        Detail = e.Date.LocalDateTime.ToString("g"),
        Url = e.Url,
        Source = e,
    };

    public static LibraryEntry From(Bookmark b) => new()
    {
        Title = string.IsNullOrEmpty(b.Title) ? b.Url : b.Title,
        Subtitle = UrlParser.DisplayHost(b.Url),
        Detail = b.Folder ?? "",
        Url = b.Url,
        Source = b,
    };

    public static LibraryEntry From(ArchivedTab a) => new()
    {
        Title = a.Title,
        Subtitle = $"{UrlParser.DisplayHost(a.Url)} · {a.SpaceName}",
        Detail = "Archived " + a.ArchivedAt.LocalDateTime.ToString("g"),
        Url = a.Url,
        Source = a,
    };

    public bool Matches(string needle) =>
        needle.Length == 0 ||
        Title.Contains(needle, StringComparison.OrdinalIgnoreCase) ||
        Url.Contains(needle, StringComparison.OrdinalIgnoreCase);
}
