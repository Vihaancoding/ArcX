using CommunityToolkit.Mvvm.ComponentModel;

namespace ArcX.ViewModels;

/// <summary>Find on page (Ctrl+F) using WebView2's native Find API, with all matches highlighted.</summary>
public sealed partial class FindViewModel : ObservableObject
{
    private readonly BrowserViewModel _browser;

    public FindViewModel(BrowserViewModel browser) => _browser = browser;

    [ObservableProperty] private bool _isOpen;
    [ObservableProperty] private string _text = "";
    [ObservableProperty] private string _status = "";
    [ObservableProperty] private bool _notFound;
    [ObservableProperty] private int _focusToken;

    partial void OnTextChanged(string value) => _ = _browser.SelectedTab?.Host?.FindAsync(value);

    public void Show()
    {
        if (_browser.SelectedTab?.Host is null) return;
        IsOpen = true;
        FocusToken++;
        if (Text.Length > 0) _ = _browser.SelectedTab.Host.FindAsync(Text);
    }

    public void Hide()
    {
        IsOpen = false;
        NotFound = false;
        Status = "";
        _browser.SelectedTab?.Host?.StopFind();
    }

    public void Next() => _browser.SelectedTab?.Host?.FindNext();
    public void Previous() => _browser.SelectedTab?.Host?.FindPrevious();

    public void Update(TabViewModel tab)
    {
        if (tab != _browser.SelectedTab || tab.Host is null) return;
        var count = tab.Host.FindMatchCount;
        var index = tab.Host.FindActiveIndex;
        NotFound = Text.Length > 0 && count == 0;
        Status = Text.Length == 0 ? "" : count == 0 ? "No results" : $"{Math.Max(index, 1)} of {count}";
    }
}
