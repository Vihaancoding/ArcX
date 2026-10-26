namespace ArcX.Core.Services;

/// <summary>Lifecycle of a tab's web content.</summary>
public enum TabLifecycle
{
    /// <summary>WebView2 exists and runs.</summary>
    Awake,
    /// <summary>WebView2 exists but was suspended with TrySuspendAsync (renderer frozen, memory trimmed).</summary>
    Suspended,
    /// <summary>WebView2 was disposed; only URL, title, favicon and snapshot remain.</summary>
    Discarded,
}

public enum SleepAction { None, Suspend, Discard }

/// <summary>Inputs the sleep policy needs about a tab, gathered by the app from WebView2.</summary>
public readonly record struct TabSleepFacts(
    TabLifecycle Lifecycle,
    bool IsVisible,
    DateTimeOffset LastActive,
    bool IsPlayingAudio,
    int ActiveDownloads,
    bool HasUrl);

/// <summary>Two-stage tab sleeping. After <c>sleepAfter</c> a background tab is suspended; after
/// <c>discardAfter</c> its WebView2 is disposed. Visible tabs, tabs playing audio and tabs with
/// running downloads are never touched.</summary>
public static class SleepPolicy
{
    public static SleepAction Decide(TabSleepFacts tab, DateTimeOffset now, TimeSpan? sleepAfter, TimeSpan? discardAfter)
    {
        if (tab.Lifecycle == TabLifecycle.Discarded) return SleepAction.None;
        if (tab.IsVisible || tab.IsPlayingAudio || tab.ActiveDownloads > 0 || !tab.HasUrl) return SleepAction.None;

        var idle = now - tab.LastActive;
        if (discardAfter is { } discard && idle >= discard) return SleepAction.Discard;
        if (tab.Lifecycle == TabLifecycle.Awake && sleepAfter is { } sleep && idle >= sleep) return SleepAction.Suspend;
        return SleepAction.None;
    }

    public static TimeSpan? Minutes(int minutes) => minutes > 0 ? TimeSpan.FromMinutes(minutes) : null;

    /// <summary>How often to sweep: a quarter of the shortest limit, clamped to 15–60 s.</summary>
    public static TimeSpan SweepInterval(TimeSpan? sleepAfter)
    {
        var limit = sleepAfter ?? TimeSpan.FromMinutes(10);
        var seconds = Math.Clamp(limit.TotalSeconds / 4, 15, 60);
        return TimeSpan.FromSeconds(seconds);
    }
}

/// <summary>Today (unpinned) tabs are archived after a period of inactivity, 12 h by default.</summary>
public static class ArchivePolicy
{
    public static TimeSpan? Hours(int hours) => hours > 0 ? TimeSpan.FromHours(hours) : null;

    public static bool ShouldArchive(bool isPinned, bool isVisible, bool isPlayingAudio, int activeDownloads,
                                     DateTimeOffset lastActive, DateTimeOffset now, TimeSpan? archiveAfter)
    {
        if (archiveAfter is not { } limit) return false;
        if (isPinned || isVisible || isPlayingAudio || activeDownloads > 0) return false;
        return now - lastActive >= limit;
    }
}
