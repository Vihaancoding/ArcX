using System.Collections.ObjectModel;
using System.Diagnostics;
using ArcX.Core.Services;
using ArcX.Services;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using Microsoft.Web.WebView2.Core;

namespace ArcX.ViewModels;

public sealed class MemoryRow
{
    public required string Title { get; init; }
    public required string Space { get; init; }
    public required string State { get; init; }
    public required string Renderer { get; init; }
    public required string Memory { get; init; }
    public required string Snapshot { get; init; }
    public required string Idle { get; init; }
    public required string Notes { get; init; }
    public long SortBytes { get; init; }
}

/// <summary>"Memory per tab" debug view. WebView2 reports which renderer process hosts each tab's
/// main frame (GetProcessExtendedInfosAsync); ArcX reads that process's private bytes. Tabs on the
/// same site can share a renderer, which the view marks as shared.</summary>
public sealed partial class MemoryViewModel : ObservableObject
{
    private readonly BrowserViewModel _browser;
    private readonly WebContentService _web;
    private readonly TabSleepService _sleep;

    public MemoryViewModel(BrowserViewModel browser, WebContentService web, TabSleepService sleep)
    {
        _browser = browser;
        _web = web;
        _sleep = sleep;
    }

    public ObservableCollection<MemoryRow> Rows { get; } = new();

    [ObservableProperty] private string _summary = "";
    [ObservableProperty] private string _processes = "";
    [ObservableProperty] private string _sleepStatus = "";

    [RelayCommand]
    public async Task RefreshAsync()
    {
        var pidByFrame = new Dictionary<uint, int>();
        long browser = 0, gpu = 0, other = 0, renderers = 0;
        var rendererCount = 0;
        if (_web.Environment is { } env)
        {
            try
            {
                var infos = await env.GetProcessExtendedInfosAsync();
                foreach (var info in infos)
                {
                    var pid = info.ProcessInfo.ProcessId;
                    var bytes = PrivateBytes(pid);
                    switch (info.ProcessInfo.Kind)
                    {
                        case CoreWebView2ProcessKind.Browser: browser += bytes; break;
                        case CoreWebView2ProcessKind.Gpu: gpu += bytes; break;
                        case CoreWebView2ProcessKind.Renderer: renderers += bytes; rendererCount++; break;
                        default: other += bytes; break;
                    }
                    foreach (var frame in info.AssociatedFrameInfos)
                    {
                        var top = frame;
                        while (top.ParentFrameInfo is { } parent) top = parent;
                        if (top.FrameKind == CoreWebView2FrameKind.MainFrame || top.ParentFrameInfo is null)
                            pidByFrame.TryAdd(top.FrameId, pid);
                    }
                }
            }
            catch (Exception) { }
        }

        var tabs = _browser.Spaces.SelectMany(s => s.AllTabs.Select(t => (Space: s, Tab: t))).ToList();
        var pidByTab = new Dictionary<TabViewModel, int>();
        foreach (var (_, tab) in tabs)
            if (tab.Host is { } host && pidByFrame.TryGetValue(host.MainFrameId, out var pid)) pidByTab[tab] = pid;
        var sharing = pidByTab.Values.GroupBy(p => p).ToDictionary(g => g.Key, g => g.Count());

        var now = DateTimeOffset.Now;
        var rows = tabs.Select(entry =>
        {
            var (space, tab) = entry;
            var hasPid = pidByTab.TryGetValue(tab, out var pid);
            var bytes = hasPid ? PrivateBytes(pid) : 0;
            var notes = new List<string>();
            if (_browser.IsVisible(tab)) notes.Add("visible");
            if (tab.IsPlayingAudio) notes.Add("audio");
            if (tab.ActiveDownloads > 0) notes.Add("downloading");
            if (hasPid && sharing[pid] > 1) notes.Add($"renderer shared by {sharing[pid]} tabs");
            if (tab.BlockedRequests > 0) notes.Add($"{tab.BlockedRequests} blocked");
            return new MemoryRow
            {
                Title = tab.DisplayTitle,
                Space = space.Name + (tab.IsPinned ? " · Pinned" : ""),
                State = tab.LifecycleLabel,
                Renderer = hasPid ? pid.ToString() : "–",
                Memory = hasPid ? Formatting.Bytes(bytes) : "–",
                Snapshot = tab.SnapshotBytes is { Length: > 0 } s ? Formatting.Bytes(s.Length) : "–",
                Idle = Formatting.Ago(now - tab.LastActive),
                Notes = string.Join(", ", notes),
                SortBytes = bytes,
            };
        }).OrderByDescending(r => r.SortBytes).ThenBy(r => r.State).ToList();

        Rows.Clear();
        foreach (var row in rows) Rows.Add(row);

        var self = Process.GetCurrentProcess();
        self.Refresh();
        var awake = tabs.Count(t => t.Tab.Lifecycle == TabLifecycle.Awake);
        var suspended = tabs.Count(t => t.Tab.Lifecycle == TabLifecycle.Suspended);
        var discarded = tabs.Count - awake - suspended;
        Summary = $"{tabs.Count} tabs · {awake} awake · {suspended} suspended · {discarded} discarded · {_web.BlockedTotal} requests blocked";
        Processes = $"ArcX {Formatting.Bytes(self.PrivateMemorySize64)} · WebView2 browser {Formatting.Bytes(browser)} · " +
                    $"GPU {Formatting.Bytes(gpu)} · {rendererCount} renderers {Formatting.Bytes(renderers)} · other {Formatting.Bytes(other)}";
        SleepStatus = _sleep.StatusText;
    }

    [RelayCommand]
    private async Task RunSleepCheckAsync()
    {
        await _sleep.SweepAsync();
        await RefreshAsync();
    }

    [RelayCommand]
    private async Task SleepAllAsync()
    {
        await _sleep.SleepAllBackgroundTabsAsync(discard: false);
        await RefreshAsync();
    }

    [RelayCommand]
    private async Task DiscardAllAsync()
    {
        await _sleep.SleepAllBackgroundTabsAsync(discard: true);
        await RefreshAsync();
    }

    private static long PrivateBytes(int pid)
    {
        try
        {
            using var process = Process.GetProcessById(pid);
            return process.PrivateMemorySize64;
        }
        catch (Exception) { return 0; }
    }
}
