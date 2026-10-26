using ArcX.Core.Models;
using ArcX.Core.Services;

namespace ArcX.Core.Tests;

public class CommandSearchTests
{
    private static readonly Guid SpaceA = Guid.NewGuid();
    private static readonly Guid SpaceB = Guid.NewGuid();

    private static CommandSearchInput Input(string query, CommandScope scope = CommandScope.All) => new()
    {
        Query = query,
        Scope = scope,
        Tabs = new[]
        {
            new SearchableTab(Guid.NewGuid(), "GitHub", "https://github.com/", null, "Personal", true, true, true, DateTimeOffset.Now),
            new SearchableTab(Guid.NewGuid(), "Swift Forums", "https://forums.swift.org/", null, "Personal", false, true, false, DateTimeOffset.Now.AddMinutes(-5)),
        },
        Spaces = new[]
        {
            new SearchableSpace(SpaceA, "Personal", "person", "#7C5CFF", 2, true),
            new SearchableSpace(SpaceB, "Work", "work", "#FF5C8A", 0, false),
        },
        Bookmarks = new[] { new Bookmark { Title = "GitHub", Url = "https://github.com/" }, new Bookmark { Title = "Git docs", Url = "https://git-scm.com/" } },
        History = new[] { new HistoryEntry { Title = "Git book", Url = "https://git-scm.com/book" } },
        Commands = new[] { new SearchableCommand("split", "Open Split View", "", "Ctrl+Shift+=", "side by side") },
    };

    [Fact]
    public void EmptyQueryShowsRecentTabsSpacesAndCommands()
    {
        var groups = CommandSearch.Build(Input(""));
        Assert.Equal(new[] { CommandSection.Tabs, CommandSection.Spaces, CommandSection.Commands }, groups.Select(g => g.Section));
        Assert.Equal("Swift Forums", Assert.Single(groups[0].Items).Title);
        Assert.Equal("Work", Assert.Single(groups[1].Items).Title);
    }

    [Fact]
    public void QueryGroupsResultsAndDeduplicatesUrls()
    {
        var groups = CommandSearch.Build(Input("git"));
        var sections = groups.Select(g => g.Section).ToList();
        Assert.Equal(CommandSection.Suggestions, sections[0]);
        Assert.Contains(CommandSection.Tabs, sections);
        var bookmarks = groups.Single(g => g.Section == CommandSection.Bookmarks).Items;
        Assert.DoesNotContain(bookmarks, b => b.Payload == "https://github.com/");
        Assert.Contains(groups.Single(g => g.Section == CommandSection.History).Items, h => h.Payload == "https://git-scm.com/book");
        Assert.Equal("Search Google", groups[0].Items.Last().Subtitle);
    }

    [Fact]
    public void UrlInputSuggestsOpeningIt()
    {
        var first = CommandSearch.Build(Input("example.com"))[0].Items[0];
        Assert.Equal(CommandResultKind.OpenUrl, first.Kind);
        Assert.Equal("https://example.com/", first.Payload);
    }

    [Fact]
    public void CommandsMatchKeywords()
    {
        var groups = CommandSearch.Build(Input("side"));
        Assert.Equal("split", groups.Single(g => g.Section == CommandSection.Commands).Items[0].Payload);
    }

    [Fact]
    public void SpacesScopeListsEverySpace()
    {
        var groups = CommandSearch.Build(Input("", CommandScope.Spaces));
        Assert.Equal(2, Assert.Single(groups).Items.Count);
    }
}
