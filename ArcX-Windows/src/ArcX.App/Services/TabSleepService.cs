using ArcX.Core.Services;
using ArcX.ViewModels;
using Microsoft.UI.Dispatching;

namespace ArcX.Services;

/// <summary>Puts background tabs to sleep in two stages: after N minutes (default 10) the WebView2 is
/// suspended with TrySuspendAsync; after the discard limit (default 60) it is disposed, keeping URL,
/// title, favicon and a snapshot. Tabs playing audio or downloading are never touched.
///
/// Battery rules, as on macOS: one low-frequency timer (15–60 s) that only runs while the window is
/// visible; a catch-up sweep runs when it becomes visible again.</summary>
public sealed class TabSleepService
{
    private readonly BrowserViewModel _browser;
    private readonly DispatcherQueueTimer _timer;
    private bool _sweeping;

    public TabSleepService(BrowserViewModel browser, DispatcherQueue queue)
    {
        _browser = browser;
        _timer = queue.CreateTimer();
        _timer.IsRepeating = true;
        _timer.Tick += async (_, _) => await SweepAsync();
    }

    public DateTimeOffset? LastSweep { get; private set; }
    public bool IsPaused { get; private set; } = true;
    public int SuspendedTotal { get; private set; }
    public int DiscardedTotal { get; private set; }
    public int SuspendFailures { get; private set; }

    public string StatusText =>
        $"{(IsPaused ? "Paused (window hidden)" : $"Checking every {(int)_timer.Interval.TotalSeconds} s")} · " +
        $"last check {(LastSweep is { } t ? Formatting.Ago(DateTimeOffset.Now - t) : "never")} · " +
        $"{SuspendedTotal} suspended, {DiscardedTotal} discarded" +
        (SuspendFailures > 0 ? $", {SuspendFailures} suspend attempts refused" : "");

    public void SetWindowVisible(bool visible)
    {
        if (visible)
        {
            if (!IsPaused) return;
            IsPaused = false;
            Reschedule();
            _ = SweepAsync();
        }
        else
        {
            IsPaused = true;
            _timer.Stop();
        }
    }

    /// <summary>Call after the sleep settings change.</summary>
    public void Reschedule()
    {
        _timer.Stop();
        _timer.Interval = SleepPolicy.SweepInterval(SleepPolicy.Minutes(_browser.Settings.SleepAfterMinutes));
        if (!IsPaused) _timer.Start();
    }

    public async Task SweepAsync()
    {
        if (_sweeping) return;
        _sweeping = true;
        try
        {
            _browser.ArchiveStaleTodayTabs();
            LastSweep = DateTimeOffset.Now;
            var sleepAfter = SleepPolicy.Minutes(_browser.Settings.SleepAfterMinutes);
            var discardAfter = SleepPolicy.Minutes(_browser.Settings.DiscardAfterMinutes);
            if (sleepAfter is null && discardAfter is null) return;

            var now = DateTimeOffset.Now;
            foreach (var tab in _browser.AllTabs.Where(t => t.Host is not null).ToList())
            {
                var action = SleepPolicy.Decide(Facts(tab), now, sleepAfter, discardAfter);
                await ApplyAsync(tab, action);
            }
        }
        finally
        {
            _sweeping = false;
        }
    }

    /// <summary>Sleeps every background tab now, still respecting the audio and download rules.</summary>
    public async Task<int> SleepAllBackgroundTabsAsync(bool discard)
    {
        var count = 0;
        var now = DateTimeOffset.Now;
        foreach (var tab in _browser.AllTabs.Where(t => t.Host is not null).ToList())
        {
            var action = SleepPolicy.Decide(Facts(tab), now, TimeSpan.Zero, discard ? TimeSpan.Zero : null);
            if (await ApplyAsync(tab, action)) count++;
        }
        return count;
    }

    private TabSleepFacts Facts(TabViewModel tab) => new(
        tab.Lifecycle,
        _browser.IsVisible(tab),
        tab.LastActive,
        tab.IsPlayingAudio || (tab.Host?.IsPlayingAudio ?? false),
        tab.ActiveDownloads,
        HasUrl: tab.Url is not null);

    private async Task<bool> ApplyAsync(TabViewModel tab, SleepAction action)
    {
        switch (action)
        {
            case SleepAction.Suspend when tab.Host is { } host:
                if (await host.TrySuspendAsync() && !_browser.IsVisible(tab))
                {
                    tab.Lifecycle = TabLifecycle.Suspended;
                    tab.SleptAt = DateTimeOffset.Now;
                    SuspendedTotal++;
                    return true;
                }
                SuspendFailures++;
                return false;
            case SleepAction.Discard:
                if (_browser.Discard(tab))
                {
                    DiscardedTotal++;
                    return true;
                }
                return false;
            default:
                return false;
        }
    }
}
