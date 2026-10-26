using ArcX.Core.Services;

namespace ArcX.Core.Tests;

public class PolicyTests
{
    private static readonly DateTimeOffset Now = new(2026, 1, 1, 12, 0, 0, TimeSpan.Zero);
    private static readonly TimeSpan Sleep = TimeSpan.FromMinutes(10);
    private static readonly TimeSpan Discard = TimeSpan.FromMinutes(60);

    private static TabSleepFacts Tab(TimeSpan idle, TabLifecycle state = TabLifecycle.Awake, bool visible = false,
                                     bool audio = false, int downloads = 0) =>
        new(state, visible, Now - idle, audio, downloads, HasUrl: true);

    [Fact]
    public void SuspendsAfterSleepLimit()
    {
        Assert.Equal(SleepAction.None, SleepPolicy.Decide(Tab(TimeSpan.FromMinutes(9)), Now, Sleep, Discard));
        Assert.Equal(SleepAction.Suspend, SleepPolicy.Decide(Tab(TimeSpan.FromMinutes(10)), Now, Sleep, Discard));
    }

    [Fact]
    public void DiscardsLongIdleTabs()
    {
        Assert.Equal(SleepAction.None, SleepPolicy.Decide(Tab(TimeSpan.FromMinutes(30), TabLifecycle.Suspended), Now, Sleep, Discard));
        Assert.Equal(SleepAction.Discard, SleepPolicy.Decide(Tab(TimeSpan.FromMinutes(61), TabLifecycle.Suspended), Now, Sleep, Discard));
        Assert.Equal(SleepAction.None, SleepPolicy.Decide(Tab(TimeSpan.FromDays(1), TabLifecycle.Discarded), Now, Sleep, Discard));
    }

    [Fact]
    public void NeverSleepsVisibleAudioOrDownloadingTabs()
    {
        var idle = TimeSpan.FromHours(5);
        Assert.Equal(SleepAction.None, SleepPolicy.Decide(Tab(idle, visible: true), Now, Sleep, Discard));
        Assert.Equal(SleepAction.None, SleepPolicy.Decide(Tab(idle, audio: true), Now, Sleep, Discard));
        Assert.Equal(SleepAction.None, SleepPolicy.Decide(Tab(idle, downloads: 1), Now, Sleep, Discard));
    }

    [Fact]
    public void ZeroMinutesDisablesSleeping()
    {
        Assert.Null(SleepPolicy.Minutes(0));
        Assert.Equal(SleepAction.None, SleepPolicy.Decide(Tab(TimeSpan.FromDays(3)), Now, null, null));
    }

    [Fact]
    public void SweepIntervalIsClamped()
    {
        Assert.Equal(TimeSpan.FromSeconds(15), SleepPolicy.SweepInterval(TimeSpan.FromMinutes(1)));
        Assert.Equal(TimeSpan.FromSeconds(60), SleepPolicy.SweepInterval(TimeSpan.FromMinutes(10)));
    }

    [Fact]
    public void ArchivesTodayTabsAfterTwelveHours()
    {
        var limit = ArchivePolicy.Hours(12);
        Assert.False(ArchivePolicy.ShouldArchive(false, false, false, 0, Now.AddHours(-11), Now, limit));
        Assert.True(ArchivePolicy.ShouldArchive(false, false, false, 0, Now.AddHours(-12), Now, limit));
        Assert.False(ArchivePolicy.ShouldArchive(true, false, false, 0, Now.AddDays(-9), Now, limit));
        Assert.False(ArchivePolicy.ShouldArchive(false, true, false, 0, Now.AddDays(-9), Now, limit));
        Assert.False(ArchivePolicy.ShouldArchive(false, false, true, 0, Now.AddDays(-9), Now, limit));
    }
}
