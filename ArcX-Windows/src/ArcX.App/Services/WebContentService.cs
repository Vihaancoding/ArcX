using ArcX.Core.Models;
using ArcX.Core.Services;
using Microsoft.Web.WebView2.Core;

namespace ArcX.Services;

/// <summary>Owns the single CoreWebView2Environment (one user data folder in %LOCALAPPDATA%\ArcX\WebView2).
/// Every space is a separate CoreWebView2Profile inside it, so cookies, local storage, IndexedDB,
/// cache and permissions are isolated per space and persist across launches.</summary>
public sealed class WebContentService
{
    private readonly AppPaths _paths;
    private Task<CoreWebView2Environment>? _environment;

    public WebContentService(AppPaths paths, BlockList blockList, AppSettings settings)
    {
        _paths = paths;
        BlockList = blockList;
        Settings = settings;
    }

    public BlockList BlockList { get; }
    public AppSettings Settings { get; set; }
    public CoreWebView2Environment? Environment { get; private set; }
    public List<TabWebHost> LiveHosts { get; } = new();
    public int BlockedTotal { get; set; }

    /// <summary>The WebView2 runtime version, or null if the Evergreen runtime is not installed.</summary>
    public static string? RuntimeVersion()
    {
        try { return CoreWebView2Environment.GetAvailableBrowserVersionString(); }
        catch (Exception) { return null; }
    }

    public Task<CoreWebView2Environment> GetEnvironmentAsync()
    {
        return _environment ??= CreateAsync();

        async Task<CoreWebView2Environment> CreateAsync()
        {
            Directory.CreateDirectory(_paths.WebViewDataFolder);
            var options = new CoreWebView2EnvironmentOptions
            {
                // Arc-like: no Edge sign-in prompts; tracking prevention stays on (balanced).
                AllowSingleSignOnUsingOSPrimaryAccount = false,
            };
            var env = await CoreWebView2Environment.CreateWithOptionsAsync(null, _paths.WebViewDataFolder, options);
            Environment = env;
            return env;
        }
    }

    public async Task<CoreWebView2ControllerOptions> ControllerOptionsAsync(string profileName)
    {
        var env = await GetEnvironmentAsync();
        var options = env.CreateCoreWebView2ControllerOptions();
        options.ProfileName = profileName;
        options.IsInPrivateModeEnabled = false;
        return options;
    }

    /// <summary>Re-applies the content blocking setting to every live tab.</summary>
    public void ApplyBlocking()
    {
        foreach (var host in LiveHosts) host.ApplyBlockingFilters(Settings.ContentBlockingEnabled);
    }
}
