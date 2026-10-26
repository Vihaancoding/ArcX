using ArcX.Core.Services;
using ArcX.ViewModels;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Windows.System;

namespace ArcX.Views;

/// <summary>Shown when the current space has no selected tab.</summary>
public sealed partial class StartPageView : UserControl
{
    public StartPageView()
    {
        InitializeComponent();
        Loaded += (_, _) => FocusSearch();
    }

    public BrowserViewModel ViewModel { get; private set; } = null!;

    public void Initialize(BrowserViewModel viewModel)
    {
        ViewModel = viewModel;
        Bindings.Update();
        Refresh();
        RegisterPropertyChangedCallback(VisibilityProperty, (_, _) => Refresh());
        viewModel.SettingsChanged += (_, _) => Refresh();
    }

    public void FocusSearch() => SearchBox.Focus(FocusState.Programmatic);

    private void Refresh()
    {
        if (ViewModel is null || Visibility != Visibility.Visible) return;
        GreetingText.Text = Formatting.Greeting(DateTime.Now.Hour);
        SearchBox.PlaceholderText = $"Search {Core.Models.SearchEngines.Name(ViewModel.Settings.SearchEngine)} or enter website";
        var seen = new HashSet<string>();
        var recent = new List<Core.Models.HistoryEntry>();
        for (var i = ViewModel.History.Count - 1; i >= 0 && recent.Count < 8; i--)
        {
            var entry = ViewModel.History[i];
            if (seen.Add(UrlParser.DisplayHost(entry.Url))) recent.Add(entry);
        }
        RecentRepeater.ItemsSource = recent;
        RecentHeader.Visibility = recent.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
        SpaceChips.Visibility = ViewModel.Spaces.Count > 1 ? Visibility.Visible : Visibility.Collapsed;
        DispatcherQueue.TryEnqueue(FocusSearch);
    }

    private void OnSearchKeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (e.Key != VirtualKey.Enter) return;
        var text = SearchBox.Text.Trim();
        if (text.Length == 0) return;
        ViewModel.OpenInput(text, inNewTab: true);
        SearchBox.Text = "";
        e.Handled = true;
    }

    private void OnSpaceChipClick(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.Tag is SpaceViewModel space) ViewModel.SelectSpace(space);
    }

    private void OnRecentClick(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.Tag is string url) ViewModel.Open(url, inNewTab: true);
    }
}
