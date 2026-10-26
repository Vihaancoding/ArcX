using ArcX.Core.Models;
using CommunityToolkit.Mvvm.ComponentModel;

namespace ArcX.ViewModels;

/// <summary>Editable copy of <see cref="AppSettings"/>; every change is applied and saved at once.</summary>
public sealed partial class SettingsViewModel : ObservableObject
{
    private readonly BrowserViewModel _browser;

    public SettingsViewModel(BrowserViewModel browser)
    {
        _browser = browser;
        var s = browser.Settings;
        _searchEngineIndex = (int)s.SearchEngine;
        _sleepAfterMinutes = s.SleepAfterMinutes;
        _discardAfterMinutes = s.DiscardAfterMinutes;
        _archiveAfterHours = s.ArchiveAfterHours;
        _contentBlockingEnabled = s.ContentBlockingEnabled;
        _themeIndex = (int)s.Theme;
    }

    public string[] SearchEngineNames { get; } =
        Enum.GetValues<SearchEngineKind>().Select(SearchEngines.Name).ToArray();

    public string[] ThemeNames { get; } = { "Use system setting", "Light", "Dark" };

    [ObservableProperty] private int _searchEngineIndex;
    [ObservableProperty] private double _sleepAfterMinutes;
    [ObservableProperty] private double _discardAfterMinutes;
    [ObservableProperty] private double _archiveAfterHours;
    [ObservableProperty] private bool _contentBlockingEnabled;
    [ObservableProperty] private int _themeIndex;

    public string DataFolder => _browser.Paths.Root;
    public string RuntimeVersion => Services.WebContentService.RuntimeVersion() ?? "WebView2 runtime not found";
    public string BlockedDomainCountText => _browser.BlockedDomainCount.ToString();

    partial void OnSearchEngineIndexChanged(int value) => Apply(s => s.SearchEngine = (SearchEngineKind)Math.Max(0, value));
    partial void OnSleepAfterMinutesChanged(double value) => Apply(s => s.SleepAfterMinutes = (int)value);
    partial void OnDiscardAfterMinutesChanged(double value) => Apply(s => s.DiscardAfterMinutes = (int)value);
    partial void OnArchiveAfterHoursChanged(double value) => Apply(s => s.ArchiveAfterHours = (int)value);
    partial void OnContentBlockingEnabledChanged(bool value) => Apply(s => s.ContentBlockingEnabled = value);
    partial void OnThemeIndexChanged(int value) => Apply(s => s.Theme = (AppTheme)Math.Max(0, value));

    private void Apply(Action<AppSettings> change)
    {
        change(_browser.Settings);
        _browser.ApplySettings();
    }
}
