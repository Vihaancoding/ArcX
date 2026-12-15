using System.Text.Json;
using ArcXWin.Models;
using Microsoft.Data.Sqlite;

namespace ArcXWin.Services;

/// <summary>
/// Reads bookmarks and history from Chromium-family browsers (Chrome, Edge, Brave, Vivaldi,
/// Chromium) installed for the current Windows user. Read-only: it never modifies the source
/// browser's files. Passwords and cookies are deliberately not imported.
/// </summary>
public static class ChromiumImporter
{
    public sealed record SourceProfile(string Browser, string ProfileName, string Folder)
    {
        public override string ToString() => $"{Browser} - {ProfileName}";
    }

    public sealed record ImportResult(int Bookmarks, int History, string? Warning);

    private static readonly (string Name, Environment.SpecialFolder Root, string Sub)[] Browsers =
    {
        ("Chrome",   Environment.SpecialFolder.LocalApplicationData, @"Google\Chrome\User Data"),
        ("Edge",     Environment.SpecialFolder.LocalApplicationData, @"Microsoft\Edge\User Data"),
        ("Brave",    Environment.SpecialFolder.LocalApplicationData, @"BraveSoftware\Brave-Browser\User Data"),
        ("Vivaldi",  Environment.SpecialFolder.LocalApplicationData, @"Vivaldi\User Data"),
        ("Chromium", Environment.SpecialFolder.LocalApplicationData, @"Chromium\User Data"),
    };

    public static List<SourceProfile> FindProfiles()
    {
        var found = new List<SourceProfile>();
        foreach (var (name, root, sub) in Browsers)
        {
            var userData = Path.Combine(Environment.GetFolderPath(root), sub);
            if (!Directory.Exists(userData)) continue;
            foreach (var dir in Directory.EnumerateDirectories(userData))
            {
                var leaf = Path.GetFileName(dir);
                if (leaf != "Default" && !leaf.StartsWith("Profile ", StringComparison.Ordinal)) continue;
                if (!File.Exists(Path.Combine(dir, "Bookmarks")) && !File.Exists(Path.Combine(dir, "History"))) continue;
                found.Add(new SourceProfile(name, ProfileDisplayName(dir) ?? leaf, dir));
            }
        }
        return found;
    }

    public static ImportResult Import(SourceProfile p, bool bookmarks, bool history)
    {
        int nb = 0, nh = 0;
        var warnings = new List<string>();

        if (bookmarks)
        {
            try
            {
                var folder = ReadBookmarks(Path.Combine(p.Folder, "Bookmarks"), $"Imported from {p.Browser}", out nb);
                if (folder is not null)
                {
                    var all = LibraryStore.LoadBookmarks();
                    all.Add(folder);
                    LibraryStore.SaveBookmarks(all);
                }
            }
            catch (Exception e) when (e is IOException or JsonException or UnauthorizedAccessException)
            { warnings.Add("Bookmarks could not be read: " + e.Message); }
        }

        if (history)
        {
            try
            {
                var entries = ReadHistory(Path.Combine(p.Folder, "History"));
                nh = entries.Count;
                LibraryStore.SaveHistory(LibraryStore.MergeHistory(LibraryStore.LoadHistory(), entries));
            }
            catch (Exception e) when (e is IOException or SqliteException or UnauthorizedAccessException)
            { warnings.Add($"History could not be read ({e.Message}). Close {p.Browser} and try again."); }
        }

        return new ImportResult(nb, nh, warnings.Count == 0 ? null : string.Join("\n", warnings));
    }

    // ---- bookmarks ---------------------------------------------------------------------------

    private static BookmarkNode? ReadBookmarks(string path, string folderName, out int count)
    {
        count = 0;
        if (!File.Exists(path)) return null;
        using var doc = JsonDocument.Parse(ReadShared(path));
        if (!doc.RootElement.TryGetProperty("roots", out var roots)) return null;

        var top = new BookmarkNode { Name = folderName, Children = new() };
        foreach (var prop in roots.EnumerateObject())
        {
            if (prop.Value.ValueKind != JsonValueKind.Object) continue;   // skips "sync_transaction_version" etc.
            var node = ParseNode(prop.Value, ref count);
            if (node?.Children is { Count: > 0 }) top.Children.Add(node);
        }
        return top.Children.Count == 0 ? null : top;
    }

    private static BookmarkNode? ParseNode(JsonElement e, ref int count)
    {
        var name = e.TryGetProperty("name", out var n) ? n.GetString() ?? "" : "";
        var type = e.TryGetProperty("type", out var t) ? t.GetString() : null;

        if (type == "url")
        {
            var url = e.TryGetProperty("url", out var u) ? u.GetString() : null;
            if (string.IsNullOrEmpty(url) || !IsWebUrl(url)) return null;   // drops javascript: bookmarklets, chrome:// pages
            count++;
            return new BookmarkNode { Name = string.IsNullOrWhiteSpace(name) ? url : name, Url = url };
        }

        var folder = new BookmarkNode { Name = name, Children = new() };
        if (e.TryGetProperty("children", out var kids) && kids.ValueKind == JsonValueKind.Array)
            foreach (var k in kids.EnumerateArray())
                if (ParseNode(k, ref count) is { } child) folder.Children.Add(child);
        return folder;
    }

    // ---- history -----------------------------------------------------------------------------

    private static List<HistoryEntry> ReadHistory(string path)
    {
        if (!File.Exists(path)) return new();

        // The source browser may have the file open, so work on a private copy.
        var tmp = Path.Combine(Path.GetTempPath(), $"arcx-import-{Guid.NewGuid():N}.db");
        try
        {
            File.WriteAllBytes(tmp, ReadShared(path));
            var list = new List<HistoryEntry>();
            using (var conn = new SqliteConnection($"Data Source={tmp};Mode=ReadOnly;Pooling=False"))
            {
                conn.Open();
                using var cmd = conn.CreateCommand();
                cmd.CommandText = "SELECT url, title, visit_count, last_visit_time FROM urls WHERE hidden = 0 ORDER BY last_visit_time DESC LIMIT 20000";
                using var r = cmd.ExecuteReader();
                while (r.Read())
                {
                    var url = r.GetString(0);
                    if (!IsWebUrl(url)) continue;
                    list.Add(new HistoryEntry(url, r.IsDBNull(1) ? "" : r.GetString(1), r.GetInt32(2), FromChromeTime(r.GetInt64(3))));
                }
            }
            return list;
        }
        finally { try { File.Delete(tmp); } catch (IOException) { } }
    }

    /// Chromium timestamps are microseconds since 1601-01-01 UTC.
    internal static DateTime FromChromeTime(long micros)
    {
        var epoch = new DateTime(1601, 1, 1, 0, 0, 0, DateTimeKind.Utc);
        if (micros <= 0 || micros > 200_000_000_000_000_000L) return epoch;   // bogus values stay in range
        return epoch.AddTicks(micros * 10);
    }

    // ---- helpers -----------------------------------------------------------------------------

    private static bool IsWebUrl(string url) =>
        url.StartsWith("http://", StringComparison.OrdinalIgnoreCase) || url.StartsWith("https://", StringComparison.OrdinalIgnoreCase);

    /// Reads a file even while another process has it open for writing.
    private static byte[] ReadShared(string path)
    {
        using var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
        using var ms = new MemoryStream();
        fs.CopyTo(ms);
        return ms.ToArray();
    }

    private static string? ProfileDisplayName(string profileDir)
    {
        try
        {
            var prefs = Path.Combine(profileDir, "Preferences");
            if (!File.Exists(prefs)) return null;
            using var doc = JsonDocument.Parse(ReadShared(prefs));
            return doc.RootElement.TryGetProperty("profile", out var p) && p.TryGetProperty("name", out var n) ? n.GetString() : null;
        }
        catch (Exception e) when (e is IOException or JsonException) { return null; }
    }
}
