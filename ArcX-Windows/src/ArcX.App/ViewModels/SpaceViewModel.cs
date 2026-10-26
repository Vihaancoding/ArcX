using System.Collections.ObjectModel;
using ArcX.Core.Models;
using CommunityToolkit.Mvvm.ComponentModel;

namespace ArcX.ViewModels;

/// <summary>A row in the Pinned section: a folder header or a pinned tab (possibly inside a folder).</summary>
public sealed partial class PinnedEntry : ObservableObject
{
    private PinnedEntry(string? folder, TabViewModel? tab, bool collapsed, int count)
    {
        FolderName = folder;
        Tab = tab;
        _isCollapsed = collapsed;
        Count = count;
    }

    public static PinnedEntry ForFolder(string name, bool collapsed, int count) => new(name, null, collapsed, count);
    public static PinnedEntry ForTab(TabViewModel tab) => new(tab.Folder, tab, false, 0);

    public string? FolderName { get; }
    public TabViewModel? Tab { get; }
    public int Count { get; }
    public string CountText => Count.ToString();
    public bool IsFolder => Tab is null;
    public bool IsIndented => Tab is not null && Tab.Folder is not null;
    public string FolderLeaf => FolderName?.Split(" / ").Last() ?? "";

    [ObservableProperty] [NotifyPropertyChangedFor(nameof(FolderGlyph), nameof(ChevronGlyph))] private bool _isCollapsed;

    public string FolderGlyph => IsCollapsed ? Helpers.Glyphs.Folder : Helpers.Glyphs.FolderOpen;
    public string ChevronGlyph => IsCollapsed ? Helpers.Glyphs.ChevronRight : Helpers.Glyphs.ChevronDown;
}

/// <summary>A Space: name, color, icon, its own tabs, and its own WebView2 profile (isolated,
/// persistent cookies and storage).</summary>
public sealed partial class SpaceViewModel : ObservableObject
{
    public SpaceViewModel(SpaceRecord record)
    {
        Id = record.Id;
        _name = record.Name;
        _colorHex = record.ColorHex;
        _icon = record.Icon;
        ProfileName = string.IsNullOrEmpty(record.ProfileName) ? NewProfileName() : record.ProfileName;
        foreach (var t in record.Pinned) PinnedTabs.Add(new TabViewModel(t, isPinned: true));
        foreach (var t in record.Tabs) TodayTabs.Add(new TabViewModel(t, isPinned: false));
        foreach (var f in record.CollapsedFolders) CollapsedFolders.Add(f);
        SelectedTabId = record.SelectedTabId;
        PinnedTabs.CollectionChanged += (_, _) => RebuildPinnedEntries();
        TodayTabs.CollectionChanged += (_, _) =>
        {
            OnPropertyChanged(nameof(TabCount));
            OnPropertyChanged(nameof(HasTodayTabs));
        };
        RebuildPinnedEntries();
    }

    /// <summary>WebView2 profile names allow letters, digits, '_', '-' and '.', up to 64 chars.</summary>
    public static string NewProfileName() => "space-" + Guid.NewGuid().ToString("N");

    public Guid Id { get; }
    public string ProfileName { get; }
    /// <summary>Profile folder on disk, known once a WebView2 of this space has started.</summary>
    public string? ProfilePath { get; set; }

    [ObservableProperty] private string _name;
    [ObservableProperty] private string _colorHex;
    [ObservableProperty] private string _icon;
    [ObservableProperty] private bool _isCurrent;

    public ObservableCollection<TabViewModel> PinnedTabs { get; } = new();
    public ObservableCollection<TabViewModel> TodayTabs { get; } = new();
    public ObservableCollection<PinnedEntry> PinnedEntries { get; } = new();
    public HashSet<string> CollapsedFolders { get; } = new();

    public Guid? SelectedTabId { get; set; }

    public IEnumerable<TabViewModel> AllTabs => PinnedTabs.Concat(TodayTabs);
    public int TabCount => PinnedTabs.Count + TodayTabs.Count;
    public TabViewModel? SelectedTab => SelectedTabId is { } id ? AllTabs.FirstOrDefault(t => t.Id == id) : null;
    public bool HasTodayTabs => TodayTabs.Count > 0;

    public IReadOnlyList<string> Folders => PinnedTabs.Select(t => t.Folder).OfType<string>().Distinct().ToList();

    /// <summary>Loose pinned tabs first, then folders with their tabs, in first-appearance order.</summary>
    public void RebuildPinnedEntries()
    {
        PinnedEntries.Clear();
        foreach (var tab in PinnedTabs.Where(t => t.Folder is null)) PinnedEntries.Add(PinnedEntry.ForTab(tab));
        foreach (var folder in Folders)
        {
            var tabs = PinnedTabs.Where(t => t.Folder == folder).ToList();
            var collapsed = CollapsedFolders.Contains(folder);
            PinnedEntries.Add(PinnedEntry.ForFolder(folder, collapsed, tabs.Count));
            if (!collapsed) foreach (var tab in tabs) PinnedEntries.Add(PinnedEntry.ForTab(tab));
        }
        OnPropertyChanged(nameof(TabCount));
    }

    public void ToggleFolder(string folder)
    {
        if (!CollapsedFolders.Remove(folder)) CollapsedFolders.Add(folder);
        RebuildPinnedEntries();
    }

    public SpaceRecord ToRecord() => new()
    {
        Id = Id,
        Name = Name,
        ColorHex = ColorHex,
        Icon = Icon,
        ProfileName = ProfileName,
        Pinned = PinnedTabs.Select(t => t.ToRecord()).ToList(),
        Tabs = TodayTabs.Select(t => t.ToRecord()).ToList(),
        CollapsedFolders = CollapsedFolders.ToList(),
        SelectedTabId = SelectedTabId,
    };
}
