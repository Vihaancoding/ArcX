using System.Collections.ObjectModel;
using ArcX.Core.Services;
using CommunityToolkit.Mvvm.ComponentModel;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;

namespace ArcX.ViewModels;

/// <summary>A row in the command bar list: either a section header or a result.</summary>
public sealed partial class CommandRowViewModel : ObservableObject
{
    public CommandRowViewModel(string header)
    {
        Header = header.ToUpperInvariant();
    }

    public CommandRowViewModel(CommandResult result)
    {
        Result = result;
        Header = "";
    }

    public CommandResult? Result { get; }
    public string Header { get; }
    public bool IsHeader => Result is null;
    public string Title => Result?.Title ?? "";
    public string Subtitle => Result?.Subtitle ?? "";
    public string Shortcut => Result?.Shortcut ?? "";
    public string Glyph => Result?.Glyph ?? Helpers.Glyphs.Globe;
    public bool IsSpace => Result?.SpaceColorHex is not null;
    public string SpaceColorHex => Result?.SpaceColorHex ?? "#8E8E93";
    public string SpaceIcon => Result?.SpaceIcon ?? "";

    public ImageSource? Favicon =>
        Result?.FaviconUrl is { } url && Uri.TryCreate(url, UriKind.Absolute, out var uri)
            ? new BitmapImage(uri) { DecodePixelWidth = 32, DecodePixelHeight = 32 }
            : null;

    public bool HasFavicon => Result?.FaviconUrl is not null;

    [ObservableProperty] private bool _isHighlighted;
}

/// <summary>Spotlight-style command bar (Ctrl+T, Ctrl+L, Ctrl+K). One field for URLs, search, open
/// tabs, spaces, bookmarks, history and commands. Results come only from in-memory data.</summary>
public sealed partial class CommandBarViewModel : ObservableObject
{
    private readonly BrowserViewModel _browser;
    private int _highlighted = -1;

    public CommandBarViewModel(BrowserViewModel browser) => _browser = browser;

    public ObservableCollection<CommandRowViewModel> Rows { get; } = new();

    [ObservableProperty] private bool _isOpen;
    [ObservableProperty] private string _query = "";
    [ObservableProperty] private bool _opensNewTab = true;
    [ObservableProperty] private CommandScope _scope = CommandScope.All;
    /// <summary>Changes every time the bar opens so the view can refocus and select the text.</summary>
    [ObservableProperty] private int _openToken;

    public string Placeholder => Scope == CommandScope.Spaces
        ? "Switch to space…"
        : OpensNewTab
            ? $"Search {Core.Models.SearchEngines.Name(_browser.Settings.SearchEngine)} or enter website"
            : "Go to website, search or run a command";

    public string SearchGlyph => Scope == CommandScope.Spaces ? Helpers.Glyphs.Stack : Helpers.Glyphs.Search;

    public int HighlightedIndex => _highlighted;
    public bool HasRows => Rows.Count > 0;

    partial void OnQueryChanged(string value) => Rebuild();

    public void Open(bool newTab, CommandScope scope = CommandScope.All)
    {
        Scope = scope;
        OpensNewTab = newTab || _browser.SelectedTab is null;
        var initial = OpensNewTab || scope == CommandScope.Spaces ? "" : _browser.SelectedTab?.Url ?? "";
        if (Query == initial) Rebuild();
        else Query = initial;
        OnPropertyChanged(nameof(Placeholder));
        OnPropertyChanged(nameof(SearchGlyph));
        IsOpen = true;
        OpenToken++;
    }

    public void Close() => IsOpen = false;

    public void Rebuild()
    {
        var groups = CommandSearch.Build(_browser.BuildSearchInput(Query, Scope));
        Rows.Clear();
        foreach (var group in groups)
        {
            Rows.Add(new CommandRowViewModel(group.Header));
            foreach (var item in group.Items) Rows.Add(new CommandRowViewModel(item));
        }
        _highlighted = -1;
        OnPropertyChanged(nameof(HasRows));
        Highlight(NextResult(-1, 1));
    }

    public void Move(int delta)
    {
        if (Rows.Count == 0) return;
        Highlight(NextResult(_highlighted, delta));
    }

    public void Highlight(int index)
    {
        if (_highlighted >= 0 && _highlighted < Rows.Count) Rows[_highlighted].IsHighlighted = false;
        _highlighted = index;
        if (index >= 0 && index < Rows.Count) Rows[index].IsHighlighted = true;
        OnPropertyChanged(nameof(HighlightedIndex));
    }

    private int NextResult(int from, int delta)
    {
        if (Rows.Count == 0) return -1;
        var count = Rows.Count;
        var index = from;
        for (var step = 0; step < count; step++)
        {
            index = ((index + delta) % count + count) % count;
            if (!Rows[index].IsHeader) return index;
        }
        return -1;
    }

    public void ActivateHighlighted()
    {
        if (_highlighted >= 0 && _highlighted < Rows.Count) Activate(Rows[_highlighted]);
        else Close();
    }

    public void Activate(CommandRowViewModel row)
    {
        if (row.Result is not { } result) return;
        var newTab = OpensNewTab;
        Close();
        _browser.ActivateCommandResult(result, newTab);
    }
}
