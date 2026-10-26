using System.Text.Json.Serialization;

namespace ArcX.Core.Models;

/// <summary>Serializable snapshot of a tab, used for persistence and for "reopen closed tab".</summary>
public sealed class TabRecord
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string? Url { get; set; }
    public string Title { get; set; } = "";
    public string? FaviconUrl { get; set; }
    /// <summary>Folder path for pinned tabs ("Work / Docs"); null when loose.</summary>
    public string? Folder { get; set; }
    public double? Zoom { get; set; }
    public DateTimeOffset LastActive { get; set; } = DateTimeOffset.Now;
}

public sealed class SpaceRecord
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Name { get; set; } = "Space";
    public string ColorHex { get; set; } = SpacePalette.Colors[0];
    /// <summary>A key from <see cref="SpaceIcons"/> or a literal emoji.</summary>
    public string Icon { get; set; } = "person";
    /// <summary>WebView2 profile name. Each space has its own cookies, storage and cache.</summary>
    public string ProfileName { get; set; } = "";
    public List<TabRecord> Pinned { get; set; } = new();
    public List<TabRecord> Tabs { get; set; } = new();
    public List<string> CollapsedFolders { get; set; } = new();
    public Guid? SelectedTabId { get; set; }
}

public sealed class SessionRecord
{
    public const int CurrentVersion = 1;

    public int Version { get; set; } = CurrentVersion;
    public List<SpaceRecord> Spaces { get; set; } = new();
    public Guid? SelectedSpaceId { get; set; }
    public List<Bookmark> Favorites { get; set; } = new();
    public bool SidebarVisible { get; set; } = true;
    public double SidebarWidth { get; set; } = 264;
    /// <summary>WebView2 profile folders of deleted spaces, removed at the next launch.</summary>
    public List<string>? PendingProfileDeletes { get; set; }
}

public sealed class Bookmark
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Title { get; set; } = "";
    public string Url { get; set; } = "";
    public string? Folder { get; set; }
}

public sealed class HistoryEntry
{
    public string Url { get; set; } = "";
    public string Title { get; set; } = "";
    public DateTimeOffset Date { get; set; } = DateTimeOffset.Now;
}

/// <summary>A Today tab that was archived automatically after a period of inactivity.</summary>
public sealed class ArchivedTab
{
    public Guid Id { get; set; } = Guid.NewGuid();
    public string Title { get; set; } = "";
    public string Url { get; set; } = "";
    public string? FaviconUrl { get; set; }
    public string SpaceName { get; set; } = "";
    public DateTimeOffset ArchivedAt { get; set; } = DateTimeOffset.Now;
}

[JsonConverter(typeof(JsonStringEnumConverter))]
public enum AppTheme { System, Light, Dark }

public sealed class AppSettings
{
    public SearchEngineKind SearchEngine { get; set; } = SearchEngineKind.Google;
    /// <summary>Background tabs are suspended after this many minutes. 0 = never.</summary>
    public int SleepAfterMinutes { get; set; } = 10;
    /// <summary>Suspended tabs have their WebView2 disposed after this many minutes. 0 = never.</summary>
    public int DiscardAfterMinutes { get; set; } = 60;
    /// <summary>Unpinned Today tabs are archived after this many hours. 0 = never.</summary>
    public int ArchiveAfterHours { get; set; } = 12;
    public bool ContentBlockingEnabled { get; set; } = true;
    public AppTheme Theme { get; set; } = AppTheme.System;
}
