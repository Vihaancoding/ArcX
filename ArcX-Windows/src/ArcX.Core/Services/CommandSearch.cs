using ArcX.Core.Models;

namespace ArcX.Core.Services;

public enum CommandSection { Suggestions, Tabs, Spaces, Bookmarks, History, Commands }

public enum CommandResultKind { OpenUrl, SwitchTab, SwitchSpace, RunCommand }

public enum CommandScope { All, Spaces }

public sealed record CommandResult(
    string Id,
    CommandSection Section,
    CommandResultKind Kind,
    string Title,
    string? Subtitle,
    /// <summary>URL for OpenUrl, tab/space id for switch results, command id for RunCommand.</summary>
    string Payload,
    string? Glyph = null,
    string? Shortcut = null,
    string? FaviconUrl = null,
    string? SpaceColorHex = null,
    string? SpaceIcon = null);

public sealed record CommandGroup(CommandSection Section, IReadOnlyList<CommandResult> Items)
{
    public string Header => Section.ToString();
}

public sealed record SearchableTab(Guid Id, string Title, string? Url, string? FaviconUrl, string SpaceName,
                                   bool IsPinned, bool IsInCurrentSpace, bool IsSelected, DateTimeOffset LastActive);

public sealed record SearchableSpace(Guid Id, string Name, string Icon, string ColorHex, int TabCount, bool IsCurrent);

public sealed record SearchableCommand(string Id, string Title, string Glyph, string? Shortcut, string Keywords = "");

public sealed class CommandSearchInput
{
    public string Query { get; init; } = "";
    public CommandScope Scope { get; init; } = CommandScope.All;
    public SearchEngineKind Engine { get; init; } = SearchEngineKind.Google;
    public IReadOnlyList<SearchableTab> Tabs { get; init; } = Array.Empty<SearchableTab>();
    public IReadOnlyList<SearchableSpace> Spaces { get; init; } = Array.Empty<SearchableSpace>();
    public IReadOnlyList<Bookmark> Bookmarks { get; init; } = Array.Empty<Bookmark>();
    /// <summary>Oldest first, as stored.</summary>
    public IReadOnlyList<HistoryEntry> History { get; init; } = Array.Empty<HistoryEntry>();
    public IReadOnlyList<SearchableCommand> Commands { get; init; } = Array.Empty<SearchableCommand>();
}

/// <summary>Builds the grouped command bar results from in-memory data only. No preview web views,
/// no network. Same grouping and limits as the macOS command bar.</summary>
public static class CommandSearch
{
    public static IReadOnlyList<CommandGroup> Build(CommandSearchInput input)
    {
        var query = input.Query.Trim();
        var needle = query.ToLowerInvariant();
        var groups = new List<CommandGroup>();

        if (input.Scope == CommandScope.Spaces)
        {
            Add(groups, CommandSection.Spaces, SpaceItems(input, needle, includeCurrent: true));
            return groups;
        }

        if (query.Length == 0)
        {
            var recent = input.Tabs.Where(t => t.IsInCurrentSpace && !t.IsSelected)
                                   .OrderByDescending(t => t.LastActive).Take(5).Select(TabItem);
            Add(groups, CommandSection.Tabs, recent);
            Add(groups, CommandSection.Spaces, SpaceItems(input, "", includeCurrent: false));
            Add(groups, CommandSection.Commands, CommandItems(input, "").Take(5));
            return groups;
        }

        var seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

        var suggestions = new List<CommandResult>();
        if (UrlParser.TryParse(query) is { } url)
        {
            suggestions.Add(new CommandResult("go:" + url, CommandSection.Suggestions, CommandResultKind.OpenUrl,
                url, "Open website", url, Glyph: ""));
            seen.Add(url);
        }
        suggestions.Add(new CommandResult("search:" + query, CommandSection.Suggestions, CommandResultKind.OpenUrl,
            query, "Search " + SearchEngines.Name(input.Engine), SearchEngines.SearchUrl(input.Engine, query), Glyph: ""));
        Add(groups, CommandSection.Suggestions, suggestions);

        bool Matches(string title, string? u) =>
            title.Contains(needle, StringComparison.OrdinalIgnoreCase) ||
            (u?.Contains(needle, StringComparison.OrdinalIgnoreCase) ?? false);

        var tabs = input.Tabs.Where(t => Matches(t.Title, t.Url)).Take(6).ToList();
        foreach (var t in tabs) if (t.Url != null) seen.Add(t.Url);
        Add(groups, CommandSection.Tabs, tabs.Select(TabItem));

        Add(groups, CommandSection.Spaces, SpaceItems(input, needle, includeCurrent: false));

        var marks = new List<CommandResult>();
        foreach (var mark in input.Bookmarks)
        {
            if (marks.Count >= 4) break;
            if (!Matches(mark.Title, mark.Url) || !seen.Add(mark.Url)) continue;
            marks.Add(new CommandResult("bm:" + mark.Id, CommandSection.Bookmarks, CommandResultKind.OpenUrl,
                string.IsNullOrEmpty(mark.Title) ? mark.Url : mark.Title, UrlParser.DisplayHost(mark.Url), mark.Url,
                Glyph: ""));
        }
        Add(groups, CommandSection.Bookmarks, marks);

        var past = new List<CommandResult>();
        for (var i = input.History.Count - 1; i >= 0 && past.Count < 5; i--)
        {
            var entry = input.History[i];
            if (!Matches(entry.Title, entry.Url) || !seen.Add(entry.Url)) continue;
            past.Add(new CommandResult("h:" + i, CommandSection.History, CommandResultKind.OpenUrl,
                string.IsNullOrEmpty(entry.Title) ? entry.Url : entry.Title, UrlParser.DisplayHost(entry.Url), entry.Url,
                Glyph: ""));
        }
        Add(groups, CommandSection.History, past);

        Add(groups, CommandSection.Commands, CommandItems(input, needle).Take(6));
        return groups;
    }

    private static void Add(List<CommandGroup> groups, CommandSection section, IEnumerable<CommandResult> items)
    {
        var list = items.ToList();
        if (list.Count > 0) groups.Add(new CommandGroup(section, list));
    }

    private static CommandResult TabItem(SearchableTab tab)
    {
        var subtitle = tab.IsPinned ? tab.SpaceName + " · Pinned" : tab.SpaceName;
        return new CommandResult("tab:" + tab.Id, CommandSection.Tabs, CommandResultKind.SwitchTab,
            string.IsNullOrEmpty(tab.Title) ? UrlParser.DisplayHost(tab.Url) : tab.Title, subtitle, tab.Id.ToString(),
            Glyph: "", Shortcut: "Switch to Tab", FaviconUrl: tab.FaviconUrl);
    }

    private static IEnumerable<CommandResult> SpaceItems(CommandSearchInput input, string needle, bool includeCurrent)
    {
        for (var i = 0; i < input.Spaces.Count; i++)
        {
            var space = input.Spaces[i];
            if (!includeCurrent && space.IsCurrent) continue;
            if (needle.Length > 0 && !space.Name.Contains(needle, StringComparison.OrdinalIgnoreCase) && !"space".Contains(needle))
                continue;
            yield return new CommandResult("space:" + space.Id, CommandSection.Spaces, CommandResultKind.SwitchSpace,
                space.Name, space.TabCount == 1 ? "1 tab" : $"{space.TabCount} tabs", space.Id.ToString(),
                Shortcut: i < 9 ? $"Alt+{i + 1}" : null, SpaceColorHex: space.ColorHex, SpaceIcon: space.Icon);
        }
    }

    private static IEnumerable<CommandResult> CommandItems(CommandSearchInput input, string needle) =>
        input.Commands
            .Where(c => needle.Length == 0 ||
                        c.Title.Contains(needle, StringComparison.OrdinalIgnoreCase) ||
                        c.Keywords.Contains(needle, StringComparison.OrdinalIgnoreCase))
            .Select(c => new CommandResult("cmd:" + c.Id, CommandSection.Commands, CommandResultKind.RunCommand,
                c.Title, null, c.Id, Glyph: c.Glyph, Shortcut: c.Shortcut));
}
