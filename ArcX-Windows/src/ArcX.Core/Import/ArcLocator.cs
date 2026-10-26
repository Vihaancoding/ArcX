namespace ArcX.Core.Import;

/// <summary>Finds Arc for Windows' data. Arc is an MSIX app, so its files live in the package's
/// virtualized LocalCache: %LOCALAPPDATA%\Packages\TheBrowserCompany.Arc_*\LocalCache\Local\Arc.</summary>
public static class ArcLocator
{
    public const string SidebarFileName = "StorableSidebar.json";

    public static IEnumerable<string> CandidateFolders(string localAppData)
    {
        var packages = Path.Combine(localAppData, "Packages");
        if (Directory.Exists(packages))
        {
            IEnumerable<string> dirs;
            try { dirs = Directory.EnumerateDirectories(packages, "TheBrowserCompany.Arc*").ToList(); }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { dirs = Array.Empty<string>(); }
            foreach (var dir in dirs)
                yield return Path.Combine(dir, "LocalCache", "Local", "Arc");
        }
        yield return Path.Combine(localAppData, "Arc");
    }

    /// <summary>The first folder that contains StorableSidebar.json, or null.</summary>
    public static string? FindArcFolder(string localAppData) =>
        CandidateFolders(localAppData).FirstOrDefault(f => File.Exists(Path.Combine(f, SidebarFileName)));

    /// <summary>Chromium "Bookmarks" files for each profile under <c>User Data</c>, if present.</summary>
    public static IEnumerable<(string Profile, string Path)> BookmarkFiles(string arcFolder)
    {
        var userData = Path.Combine(arcFolder, "User Data");
        if (!Directory.Exists(userData)) yield break;
        foreach (var dir in Directory.EnumerateDirectories(userData))
        {
            var file = Path.Combine(dir, "Bookmarks");
            if (File.Exists(file)) yield return (Path.GetFileName(dir), file);
        }
    }
}
