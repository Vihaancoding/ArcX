using System.Text.Json;
using ArcXWin.Models;

namespace ArcXWin.Services;

/// <summary>Saves open tabs to %LocalAppData%\ArcX\session.json so they come back after a restart.</summary>
public static class SessionStore
{
    public sealed record TabRecord(Guid Id, string Url, string Title, bool IsPinned);
    public sealed record Session(List<TabRecord> Tabs, Guid? Selected);

    public static string DataFolder { get; } =
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "ArcX");

    private static string FilePath => Path.Combine(DataFolder, "session.json");

    public static void Save(IEnumerable<TabItem> tabs, TabItem? selected)
    {
        try
        {
            Directory.CreateDirectory(DataFolder);
            var s = new Session(tabs.Select(t => new TabRecord(t.Id, t.Url, t.Title, t.IsPinned)).ToList(), selected?.Id);
            var tmp = FilePath + ".tmp";
            File.WriteAllText(tmp, JsonSerializer.Serialize(s));
            File.Move(tmp, FilePath, overwrite: true);   // atomic-ish: never leave a half-written file
        }
        catch (IOException) { /* best effort */ }
    }

    public static Session? Load()
    {
        try { return File.Exists(FilePath) ? JsonSerializer.Deserialize<Session>(File.ReadAllText(FilePath)) : null; }
        catch (Exception e) when (e is IOException or JsonException) { return null; }
    }
}
