using ArcX.Core.Import;

namespace ArcX.Core.Tests;

public class ArcImportTests
{
    // Shape taken from real StorableSidebar.json files (macOS and Windows use the same layout).
    private const string Sample = """
    {
      "sidebar": {
        "containers": [
          { "global": {} },
          {
            "spaces": [
              "S1",
              { "id": "S1", "title": "Work",
                "newContainerIDs": [ { "pinned": {} }, "P1", { "unpinned": {} }, "U1" ],
                "customInfo": { "iconType": { "emoji_v2": "💼" },
                                "windowTheme": { "primaryColorPalette": { "midTone": { "red": 0.2, "green": 0.4, "blue": 1.0 } } } } }
            ],
            "items": [
              "TOP", { "id": "TOP", "childrenIds": ["F1"], "data": { "itemContainer": { "containerType": { "topApps": { "_0": { "default": {} } } } } } },
              "F1", { "id": "F1", "title": null, "childrenIds": [], "data": { "tab": { "savedURL": "https://mail.google.com/", "savedTitle": "Gmail" } } },
              "P1", { "id": "P1", "childrenIds": ["T1", "D1"], "data": { "itemContainer": { "containerType": { "spaceItems": { "_0": "S1" } } } } },
              "T1", { "id": "T1", "title": "Docs", "childrenIds": [], "data": { "tab": { "savedURL": "https://docs.example.com/" } } },
              "D1", { "id": "D1", "title": "Projects", "childrenIds": ["T2", "E1"], "data": { "list": {} } },
              "T2", { "id": "T2", "title": null, "childrenIds": [], "data": { "tab": { "savedURL": "https:\/\/github.com\/arcx", "savedTitle": "ArcX" } } },
              "E1", { "id": "E1", "title": "Board", "childrenIds": [], "data": { "easel": {} } },
              "U1", { "id": "U1", "childrenIds": ["T3"], "data": { "itemContainer": { "containerType": { "spaceItems": { "_0": "S1" } } } } },
              "T3", { "id": "T3", "title": "News", "childrenIds": [], "data": { "tab": { "savedURL": "https://news.example.com/" } } }
            ]
          }
        ]
      }
    }
    """;

    [Fact]
    public void ParsesSpacesPinnedFoldersFavoritesAndToday()
    {
        var result = ArcSidebarParser.Parse(Sample);
        var space = Assert.Single(result.Spaces);
        Assert.Equal("Work", space.Name);
        Assert.Equal("💼", space.Icon);
        Assert.Equal("#3366FF", space.ColorHex);
        Assert.Equal(new[] { "Docs", "ArcX" }, space.Pinned.Select(t => t.Title));
        Assert.Equal("Projects", space.Pinned[1].Folder);
        Assert.Equal("https://github.com/arcx", space.Pinned[1].Url);
        Assert.Equal("News", Assert.Single(space.Unpinned).Title);
        Assert.Equal("Gmail", Assert.Single(result.Favorites).Title);
        Assert.Equal(1, result.Skipped["Easels"]);
    }

    [Fact]
    public void RejectsInvalidJson() => Assert.Throws<ArcImportException>(() => ArcSidebarParser.Parse("not json"));

    [Fact]
    public void ParsesChromiumBookmarks()
    {
        const string json = """
        { "roots": { "bookmark_bar": { "type": "folder", "name": "Bar", "children": [
            { "type": "url", "name": "Example", "url": "https://example.com/" },
            { "type": "folder", "name": "Dev", "children": [ { "type": "url", "name": "MDN", "url": "https://developer.mozilla.org/" } ] } ] } } }
        """;
        var marks = ChromiumBookmarksParser.Parse(json);
        Assert.Equal(2, marks.Count);
        Assert.Equal("Dev", marks[1].Folder);
    }

    [Fact]
    public void LocatorLooksInsideThePackageFolder()
    {
        var root = Path.Combine(Path.GetTempPath(), "arcx-loc-" + Guid.NewGuid());
        var arc = Path.Combine(root, "Packages", "TheBrowserCompany.Arc_ttt1ap7aakyb4", "LocalCache", "Local", "Arc");
        Directory.CreateDirectory(arc);
        File.WriteAllText(Path.Combine(arc, ArcLocator.SidebarFileName), "{}");
        Assert.Equal(arc, ArcLocator.FindArcFolder(root));
        Directory.Delete(root, recursive: true);
    }
}
