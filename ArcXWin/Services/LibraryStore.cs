using System.Text.Json;
using ArcXWin.Models;

namespace ArcXWin.Services;

/// <summary>Bookmarks and history, kept as small JSON files next to the session.</summary>
public static class LibraryStore
{
    private static string BookmarksPath => Path.Combine(SessionStore.DataFolder, "bookmarks.json");
    private static string HistoryPath => Path.Combine(SessionStore.DataFolder, "history.json");

    public static List<BookmarkNode> LoadBookmarks() => Read<List<BookmarkNode>>(BookmarksPath) ?? new();
    public static List<HistoryEntry> LoadHistory() => Read<List<HistoryEntry>>(HistoryPath) ?? new();
    public static void SaveBookmarks(List<BookmarkNode> v) => Write(BookmarksPath, v);
    public static void SaveHistory(List<HistoryEntry> v) => Write(HistoryPath, v);

    /// <summary>Adds entries, keeping one per URL (most recent visit wins, visit counts add up).</summary>
    public static List<HistoryEntry> MergeHistory(IEnumerable<HistoryEntry> existing, IEnumerable<HistoryEntry> incoming) =>
        existing.Concat(incoming)
            .GroupBy(h => h.Url)
            .Select(g =>
            {
                var latest = g.OrderByDescending(h => h.LastVisit).First();
                return latest with { Visits = g.Sum(h => h.Visits) };
            })
            .OrderByDescending(h => h.LastVisit)
            .ToList();

    private static T? Read<T>(string path)
    {
        try { return File.Exists(path) ? JsonSerializer.Deserialize<T>(File.ReadAllText(path)) : default; }
        catch (Exception e) when (e is IOException or JsonException) { return default; }
    }

    private static void Write<T>(string path, T value)
    {
        Directory.CreateDirectory(SessionStore.DataFolder);
        var tmp = path + ".tmp";
        File.WriteAllText(tmp, JsonSerializer.Serialize(value));
        File.Move(tmp, path, overwrite: true);
    }
}
