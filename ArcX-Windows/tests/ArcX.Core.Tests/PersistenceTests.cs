using ArcX.Core.Models;
using ArcX.Core.Services;

namespace ArcX.Core.Tests;

public class PersistenceTests
{
    [Fact]
    public void SessionRoundTrips()
    {
        var paths = new AppPaths(Path.Combine(Path.GetTempPath(), "arcx-tests-" + Guid.NewGuid()));
        var space = new SpaceRecord { Name = "Work", ProfileName = "space-1", Icon = "work" };
        space.Pinned.Add(new TabRecord { Url = "https://github.com/", Title = "GitHub", Folder = "Dev" });
        var session = new SessionRecord { Spaces = { space }, SelectedSpaceId = space.Id };

        JsonStore.Save(paths.SessionFile, session);
        var loaded = JsonStore.Load<SessionRecord>(paths.SessionFile);

        Assert.NotNull(loaded);
        Assert.Equal("Work", loaded!.Spaces[0].Name);
        Assert.Equal("Dev", loaded.Spaces[0].Pinned[0].Folder);
        Assert.Equal(space.Id, loaded.SelectedSpaceId);
        Directory.Delete(paths.Root, recursive: true);
    }

    [Fact]
    public void CorruptFileIsSetAsideNotThrown()
    {
        var paths = new AppPaths(Path.Combine(Path.GetTempPath(), "arcx-tests-" + Guid.NewGuid()));
        File.WriteAllText(paths.SettingsFile, "{ not json");
        Assert.Null(JsonStore.Load<AppSettings>(paths.SettingsFile));
        Assert.True(File.Exists(paths.SettingsFile + ".corrupt"));
        Directory.Delete(paths.Root, recursive: true);
    }

    [Fact]
    public void EnumsAreStoredAsStrings()
    {
        var paths = new AppPaths(Path.Combine(Path.GetTempPath(), "arcx-tests-" + Guid.NewGuid()));
        JsonStore.Save(paths.SettingsFile, new AppSettings { SearchEngine = SearchEngineKind.Bing });
        Assert.Contains("\"Bing\"", File.ReadAllText(paths.SettingsFile));
        Directory.Delete(paths.Root, recursive: true);
    }
}
