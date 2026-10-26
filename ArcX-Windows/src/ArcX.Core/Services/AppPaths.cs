namespace ArcX.Core.Services;

/// <summary>Everything ArcX writes lives in %LOCALAPPDATA%\ArcX.</summary>
public sealed class AppPaths
{
    public AppPaths(string root)
    {
        Root = root;
        Directory.CreateDirectory(Root);
    }

    public static AppPaths Default { get; } = new(Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "ArcX"));

    public string Root { get; }
    public string SessionFile => Path.Combine(Root, "session.json");
    public string SettingsFile => Path.Combine(Root, "settings.json");
    public string HistoryFile => Path.Combine(Root, "history.json");
    public string BookmarksFile => Path.Combine(Root, "bookmarks.json");
    public string ArchiveFile => Path.Combine(Root, "archive.json");
    /// <summary>One WebView2 user data folder; each space is a separate CoreWebView2Profile inside it.</summary>
    public string WebViewDataFolder => Path.Combine(Root, "WebView2");
}
