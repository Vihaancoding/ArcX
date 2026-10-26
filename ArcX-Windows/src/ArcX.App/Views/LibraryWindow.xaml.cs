using ArcX.Core.Models;
using ArcX.ViewModels;
using Microsoft.UI.Composition.SystemBackdrops;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;

namespace ArcX.Views;

/// <summary>History, bookmarks, archived Today tabs and downloads in one window (Ctrl+H / Ctrl+J).</summary>
public sealed partial class LibraryWindow : Window
{
    private string _section = "history";

    public LibraryWindow(BrowserViewModel viewModel)
    {
        ViewModel = viewModel;
        InitializeComponent();
        if (MicaController.IsSupported()) SystemBackdrop = new MicaBackdrop();
        else Root.Background = Helpers.Ui.Resource<Brush>("ArcWindowFallbackBrush", new SolidColorBrush(Microsoft.UI.Colors.WhiteSmoke));
        ExtendsContentIntoTitleBar = true;
        SetTitleBar(TitleBar);
        AppWindow.Resize(new Windows.Graphics.SizeInt32(900, 680));
        AppWindow.SetIcon(Path.Combine(AppContext.BaseDirectory, "Assets", "ArcX.ico"));
        Root.RequestedTheme = viewModel.Settings.Theme switch
        {
            AppTheme.Light => ElementTheme.Light,
            AppTheme.Dark => ElementTheme.Dark,
            _ => ElementTheme.Default,
        };
    }

    public BrowserViewModel ViewModel { get; }

    public void Show(string section)
    {
        Sections.SelectedItem = section switch
        {
            "bookmarks" => BookmarksItem,
            "archive" => ArchiveItem,
            "downloads" => DownloadsItem,
            _ => HistoryItem,
        };
        Refresh();
        Activate();
    }

    private void OnSectionChanged(SelectorBar sender, SelectorBarSelectionChangedEventArgs args)
    {
        _section = sender.SelectedItem?.Tag as string ?? "history";
        Refresh();
    }

    private void OnFilterChanged(object sender, TextChangedEventArgs e) => Refresh();

    private void Refresh()
    {
        var downloads = _section == "downloads";
        DownloadsList.Visibility = downloads ? Visibility.Visible : Visibility.Collapsed;
        EntriesList.Visibility = downloads ? Visibility.Collapsed : Visibility.Visible;
        FilterBox.Visibility = downloads ? Visibility.Collapsed : Visibility.Visible;
        ClearButton.Content = downloads ? "Clear finished" : "Clear…";
        ClearButton.Visibility = _section == "bookmarks" ? Visibility.Collapsed : Visibility.Visible;

        if (downloads)
        {
            EmptyText.Text = "No downloads yet.";
            EmptyText.Visibility = ViewModel.Downloads.Items.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
            return;
        }

        var needle = FilterBox.Text.Trim();
        IEnumerable<LibraryEntry> entries = _section switch
        {
            "bookmarks" => ViewModel.Favorites.Select(f => f.Bookmark).Concat(ViewModel.Bookmarks).Select(LibraryEntry.From),
            "archive" => ViewModel.Archive.Reverse().Select(LibraryEntry.From),
            _ => Enumerable.Range(0, ViewModel.History.Count).Select(i => ViewModel.History[ViewModel.History.Count - 1 - i]).Select(LibraryEntry.From),
        };
        var list = entries.Where(e => e.Matches(needle)).Take(2000).ToList();
        EntriesList.ItemsSource = list;
        EmptyText.Text = needle.Length > 0 ? "No matches." : _section switch
        {
            "bookmarks" => "No bookmarks yet. Use \"Bookmark Tab\" in the command bar, or import from Arc.",
            "archive" => "Today tabs you haven't used for a while are archived here.",
            _ => "No history yet.",
        };
        EmptyText.Visibility = list.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
    }

    private void OnEntryClick(object sender, ItemClickEventArgs e)
    {
        if (e.ClickedItem is not LibraryEntry entry) return;
        if (entry.Source is ArchivedTab archived)
        {
            ViewModel.RestoreArchived(archived);
            Refresh();
        }
        else
        {
            ViewModel.Open(entry.Url, inNewTab: true);
        }
    }

    private async void OnClear(object sender, RoutedEventArgs e)
    {
        if (_section == "downloads")
        {
            ViewModel.Downloads.ClearFinishedCommand.Execute(null);
            Refresh();
            return;
        }
        var dialog = new ContentDialog
        {
            Title = _section == "archive" ? "Clear the archive?" : "Clear all history?",
            PrimaryButtonText = "Clear",
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Close,
            XamlRoot = Root.XamlRoot,
            RequestedTheme = Root.ActualTheme,
        };
        if (await dialog.ShowAsync() != ContentDialogResult.Primary) return;
        if (_section == "archive") ViewModel.ClearArchive();
        else ViewModel.ClearHistory();
        Refresh();
    }
}
