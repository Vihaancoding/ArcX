using System.Collections.ObjectModel;
using ArcX.Core.Import;
using ArcX.Core.Models;
using ArcX.Core.Services;
using ArcX.Services;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using Microsoft.UI.Dispatching;
using Microsoft.Web.WebView2.Core;

namespace ArcX.ViewModels;

public sealed record ClosedTab(TabRecord Record, Guid SpaceId, int Index);

/// <summary>Central app state (MVVM view model), ported from BrowserState on macOS. All tab and
/// space mutations go through here.</summary>
public sealed partial class BrowserViewModel : ObservableObject, IWebHostEvents
{
    private const int HistoryLimit = 20_000;
    private const int ArchiveLimit = 2_000;

    private readonly DispatcherQueue _queue;
    private readonly DispatcherQueueTimer _saveTimer;
    private readonly WebContentService _web;
    private readonly HashSet<TabViewModel> _waking = new();
    private readonly List<ClosedTab> _closedTabs = new();
    private readonly List<string> _pendingProfileDeletes = new();
    private IBrowserShell? _shell;
    private bool _historyDirty, _bookmarksDirty, _archiveDirty, _started;

    public BrowserViewModel(AppPaths paths, DispatcherQueue queue)
    {
        Paths = paths;
        _queue = queue;
        Settings = JsonStore.Load<AppSettings>(paths.SettingsFile) ?? new AppSettings();
        var blockList = BlockList.LoadBundled();
        BlockedDomainCount = blockList.Domains.Count;
        _web = new WebContentService(paths, blockList, Settings);

        _saveTimer = queue.CreateTimer();
        _saveTimer.Interval = TimeSpan.FromSeconds(1);
        _saveTimer.IsRepeating = false;
        _saveTimer.Tick += (_, _) => SaveNow();

        CommandBar = new CommandBarViewModel(this);
        Find = new FindViewModel(this);
        Downloads = new DownloadsViewModel();
        Sleep = new TabSleepService(this, queue);
        Memory = new MemoryViewModel(this, _web, Sleep);
        Restore();
    }

    public AppPaths Paths { get; }
    public AppSettings Settings { get; }
    public int BlockedDomainCount { get; }
    public WebContentService Web => _web;

    public ObservableCollection<SpaceViewModel> Spaces { get; } = new();
    public ObservableCollection<FavoriteViewModel> Favorites { get; } = new();
    public ObservableCollection<ArchivedTab> Archive { get; } = new();
    public List<Bookmark> Bookmarks { get; private set; } = new();
    public List<HistoryEntry> History { get; private set; } = new();

    public CommandBarViewModel CommandBar { get; }
    public FindViewModel Find { get; }
    public DownloadsViewModel Downloads { get; }
    public MemoryViewModel Memory { get; }
    public TabSleepService Sleep { get; }

    [ObservableProperty] [NotifyPropertyChangedFor(nameof(SelectedTab), nameof(SpaceColorHex))] private SpaceViewModel? _currentSpace;
    [ObservableProperty] private bool _isSidebarVisible = true;
    [ObservableProperty] private double _sidebarWidth = 264;
    [ObservableProperty] [NotifyPropertyChangedFor(nameof(IsSplit))] private TabViewModel? _splitTab;
    [ObservableProperty] private bool _isFullScreen;

    public TabViewModel? SelectedTab => CurrentSpace?.SelectedTab;
    public bool IsSplit => SplitTab is not null;
    public bool HasClosedTabs => _closedTabs.Count > 0;
    public string SpaceColorHex => CurrentSpace?.ColorHex ?? SpacePalette.Colors[0];
    public IEnumerable<TabViewModel> AllTabs => Spaces.SelectMany(s => s.AllTabs);

    public SpaceViewModel? SpaceOf(TabViewModel tab) => Spaces.FirstOrDefault(s => s.AllTabs.Contains(tab));
    public TabViewModel? TabById(Guid id) => AllTabs.FirstOrDefault(t => t.Id == id);

    /// <summary>A tab is visible when it is the selected tab of the current space or its split partner.</summary>
    public bool IsVisible(TabViewModel tab) =>
        CurrentSpace is { } space && space.AllTabs.Contains(tab) && (space.SelectedTabId == tab.Id || SplitTab == tab);

    // MARK: Lifecycle

    public void Attach(IBrowserShell shell) => _shell = shell;

    public void Start()
    {
        if (_started) return;
        _started = true;
        DeletePendingProfiles();
        ArchiveStaleTodayTabs();
        foreach (var space in Spaces) space.IsCurrent = space == CurrentSpace;
        if (SelectedTab is { } tab)
        {
            tab.IsSelected = true;
            _ = WakeAsync(tab);
        }
        Sleep.Reschedule();
        UpdatePresentation();
    }

    private void Restore()
    {
        var session = JsonStore.Load<SessionRecord>(Paths.SessionFile);
        if (session is not null)
        {
            foreach (var record in session.Spaces) Spaces.Add(new SpaceViewModel(record));
            foreach (var favorite in session.Favorites) Favorites.Add(new FavoriteViewModel(favorite));
            IsSidebarVisible = session.SidebarVisible;
            SidebarWidth = session.SidebarWidth is > 180 and < 480 ? session.SidebarWidth : 264;
            _pendingProfileDeletes.AddRange(session.PendingProfileDeletes ?? new List<string>());
        }
        if (Spaces.Count == 0)
        {
            Spaces.Add(new SpaceViewModel(new SpaceRecord { Name = "Personal", ColorHex = SpacePalette.Colors[0], Icon = "person" }));
        }
        CurrentSpace = Spaces.FirstOrDefault(s => s.Id == session?.SelectedSpaceId) ?? Spaces[0];

        History = JsonStore.Load<List<HistoryEntry>>(Paths.HistoryFile) ?? new List<HistoryEntry>();
        Bookmarks = JsonStore.Load<List<Bookmark>>(Paths.BookmarksFile) ?? new List<Bookmark>();
        foreach (var item in JsonStore.Load<List<ArchivedTab>>(Paths.ArchiveFile) ?? new List<ArchivedTab>()) Archive.Add(item);
    }

    public void ScheduleSave()
    {
        _saveTimer.Stop();
        _saveTimer.Start();
    }

    public void SaveNow()
    {
        _saveTimer.Stop();
        var session = new SessionRecord
        {
            Spaces = Spaces.Select(s => s.ToRecord()).ToList(),
            SelectedSpaceId = CurrentSpace?.Id,
            Favorites = Favorites.Select(f => f.Bookmark).ToList(),
            SidebarVisible = IsSidebarVisible,
            SidebarWidth = SidebarWidth,
            PendingProfileDeletes = _pendingProfileDeletes.ToList(),
        };
        JsonStore.Save(Paths.SessionFile, session);
        JsonStore.Save(Paths.SettingsFile, Settings);
        if (_historyDirty) { _historyDirty = false; JsonStore.Save(Paths.HistoryFile, History); }
        if (_bookmarksDirty) { _bookmarksDirty = false; JsonStore.Save(Paths.BookmarksFile, Bookmarks); }
        if (_archiveDirty) { _archiveDirty = false; JsonStore.Save(Paths.ArchiveFile, Archive.ToList()); }
    }

    public void ApplySettings()
    {
        _web.Settings = Settings;
        _web.ApplyBlocking();
        Sleep.Reschedule();
        SettingsChanged?.Invoke(this, EventArgs.Empty);
        ScheduleSave();
    }

    public event EventHandler? SettingsChanged;

    // MARK: Web views

    /// <summary>Creates the tab's WebView2 if it is discarded, or resumes it if suspended.</summary>
    public async Task WakeAsync(TabViewModel tab)
    {
        tab.LastActive = DateTimeOffset.Now;
        if (tab.Host is { } existing)
        {
            if (tab.Lifecycle == TabLifecycle.Suspended)
            {
                existing.Resume();
                tab.Lifecycle = TabLifecycle.Awake;
            }
            return;
        }
        if (_shell is null || tab.Url is null || !_waking.Add(tab)) return;
        var space = SpaceOf(tab);
        if (space is null)
        {
            _waking.Remove(tab);
            return;
        }
        try
        {
            tab.ShowSnapshotOverlay = tab.Snapshot is not null;
            var host = await TabWebHost.CreateAsync(_web, tab, space.ProfileName, this, _shell);
            if (SpaceOf(tab) != space)
            {
                // Closed or moved to another space (another profile) while starting.
                host.Dispose();
                return;
            }
            tab.Host = host;
            tab.Lifecycle = TabLifecycle.Awake;
            space.ProfilePath ??= host.ProfilePath;
            host.Navigate(tab.Url);
            UpdatePresentation();
        }
        catch (Exception ex)
        {
            tab.ShowSnapshotOverlay = false;
            WebViewFailed?.Invoke(this, ex.Message);
        }
        finally
        {
            _waking.Remove(tab);
        }
    }

    public event EventHandler<string>? WebViewFailed;

    /// <summary>Disposes a background tab's WebView2, keeping URL, title, favicon and snapshot.
    /// Never discards visible tabs, tabs playing audio or tabs with running downloads.</summary>
    public bool Discard(TabViewModel tab, bool force = false)
    {
        if (tab.Host is not { } host) return false;
        if (!force && (IsVisible(tab) || tab.IsPlayingAudio || host.IsPlayingAudio || tab.ActiveDownloads > 0)) return false;
        tab.Url = host.CurrentUrl ?? tab.Url;
        tab.Host = null;
        host.Dispose();
        tab.Lifecycle = TabLifecycle.Discarded;
        tab.IsLoading = false;
        tab.SleptAt = DateTimeOffset.Now;
        return true;
    }

    public async Task CaptureSnapshotAsync(TabViewModel tab)
    {
        if (tab.Host is not { } host || tab.IsLoading) return;
        var bytes = await host.CaptureSnapshotAsync();
        if (bytes is not null) await tab.SetSnapshotAsync(bytes);
    }

    private async void UpdatePresentation(TabViewModel? lingering = null)
    {
        if (_shell is null) return;
        if (lingering is not null && lingering.Host is not null && !IsVisible(lingering))
        {
            _shell.ShowWebViews(SelectedTab, SplitTab, lingering);
            await Task.WhenAny(CaptureSnapshotAsync(lingering), Task.Delay(300));
        }
        _shell.ShowWebViews(SelectedTab, SplitTab, null);
    }

    // MARK: Tabs

    public void Select(TabViewModel tab)
    {
        var space = SpaceOf(tab);
        if (space is null) return;
        var previous = SelectedTab;
        if (previous is not null && previous != tab)
        {
            previous.LastActive = DateTimeOffset.Now;
            previous.IsSelected = false;
        }
        if (CurrentSpace != space)
        {
            SwitchSpaceCore(space);
        }
        if (SplitTab == tab) SplitTab = previous != tab ? previous : null;
        space.SelectedTabId = tab.Id;
        tab.IsSelected = true;
        OnPropertyChanged(nameof(SelectedTab));
        if (Find.IsOpen) Find.Hide();
        _ = WakeAsync(tab);
        UpdatePresentation(previous != tab ? previous : null);
        ScheduleSave();
    }

    public TabViewModel? NewTab(string? url, SpaceViewModel? target = null, bool select = true)
    {
        var space = target ?? CurrentSpace;
        if (space is null) return null;
        var tab = new TabViewModel(new TabRecord { Url = url, Title = url is null ? "New Tab" : UrlParser.DisplayHost(url) }, isPinned: false);
        space.TodayTabs.Insert(0, tab);
        if (select && space == CurrentSpace) Select(tab);
        else _ = WakeAsync(tab);
        ScheduleSave();
        return tab;
    }

    public void Open(string url, bool inNewTab)
    {
        if (inNewTab || SelectedTab is null) NewTab(url);
        else Load(url, SelectedTab);
    }

    public void OpenInput(string input, bool inNewTab) => Open(UrlParser.Destination(input, Settings.SearchEngine), inNewTab);

    public void Load(string url, TabViewModel tab)
    {
        tab.Url = url;
        if (tab.Host is { } host) host.Navigate(url);
        else
        {
            _ = tab.SetSnapshotAsync(null);
            _ = WakeAsync(tab);
        }
        ScheduleSave();
    }

    [RelayCommand]
    public void CloseSelectedTab()
    {
        if (SelectedTab is { } tab) CloseTab(tab);
    }

    public void CloseTab(TabViewModel tab)
    {
        var space = SpaceOf(tab);
        if (space is null) return;
        var wasSelected = space.SelectedTabId == tab.Id;
        if (SplitTab == tab) SplitTab = null;
        var nextIndex = 0;

        if (tab.IsPinned)
        {
            // Like Arc: closing a pinned tab unloads it but keeps it pinned.
            Discard(tab, force: true);
            _ = tab.SetSnapshotAsync(null);
        }
        else
        {
            var index = space.TodayTabs.IndexOf(tab);
            nextIndex = Math.Max(0, index);
            RememberClosed(tab, space, nextIndex);
            space.TodayTabs.Remove(tab);
            Discard(tab, force: true);
        }

        if (wasSelected)
        {
            tab.IsSelected = false;
            space.SelectedTabId = null;
            if (space.TodayTabs.Count > 0) Select(space.TodayTabs[Math.Min(nextIndex, space.TodayTabs.Count - 1)]);
            else
            {
                OnPropertyChanged(nameof(SelectedTab));
                UpdatePresentation();
            }
        }
        ScheduleSave();
    }

    private void RememberClosed(TabViewModel tab, SpaceViewModel space, int index)
    {
        _closedTabs.Add(new ClosedTab(tab.ToRecord(), space.Id, index));
        if (_closedTabs.Count > 50) _closedTabs.RemoveAt(0);
        OnPropertyChanged(nameof(HasClosedTabs));
    }

    public void ClearTodayTabs(SpaceViewModel space)
    {
        var selectedWasToday = space.TodayTabs.Any(t => t.Id == space.SelectedTabId);
        for (var i = 0; i < space.TodayTabs.Count; i++)
        {
            var tab = space.TodayTabs[i];
            RememberClosed(tab, space, i);
            if (SplitTab == tab) SplitTab = null;
            Discard(tab, force: true);
        }
        space.TodayTabs.Clear();
        if (selectedWasToday)
        {
            space.SelectedTabId = null;
            OnPropertyChanged(nameof(SelectedTab));
            UpdatePresentation();
        }
        ScheduleSave();
    }

    [RelayCommand]
    public void ReopenClosedTab()
    {
        if (_closedTabs.Count == 0) return;
        var closed = _closedTabs[^1];
        _closedTabs.RemoveAt(_closedTabs.Count - 1);
        OnPropertyChanged(nameof(HasClosedTabs));
        var space = Spaces.FirstOrDefault(s => s.Id == closed.SpaceId) ?? CurrentSpace;
        if (space is null) return;
        var tab = new TabViewModel(closed.Record, isPinned: false);
        space.TodayTabs.Insert(Math.Min(closed.Index, space.TodayTabs.Count), tab);
        Select(tab);
        ScheduleSave();
    }

    public void Duplicate(TabViewModel tab)
    {
        if (tab.Url is { } url) NewTab(url, SpaceOf(tab));
    }

    public void TogglePin(TabViewModel tab)
    {
        if (SpaceOf(tab) is not { } space) return;
        MoveTab(tab, space, pinned: !tab.IsPinned, before: null, folder: null, appendToTop: tab.IsPinned);
    }

    /// <summary>Single entry point for drag and drop and "Move to Space": reorders within a section,
    /// pins or unpins (dropping into the other section), files into folders and moves across spaces.
    /// <paramref name="folder"/> is the pinned folder to file into (null = loose). <paramref name="before"/>
    /// == null appends (or prepends when <paramref name="appendToTop"/>).</summary>
    public void MoveTab(TabViewModel tab, SpaceViewModel target, bool pinned, TabViewModel? before, string? folder, bool appendToTop = false)
    {
        if (before == tab || SpaceOf(tab) is not { } source) return;
        var crossSpace = source != target;
        var wasSelected = source.SelectedTabId == tab.Id;

        if (crossSpace)
        {
            if (SplitTab == tab) SplitTab = null;
            // A different space is a different WebView2 profile, so the web view is recreated later.
            Discard(tab, force: true);
        }

        source.PinnedTabs.Remove(tab);
        source.TodayTabs.Remove(tab);
        tab.IsPinned = pinned;
        tab.Folder = pinned ? folder : null;

        var list = pinned ? target.PinnedTabs : target.TodayTabs;
        var index = before is not null && list.IndexOf(before) is var i and >= 0 ? i : (appendToTop ? 0 : list.Count);
        list.Insert(index, tab);
        if (pinned) target.RebuildPinnedEntries();
        if (source != target) source.RebuildPinnedEntries();

        if (crossSpace && wasSelected)
        {
            tab.IsSelected = false;
            source.SelectedTabId = null;
            if (source == CurrentSpace && (source.TodayTabs.FirstOrDefault() ?? source.PinnedTabs.FirstOrDefault()) is { } next)
                Select(next);
            else
            {
                OnPropertyChanged(nameof(SelectedTab));
                UpdatePresentation();
            }
        }
        ScheduleSave();
    }

    public void MoveToFolder(TabViewModel tab, string? folder)
    {
        if (SpaceOf(tab) is not { } space) return;
        if (!tab.IsPinned)
        {
            MoveTab(tab, space, pinned: true, before: null, folder: folder);
            return;
        }
        tab.Folder = folder;
        space.RebuildPinnedEntries();
        ScheduleSave();
    }

    public void SelectAdjacentTab(int offset)
    {
        if (CurrentSpace is not { } space) return;
        var ordered = space.AllTabs.ToList();
        if (ordered.Count == 0) return;
        var current = ordered.FindIndex(t => t.Id == space.SelectedTabId);
        var next = ((Math.Max(current, 0) + offset) % ordered.Count + ordered.Count) % ordered.Count;
        Select(ordered[next]);
    }

    public void SelectTab(int index)
    {
        if (CurrentSpace is not { } space) return;
        var ordered = space.AllTabs.ToList();
        if (ordered.Count == 0) return;
        // Ctrl+9 always selects the last tab, like other browsers.
        Select(ordered[index >= 8 ? ordered.Count - 1 : Math.Min(index, ordered.Count - 1)]);
    }

    public void ToggleMute(TabViewModel tab)
    {
        tab.Host?.SetMuted(!tab.IsMuted);
    }

    // MARK: Favorites & bookmarks

    public void AddToFavorites(TabViewModel tab, int? index = null)
    {
        if (tab.Url is not { } url || Favorites.Any(f => f.Bookmark.Url == url)) return;
        var favorite = new FavoriteViewModel(new Bookmark { Title = tab.DisplayTitle, Url = url });
        Favorites.Insert(Math.Clamp(index ?? Favorites.Count, 0, Favorites.Count), favorite);
        ScheduleSave();
    }

    public void RemoveFavorite(FavoriteViewModel favorite)
    {
        Favorites.Remove(favorite);
        ScheduleSave();
    }

    public void OpenFavorite(FavoriteViewModel favorite)
    {
        var existing = CurrentSpace?.AllTabs.FirstOrDefault(t => t.Url == favorite.Bookmark.Url);
        if (existing is not null) Select(existing);
        else NewTab(favorite.Bookmark.Url);
    }

    public int AddBookmarks(IEnumerable<Bookmark> items)
    {
        var known = new HashSet<string>(Bookmarks.Select(b => b.Url));
        var added = 0;
        foreach (var item in items)
        {
            if (!known.Add(item.Url)) continue;
            Bookmarks.Add(item);
            added++;
        }
        if (added > 0)
        {
            _bookmarksDirty = true;
            ScheduleSave();
        }
        return added;
    }

    public void BookmarkCurrentTab()
    {
        if (SelectedTab is { Url: { } url } tab) AddBookmarks(new[] { new Bookmark { Title = tab.DisplayTitle, Url = url } });
    }

    public void RemoveBookmark(Bookmark bookmark)
    {
        Bookmarks.Remove(bookmark);
        _bookmarksDirty = true;
        ScheduleSave();
    }

    // MARK: History

    public void RecordHistory(string url, string title)
    {
        if (History.Count > 0 && History[^1] is var last && last.Url == url && DateTimeOffset.Now - last.Date < TimeSpan.FromMinutes(1))
        {
            if (title.Length > 0 && last.Title != title)
            {
                last.Title = title;
                _historyDirty = true;
            }
            return;
        }
        History.Add(new HistoryEntry { Url = url, Title = title, Date = DateTimeOffset.Now });
        if (History.Count > HistoryLimit) History.RemoveRange(0, History.Count - HistoryLimit);
        _historyDirty = true;
        ScheduleSave();
    }

    public void ClearHistory()
    {
        History.Clear();
        _historyDirty = true;
        ScheduleSave();
    }

    // MARK: Spaces

    public void SelectSpace(SpaceViewModel space)
    {
        if (space == CurrentSpace) return;
        var previous = SelectedTab;
        if (previous is not null) previous.LastActive = DateTimeOffset.Now;
        SwitchSpaceCore(space);
        if (Find.IsOpen) Find.Hide();
        if (space.SelectedTab is { } tab)
        {
            tab.IsSelected = true;
            _ = WakeAsync(tab);
        }
        OnPropertyChanged(nameof(SelectedTab));
        UpdatePresentation(previous);
        ScheduleSave();
    }

    private void SwitchSpaceCore(SpaceViewModel space)
    {
        var from = CurrentSpace is null ? 0 : Spaces.IndexOf(CurrentSpace);
        var to = Spaces.IndexOf(space);
        SplitTab = null;
        if (CurrentSpace is not null) CurrentSpace.IsCurrent = false;
        CurrentSpace = space;
        space.IsCurrent = true;
        _shell?.SpaceChanged(to >= from ? 1 : -1);
    }

    public void SelectSpace(int index)
    {
        if (index >= 0 && index < Spaces.Count) SelectSpace(Spaces[index]);
    }

    /// <summary>Moves to the neighbouring space. Returns false at either end.</summary>
    public bool SelectAdjacentSpace(int offset)
    {
        if (CurrentSpace is null) return false;
        var next = Spaces.IndexOf(CurrentSpace) + offset;
        if (next < 0 || next >= Spaces.Count) return false;
        SelectSpace(Spaces[next]);
        return true;
    }

    public SpaceViewModel AddSpace(string name, string colorHex, string icon)
    {
        var space = new SpaceViewModel(new SpaceRecord { Name = name, ColorHex = colorHex, Icon = icon });
        Spaces.Add(space);
        SelectSpace(space);
        ScheduleSave();
        return space;
    }

    public void UpdateSpace(SpaceViewModel space, string name, string colorHex, string icon)
    {
        space.Name = name;
        space.ColorHex = colorHex;
        space.Icon = icon;
        OnPropertyChanged(nameof(SpaceColorHex));
        ScheduleSave();
    }

    public void DeleteSpace(SpaceViewModel space)
    {
        if (Spaces.Count <= 1) return;
        var index = Spaces.IndexOf(space);
        var wasCurrent = space == CurrentSpace;
        // Delete the WebView2 profile (cookies, storage) while a web view of it is still alive;
        // otherwise remember its folder and remove it at the next launch, before WebView2 starts.
        var liveHost = space.AllTabs.Select(t => t.Host).FirstOrDefault(h => h is not null);
        var deleted = false;
        if (liveHost?.Core is { } core)
        {
            try { core.Profile.Delete(); deleted = true; }
            catch (Exception) { }
        }
        if (!deleted && space.ProfilePath is { } path) _pendingProfileDeletes.Add(path);
        foreach (var tab in space.AllTabs.ToList()) Discard(tab, force: true);
        Spaces.Remove(space);
        if (wasCurrent) SelectSpace(Spaces[Math.Max(0, index - 1)]);
        ScheduleSave();
    }

    public async Task ClearWebsiteDataAsync(SpaceViewModel space)
    {
        var host = space.AllTabs.Select(t => t.Host).FirstOrDefault(h => h is not null);
        if (host?.Core is { } core)
        {
            await core.Profile.ClearBrowsingDataAsync();
        }
    }

    private void DeletePendingProfiles()
    {
        foreach (var path in _pendingProfileDeletes.ToList())
        {
            try
            {
                var full = Path.GetFullPath(path);
                if (full.StartsWith(Path.GetFullPath(Paths.WebViewDataFolder), StringComparison.OrdinalIgnoreCase) && Directory.Exists(full))
                    Directory.Delete(full, recursive: true);
                _pendingProfileDeletes.Remove(path);
            }
            catch (IOException) { }
            catch (UnauthorizedAccessException) { }
        }
    }

    // MARK: Today tabs archive

    /// <summary>Unpinned tabs unused for the configured period (12 h by default) move to the archive.</summary>
    public void ArchiveStaleTodayTabs()
    {
        var limit = ArchivePolicy.Hours(Settings.ArchiveAfterHours);
        if (limit is null) return;
        var now = DateTimeOffset.Now;
        var changed = false;
        foreach (var space in Spaces)
        {
            var stale = space.TodayTabs.Where(t => ArchivePolicy.ShouldArchive(false, IsVisible(t),
                t.IsPlayingAudio, t.ActiveDownloads, t.LastActive, now, limit)).ToList();
            foreach (var tab in stale)
            {
                if (tab.Url is { } url)
                    Archive.Add(new ArchivedTab { Title = tab.DisplayTitle, Url = url, FaviconUrl = tab.FaviconUrl, SpaceName = space.Name, ArchivedAt = now });
                if (space.SelectedTabId == tab.Id) space.SelectedTabId = null;
                Discard(tab, force: true);
                space.TodayTabs.Remove(tab);
                changed = true;
            }
        }
        while (Archive.Count > ArchiveLimit) Archive.RemoveAt(0);
        if (changed)
        {
            _archiveDirty = true;
            OnPropertyChanged(nameof(SelectedTab));
            ScheduleSave();
        }
    }

    public void RestoreArchived(ArchivedTab item)
    {
        Archive.Remove(item);
        _archiveDirty = true;
        NewTab(item.Url);
    }

    public void ClearArchive()
    {
        Archive.Clear();
        _archiveDirty = true;
        ScheduleSave();
    }

    // MARK: Split view

    public void OpenSplit(TabViewModel tab)
    {
        if (CurrentSpace is not { } space || !space.AllTabs.Contains(tab) || tab == SelectedTab) return;
        SplitTab = tab;
        _ = WakeAsync(tab);
        UpdatePresentation();
    }

    [RelayCommand]
    public void ToggleSplit()
    {
        if (SplitTab is not null)
        {
            SplitTab.LastActive = DateTimeOffset.Now;
            SplitTab = null;
            UpdatePresentation();
            return;
        }
        if (CurrentSpace is not { } space || SelectedTab is not { } selected) return;
        var partner = space.TodayTabs.FirstOrDefault(t => t != selected) ?? space.PinnedTabs.FirstOrDefault(t => t != selected);
        if (partner is not null) OpenSplit(partner);
    }

    // MARK: Navigation commands

    [RelayCommand] public void GoBack() => SelectedTab?.Host?.GoBack();
    [RelayCommand] public void GoForward() => SelectedTab?.Host?.GoForward();

    [RelayCommand]
    public void Reload()
    {
        if (SelectedTab is not { } tab) return;
        if (tab.Host is { } host) host.Reload();
        else _ = WakeAsync(tab);
    }

    [RelayCommand] public void StopLoading() => SelectedTab?.Host?.Stop();

    /// <summary><paramref name="step"/> null resets to 100%.</summary>
    public void Zoom(double? step)
    {
        if (SelectedTab is not { } tab) return;
        tab.Zoom = step is { } s ? Math.Clamp(Math.Round((tab.Zoom + s) * 10) / 10, 0.5, 3) : 1;
        _ = tab.Host?.ApplyZoomAsync(tab.Zoom);
        ScheduleSave();
    }

    [RelayCommand]
    public void ToggleSidebar()
    {
        IsSidebarVisible = !IsSidebarVisible;
        ScheduleSave();
    }

    public void CopyCurrentLink()
    {
        if (SelectedTab?.Url is { } url) _shell?.CopyText(url);
    }

    // MARK: Command bar

    public CommandSearchInput BuildSearchInput(string query, CommandScope scope) => new()
    {
        Query = query,
        Scope = scope,
        Engine = Settings.SearchEngine,
        Tabs = Spaces.SelectMany(space => space.AllTabs.Select(t => new SearchableTab(t.Id, t.DisplayTitle, t.Url, t.FaviconUrl,
            space.Name, t.IsPinned, space == CurrentSpace, t == SelectedTab, t.LastActive))).ToList(),
        Spaces = Spaces.Select(s => new SearchableSpace(s.Id, s.Name, s.Icon, s.ColorHex, s.TabCount, s == CurrentSpace)).ToList(),
        Bookmarks = Favorites.Select(f => f.Bookmark).Concat(Bookmarks).ToList(),
        History = History,
        Commands = AvailableCommands().ToList(),
    };

    private IEnumerable<SearchableCommand> AvailableCommands()
    {
        var tab = SelectedTab;
        if (HasClosedTabs) yield return new("reopen", "Reopen Closed Tab", Helpers.Glyphs.Undo, "Ctrl+Shift+T", "undo restore");
        yield return new("sidebar", IsSidebarVisible ? "Hide Sidebar" : "Show Sidebar", Helpers.Glyphs.Sidebar, "Ctrl+S", "toggle focus");
        if (tab is not null)
        {
            yield return new("split", IsSplit ? "Close Split View" : "Open Split View", Helpers.Glyphs.Split, "Ctrl+Shift+=", "side by side");
            yield return new("pin", tab.IsPinned ? "Unpin Tab" : "Pin Tab", tab.IsPinned ? Helpers.Glyphs.Unpin : Helpers.Glyphs.Pin, "Ctrl+D", "keep");
            yield return new("favorite", "Add to Favorites", Helpers.Glyphs.Star, null, "bookmark");
            yield return new("bookmark", "Bookmark Tab", Helpers.Glyphs.Star, null, "save");
            yield return new("copy-link", "Copy Link", Helpers.Glyphs.Link, "Ctrl+Shift+C", "url share");
            yield return new("find", "Find on Page", Helpers.Glyphs.Find, "Ctrl+F", "search text");
            yield return new("zoom-in", "Zoom In", Helpers.Glyphs.ZoomIn, "Ctrl+=", "larger");
            yield return new("zoom-out", "Zoom Out", Helpers.Glyphs.ZoomOut, "Ctrl+-", "smaller");
            yield return new("zoom-reset", "Actual Size", Helpers.Glyphs.Search, "Ctrl+0", "zoom reset 100");
            yield return new("devtools", "Developer Tools", Helpers.Glyphs.Settings, "F12", "inspect console");
        }
        yield return new("switch-space", "Switch Space…", Helpers.Glyphs.Stack, "Ctrl+Shift+P", "workspace");
        yield return new("new-space", "New Space…", Helpers.Glyphs.Add, null, "workspace create");
        if (CurrentSpace is { } space)
        {
            yield return new("edit-space", "Edit Space…", Helpers.Glyphs.Edit, null, "rename color icon workspace");
            if (space.HasTodayTabs) yield return new("clear-today", "Clear Today's Tabs", Helpers.Glyphs.Close, null, "close all archive");
        }
        yield return new("history", "Show History", Helpers.Glyphs.History, "Ctrl+H", "bookmarks archive library");
        yield return new("downloads", "Show Downloads", Helpers.Glyphs.Download, "Ctrl+J", "files");
        yield return new("import", "Import from Arc…", Helpers.Glyphs.Import, null, "migrate bookmarks sidebar");
        yield return new("memory", "Tab Memory", Helpers.Glyphs.Memory, "Ctrl+Alt+M", "debug sleep performance");
        yield return new("sleep-all", "Sleep Background Tabs", Helpers.Glyphs.Sleep, null, "memory suspend");
        yield return new("settings", "Settings…", Helpers.Glyphs.Settings, "Ctrl+,", "preferences search engine");
    }

    public void ActivateCommandResult(CommandResult result, bool newTab)
    {
        switch (result.Kind)
        {
            case CommandResultKind.OpenUrl:
                Open(result.Payload, newTab);
                break;
            case CommandResultKind.SwitchTab when Guid.TryParse(result.Payload, out var tabId) && TabById(tabId) is { } tab:
                Select(tab);
                break;
            case CommandResultKind.SwitchSpace when Guid.TryParse(result.Payload, out var spaceId) && Spaces.FirstOrDefault(s => s.Id == spaceId) is { } space:
                SelectSpace(space);
                break;
            case CommandResultKind.RunCommand:
                RunCommand(result.Payload);
                break;
        }
    }

    public void RunCommand(string id)
    {
        var tab = SelectedTab;
        switch (id)
        {
            case "reopen": ReopenClosedTab(); break;
            case "sidebar": ToggleSidebar(); break;
            case "split": ToggleSplit(); break;
            case "pin" when tab is not null: TogglePin(tab); break;
            case "favorite" when tab is not null: AddToFavorites(tab); break;
            case "bookmark": BookmarkCurrentTab(); break;
            case "copy-link": CopyCurrentLink(); break;
            case "find": Find.Show(); break;
            case "zoom-in": Zoom(0.1); break;
            case "zoom-out": Zoom(-0.1); break;
            case "zoom-reset": Zoom(null); break;
            case "devtools": tab?.Host?.OpenDevTools(); break;
            case "switch-space": _queue.TryEnqueue(() => CommandBar.Open(newTab: false, CommandScope.Spaces)); break;
            case "new-space": _shell?.EditSpace(null); break;
            case "edit-space": _shell?.EditSpace(CurrentSpace); break;
            case "clear-today" when CurrentSpace is not null: ClearTodayTabs(CurrentSpace); break;
            case "history": _shell?.ShowLibrary("history"); break;
            case "downloads": _shell?.ShowLibrary("downloads"); break;
            case "import": _shell?.ShowArcImport(); break;
            case "memory": _shell?.ShowMemory(); break;
            case "sleep-all": _ = Sleep.SleepAllBackgroundTabsAsync(discard: false); break;
            case "settings": _shell?.ShowSettings(); break;
        }
    }

    // MARK: Arc import

    public string ImportArc(ParsedArcSidebar parsed, IEnumerable<Bookmark> bookmarks)
    {
        var lines = new List<string>();
        int spaces = 0, pinned = 0, today = 0, duplicates = 0;
        foreach (var arcSpace in parsed.Spaces)
        {
            var space = Spaces.FirstOrDefault(s => string.Equals(s.Name, arcSpace.Name, StringComparison.OrdinalIgnoreCase));
            if (space is null)
            {
                var color = arcSpace.ColorHex ?? SpacePalette.Colors[Spaces.Count % SpacePalette.Colors.Length];
                space = new SpaceViewModel(new SpaceRecord { Name = arcSpace.Name, ColorHex = color, Icon = arcSpace.Icon ?? "globe" });
                Spaces.Add(space);
                spaces++;
            }
            var known = new HashSet<string>(space.AllTabs.Select(t => t.Url).OfType<string>());
            foreach (var t in arcSpace.Pinned)
            {
                if (!known.Add(t.Url)) { duplicates++; continue; }
                space.PinnedTabs.Add(new TabViewModel(new TabRecord { Url = t.Url, Title = t.Title, Folder = t.Folder }, isPinned: true));
                pinned++;
            }
            foreach (var t in arcSpace.Unpinned)
            {
                if (!known.Add(t.Url)) { duplicates++; continue; }
                space.TodayTabs.Add(new TabViewModel(new TabRecord { Url = t.Url, Title = t.Title }, isPinned: false));
                today++;
            }
            space.RebuildPinnedEntries();
        }
        var favorites = 0;
        foreach (var f in parsed.Favorites)
        {
            if (Favorites.Any(x => x.Bookmark.Url == f.Url)) continue;
            Favorites.Add(new FavoriteViewModel(new Bookmark { Title = f.Title, Url = f.Url }));
            favorites++;
        }
        var marks = AddBookmarks(bookmarks);

        lines.Add($"Spaces: {spaces} created ({parsed.Spaces.Count} in Arc; same-name spaces were merged)");
        lines.Add($"Pinned tabs: {pinned} · Today tabs: {today} · duplicates skipped: {duplicates}");
        lines.Add($"Favorites: {favorites} · Bookmarks: {marks}");
        foreach (var (label, count) in parsed.Skipped) lines.Add($"Skipped {label}: {count}");
        lines.AddRange(parsed.Warnings);
        ScheduleSave();
        return string.Join(Environment.NewLine, lines);
    }

    // MARK: IWebHostEvents

    void IWebHostEvents.HostNavigated(TabViewModel tab, string url, string title)
    {
        RecordHistory(url, title);
        ScheduleSave();
    }

    void IWebHostEvents.HostPageLoaded(TabViewModel tab)
    {
        // Keep a fresh snapshot of the visible tab so a later discard can show it.
        var timer = _queue.CreateTimer();
        timer.Interval = TimeSpan.FromSeconds(1.2);
        timer.IsRepeating = false;
        timer.Tick += async (t, _) =>
        {
            t.Stop();
            if (IsVisible(tab)) await CaptureSnapshotAsync(tab);
        };
        timer.Start();
    }

    async Task IWebHostEvents.HostNewWindowAsync(TabViewModel opener, CoreWebView2NewWindowRequestedEventArgs args)
    {
        var space = SpaceOf(opener) ?? CurrentSpace;
        if (space is null || _shell is null) return;
        var tab = new TabViewModel(new TabRecord { Url = args.Uri, Title = UrlParser.DisplayHost(args.Uri) }, isPinned: false);
        var index = Math.Max(0, space.TodayTabs.IndexOf(opener));
        space.TodayTabs.Insert(opener.IsPinned ? 0 : index, tab);
        try
        {
            // Adopt the popup in the opener's profile so window.opener and sessions keep working.
            var host = await TabWebHost.CreateAsync(_web, tab, space.ProfileName, this, _shell);
            tab.Host = host;
            tab.Lifecycle = TabLifecycle.Awake;
            args.NewWindow = host.Core;
            args.Handled = true;
        }
        catch (Exception)
        {
            args.Handled = true;
            tab.Url = args.Uri;
            _ = WakeAsync(tab);
        }
        if (space == CurrentSpace) Select(tab);
        ScheduleSave();
    }

    void IWebHostEvents.HostDownloadStarting(TabViewModel tab, CoreWebView2DownloadStartingEventArgs args)
    {
        Downloads.Start(tab, args);
        DownloadStarted?.Invoke(this, EventArgs.Empty);
    }

    public event EventHandler? DownloadStarted;

    void IWebHostEvents.HostCloseRequested(TabViewModel tab) => CloseTab(tab);

    void IWebHostEvents.HostFullScreenChanged(TabViewModel tab, bool isFullScreen)
    {
        IsFullScreen = isFullScreen;
        _shell?.SetFullScreen(isFullScreen);
    }

    void IWebHostEvents.HostFindChanged(TabViewModel tab) => Find.Update(tab);

    void IWebHostEvents.HostProcessFailed(TabViewModel tab, CoreWebView2ProcessFailedKind kind)
    {
        if (kind is CoreWebView2ProcessFailedKind.RenderProcessExited or CoreWebView2ProcessFailedKind.RenderProcessUnresponsive)
        {
            if (IsVisible(tab)) tab.Host?.Reload();
            else Discard(tab, force: true);
        }
        else if (kind == CoreWebView2ProcessFailedKind.BrowserProcessExited)
        {
            Discard(tab, force: true);
            if (IsVisible(tab)) _ = WakeAsync(tab);
        }
    }
}
