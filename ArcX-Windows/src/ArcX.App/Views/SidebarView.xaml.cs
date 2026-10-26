using System.Numerics;
using ArcX.Core.Services;
using ArcX.Services;
using ArcX.Themes;
using ArcX.ViewModels;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Windows.ApplicationModel.DataTransfer;
using Windows.Foundation;

namespace ArcX.Views;

public sealed class PinnedTemplateSelector : DataTemplateSelector
{
    public DataTemplate? FolderTemplate { get; set; }
    public DataTemplate? TabTemplate { get; set; }

    protected override DataTemplate? SelectTemplateCore(object item) =>
        item is PinnedEntry { IsFolder: true } ? FolderTemplate : TabTemplate;

    protected override DataTemplate? SelectTemplateCore(object item, DependencyObject container) => SelectTemplateCore(item);
}

/// <summary>Arc's vertical sidebar: address pill, favorites grid, Pinned (with folders) and Today
/// sections, and the space bar with a sliding active indicator. Handles drag and drop and the
/// two-finger touchpad swipe that switches spaces.</summary>
public sealed partial class SidebarView : UserControl
{
    private const double SwipeCommitDistance = 120;
    private IBrowserShell? _shell;
    private TabViewModel? _dragTab;
    private double _swipeAccumulated;
    private bool _swipeCommitted;
    private DateTime _swallowSwipeUntil;
    private DispatcherQueueTimerHolder? _swipeEnd;

    public SidebarView()
    {
        InitializeComponent();
        // Two-finger horizontal touchpad pans arrive as horizontal wheel events. Listen even when an
        // inner list has handled the event, so the gesture works anywhere over the sidebar.
        Root.AddHandler(PointerWheelChangedEvent, new PointerEventHandler(OnPointerWheelChanged), handledEventsToo: true);
        SpaceRepeater.ElementPrepared += (_, _) => QueueIndicatorUpdate(animate: false);
        SpaceRepeater.SizeChanged += (_, _) => QueueIndicatorUpdate(animate: false);
    }

    public BrowserViewModel ViewModel { get; private set; } = null!;

    public bool HasOpenFlyout => XamlRoot is not null && VisualTreeHelper.GetOpenPopupsForXamlRoot(XamlRoot).Count > 0;

    public void Initialize(BrowserViewModel viewModel, IBrowserShell shell)
    {
        ViewModel = viewModel;
        _shell = shell;
        _swipeEnd = new DispatcherQueueTimerHolder(DispatcherQueue, TimeSpan.FromMilliseconds(160), EndSwipe);
        Bindings.Update();
        viewModel.PropertyChanged += (_, e) =>
        {
            if (e.PropertyName == nameof(BrowserViewModel.CurrentSpace))
            {
                Bindings.Update();
                QueueIndicatorUpdate(animate: true);
            }
        };
        viewModel.Spaces.CollectionChanged += (_, _) => QueueIndicatorUpdate(animate: false);
    }

    public string AddressText(string? url) => url is null ? "Search or enter website" : UrlParser.DisplayHost(url);

    public Visibility ZoomVisibility(double zoom) => Math.Abs(zoom - 1) > 0.001 ? Visibility.Visible : Visibility.Collapsed;

    // MARK: Space changes

    public void AnimateSpaceChange(int direction)
    {
        Motion.SlideIn(Page, (float)(direction * 36));
        QueueIndicatorUpdate(animate: true);
    }

    private void QueueIndicatorUpdate(bool animate) =>
        DispatcherQueue.TryEnqueue(Microsoft.UI.Dispatching.DispatcherQueuePriority.Low, () => UpdateIndicator(animate));

    private void UpdateIndicator(bool animate)
    {
        if (ViewModel?.CurrentSpace is not { } space) return;
        var index = ViewModel.Spaces.IndexOf(space);
        if (index < 0 || SpaceRepeater.TryGetElement(index) is not UIElement element) return;
        var x = (float)element.TransformToVisual(SpaceStrip).TransformPoint(new Point(0, 0)).X;
        if (animate) Motion.SpringTranslation(SpaceIndicator, new Vector3(x, 0, 0), Motion.Space);
        else Motion.SetTranslation(SpaceIndicator, new Vector3(x, 0, 0));
    }

    // MARK: Two-finger swipe between spaces
    // Fingers moving left reveal the space to the right, like pages. The page follows the fingers
    // with a rubber band at either end, then settles on the next space or springs back.

    private void OnPointerWheelChanged(object sender, PointerRoutedEventArgs e)
    {
        var point = e.GetCurrentPoint(Root);
        if (!point.Properties.IsHorizontalMouseWheel || ViewModel is null) return;
        e.Handled = true;

        var now = DateTime.UtcNow;
        if (now < _swallowSwipeUntil)
        {
            // Inertia after a committed swipe must not start another one.
            _swallowSwipeUntil = now.AddMilliseconds(220);
            return;
        }

        _swipeAccumulated += point.Properties.MouseWheelDelta;
        _swipeEnd?.Restart();

        if (!_swipeCommitted && Math.Abs(_swipeAccumulated) >= SwipeCommitDistance)
        {
            _swipeCommitted = true;
            var switched = ViewModel.SelectAdjacentSpace(_swipeAccumulated > 0 ? 1 : -1);
            _swallowSwipeUntil = now.AddMilliseconds(260);
            _swipeAccumulated = 0;
            if (!switched) Motion.SpringTranslation(Page, Vector3.Zero, Motion.Standard);
            return;
        }
        Motion.SetTranslation(Page, new Vector3((float)RubberBand(-_swipeAccumulated), 0, 0));
    }

    private void EndSwipe()
    {
        if (!_swipeCommitted) Motion.SpringTranslation(Page, Vector3.Zero, Motion.Standard);
        _swipeCommitted = false;
        _swipeAccumulated = 0;
    }

    private double RubberBand(double x)
    {
        var index = ViewModel.CurrentSpace is { } s ? ViewModel.Spaces.IndexOf(s) : 0;
        var canMove = x < 0 ? index < ViewModel.Spaces.Count - 1 : index > 0;
        var limited = canMove ? x : x * 0.25;
        return Math.Clamp(limited * 0.5, -110, 110);
    }

    // MARK: Clicks

    private void OnAddressClick(object sender, RoutedEventArgs e) => ViewModel.CommandBar.Open(newTab: false);
    private void OnNewTabClick(object sender, RoutedEventArgs e) => ViewModel.CommandBar.Open(newTab: true);
    private void OnNewSpaceClick(object sender, RoutedEventArgs e) => _shell?.EditSpace(null);
    private void OnHistoryClick(object sender, RoutedEventArgs e) => _shell?.ShowLibrary("history");
    private void OnDownloadsClick(object sender, RoutedEventArgs e) => _shell?.ShowLibrary("downloads");
    private void OnMemoryClick(object sender, RoutedEventArgs e) => _shell?.ShowMemory();
    private void OnImportClick(object sender, RoutedEventArgs e) => _shell?.ShowArcImport();
    private void OnSettingsClick(object sender, RoutedEventArgs e) => _shell?.ShowSettings();

    private void OnClearTodayClick(object sender, RoutedEventArgs e)
    {
        if (ViewModel.CurrentSpace is { } space) ViewModel.ClearTodayTabs(space);
    }

    private void OnTodayItemClick(object sender, ItemClickEventArgs e)
    {
        if (e.ClickedItem is TabViewModel tab) ViewModel.Select(tab);
    }

    private void OnPinnedItemClick(object sender, ItemClickEventArgs e)
    {
        if (e.ClickedItem is not PinnedEntry entry) return;
        if (entry.Tab is { } tab) ViewModel.Select(tab);
        else if (entry.FolderName is { } folder) ViewModel.CurrentSpace?.ToggleFolder(folder);
    }

    private void OnFavoriteClick(object sender, ItemClickEventArgs e)
    {
        if (e.ClickedItem is FavoriteViewModel favorite) ViewModel.OpenFavorite(favorite);
    }

    private void OnSpaceClick(object sender, RoutedEventArgs e)
    {
        if ((sender as FrameworkElement)?.Tag is SpaceViewModel space) ViewModel.SelectSpace(space);
    }

    private static TabViewModel? TabFrom(object? context) => context switch
    {
        TabViewModel tab => tab,
        PinnedEntry { Tab: { } tab } => tab,
        _ => null,
    };

    private void OnCloseTabClick(object sender, RoutedEventArgs e)
    {
        if (TabFrom((sender as FrameworkElement)?.DataContext) is { } tab) ViewModel.CloseTab(tab);
    }

    private void OnAudioClick(object sender, RoutedEventArgs e)
    {
        if (TabFrom((sender as FrameworkElement)?.DataContext) is { } tab) ViewModel.ToggleMute(tab);
    }

    private void OnRowPointerEntered(object sender, PointerRoutedEventArgs e) => SetCloseButtonOpacity(sender, 1);
    private void OnRowPointerExited(object sender, PointerRoutedEventArgs e) => SetCloseButtonOpacity(sender, 0);

    private static void SetCloseButtonOpacity(object sender, double opacity)
    {
        if (sender is Grid { Children.Count: > 1 } row && row.Children[1] is Grid content &&
            content.Children.OfType<Button>().LastOrDefault() is { } close)
            close.Opacity = opacity;
    }

    private async void OnNewFolderClick(object sender, RoutedEventArgs e)
    {
        var tab = ViewModel.SelectedTab;
        if (tab is null) return;
        if (await PromptAsync("New folder", "Folder name", "") is { Length: > 0 } name) ViewModel.MoveToFolder(tab, name);
    }

    // MARK: Context menus

    private void OnTabMenuOpening(object sender, object e)
    {
        if (sender is not MenuFlyout menu || TabFrom(menu.Target?.DataContext) is not { } tab) return;
        menu.Items.Clear();
        var space = ViewModel.SpaceOf(tab);

        menu.Items.Add(Item(tab.IsPinned ? "Unpin" : "Pin", tab.IsPinned ? Helpers.Glyphs.Unpin : Helpers.Glyphs.Pin, () => ViewModel.TogglePin(tab)));
        menu.Items.Add(Item("Add to Favorites", Helpers.Glyphs.Star, () => ViewModel.AddToFavorites(tab)));
        if (space == ViewModel.CurrentSpace && tab != ViewModel.SelectedTab)
            menu.Items.Add(Item("Open in Split View", Helpers.Glyphs.Split, () => ViewModel.OpenSplit(tab)));
        menu.Items.Add(Item("Duplicate", Helpers.Glyphs.Duplicate, () => ViewModel.Duplicate(tab)));
        menu.Items.Add(Item("Copy Link", Helpers.Glyphs.Link, () => { if (tab.Url is { } url) _shell?.CopyText(url); }));

        if (tab.IsPinned && space is not null)
        {
            var folders = new MenuFlyoutSubItem { Text = "Move to Folder", Icon = new FontIcon { Glyph = Helpers.Glyphs.Folder } };
            if (tab.Folder is not null) folders.Items.Add(Item("No Folder", null, () => ViewModel.MoveToFolder(tab, null)));
            foreach (var folder in space.Folders.Where(f => f != tab.Folder))
                folders.Items.Add(Item(folder, null, () => ViewModel.MoveToFolder(tab, folder)));
            folders.Items.Add(Item("New Folder…", Helpers.Glyphs.Add, async () =>
            {
                if (await PromptAsync("New folder", "Folder name", "") is { Length: > 0 } name) ViewModel.MoveToFolder(tab, name);
            }));
            menu.Items.Add(folders);
        }

        var others = ViewModel.Spaces.Where(s => s != space).ToList();
        if (others.Count > 0)
        {
            var move = new MenuFlyoutSubItem { Text = "Move to Space", Icon = new FontIcon { Glyph = Helpers.Glyphs.Stack } };
            foreach (var target in others)
                move.Items.Add(Item(target.Name, null, () => ViewModel.MoveTab(tab, target, tab.IsPinned, null, null, appendToTop: !tab.IsPinned)));
            menu.Items.Add(move);
        }

        if (tab.ShowAudioButton)
            menu.Items.Add(Item(tab.IsMuted ? "Unmute Tab" : "Mute Tab", tab.AudioGlyph, () => ViewModel.ToggleMute(tab)));
        if (tab.Host is not null && !ViewModel.IsVisible(tab))
            menu.Items.Add(Item("Sleep Tab Now", Helpers.Glyphs.Sleep, () => ViewModel.Discard(tab)));

        menu.Items.Add(new MenuFlyoutSeparator());
        menu.Items.Add(Item(tab.IsPinned ? "Unload Tab" : "Close Tab", Helpers.Glyphs.Close, () => ViewModel.CloseTab(tab)));
    }

    private void OnFolderMenuOpening(object sender, object e)
    {
        if (sender is not MenuFlyout menu || menu.Target?.DataContext is not PinnedEntry { FolderName: { } folder } ||
            ViewModel.CurrentSpace is not { } space) return;
        menu.Items.Clear();
        menu.Items.Add(Item("Rename Folder…", Helpers.Glyphs.Edit, async () =>
        {
            if (await PromptAsync("Rename folder", "Folder name", folder) is { Length: > 0 } name && name != folder)
            {
                foreach (var tab in space.PinnedTabs.Where(t => t.Folder == folder).ToList()) tab.Folder = name;
                space.RebuildPinnedEntries();
                ViewModel.ScheduleSave();
            }
        }));
        menu.Items.Add(Item("Remove Folder (keep tabs)", Helpers.Glyphs.Delete, () =>
        {
            foreach (var tab in space.PinnedTabs.Where(t => t.Folder == folder).ToList()) tab.Folder = null;
            space.RebuildPinnedEntries();
            ViewModel.ScheduleSave();
        }));
    }

    private void OnFavoriteMenuOpening(object sender, object e)
    {
        if (sender is not MenuFlyout menu || menu.Target?.DataContext is not FavoriteViewModel favorite) return;
        menu.Items.Clear();
        menu.Items.Add(Item("Open", Helpers.Glyphs.Globe, () => ViewModel.OpenFavorite(favorite)));
        menu.Items.Add(Item("Open in New Tab", Helpers.Glyphs.Add, () => ViewModel.NewTab(favorite.Bookmark.Url)));
        menu.Items.Add(Item("Copy Link", Helpers.Glyphs.Link, () => _shell?.CopyText(favorite.Bookmark.Url)));
        menu.Items.Add(new MenuFlyoutSeparator());
        menu.Items.Add(Item("Remove from Favorites", Helpers.Glyphs.Delete, () => ViewModel.RemoveFavorite(favorite)));
    }

    private void OnSpaceMenuOpening(object sender, object e)
    {
        if (sender is not MenuFlyout menu || menu.Target?.DataContext is not SpaceViewModel space) return;
        menu.Items.Clear();
        menu.Items.Add(Item("Edit Space…", Helpers.Glyphs.Edit, () => _shell?.EditSpace(space)));
        menu.Items.Add(Item("Clear Website Data", Helpers.Glyphs.Shield, async () => await ViewModel.ClearWebsiteDataAsync(space)));
        if (ViewModel.Spaces.Count > 1)
        {
            menu.Items.Add(new MenuFlyoutSeparator());
            menu.Items.Add(Item("Delete Space…", Helpers.Glyphs.Delete, async () =>
            {
                var dialog = new ContentDialog
                {
                    Title = $"Delete \"{space.Name}\"?",
                    Content = "Its tabs, cookies and site data are deleted. This can't be undone.",
                    PrimaryButtonText = "Delete",
                    CloseButtonText = "Cancel",
                    DefaultButton = ContentDialogButton.Close,
                    XamlRoot = XamlRoot,
                    RequestedTheme = ActualTheme,
                };
                if (await dialog.ShowAsync() == ContentDialogResult.Primary) ViewModel.DeleteSpace(space);
            }));
        }
    }

    private static MenuFlyoutItem Item(string text, string? glyph, Action action)
    {
        var item = new MenuFlyoutItem { Text = text };
        if (glyph is not null) item.Icon = new FontIcon { Glyph = glyph };
        item.Click += (_, _) => action();
        return item;
    }

    private async Task<string?> PromptAsync(string title, string placeholder, string initial)
    {
        var box = new TextBox { PlaceholderText = placeholder, Text = initial, MinWidth = 280 };
        var dialog = new ContentDialog
        {
            Title = title,
            Content = box,
            PrimaryButtonText = "OK",
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Primary,
            XamlRoot = XamlRoot,
            RequestedTheme = ActualTheme,
        };
        return await dialog.ShowAsync() == ContentDialogResult.Primary ? box.Text.Trim() : null;
    }

    // MARK: Drag and drop
    // Reorder within a section, drop into Pinned to pin (or onto a folder to file it), into Today to
    // unpin, onto Favorites to add a favorite, or onto a space icon to move the tab to that space.
    // Links dragged in from other apps open as new Today tabs.

    private void OnDragItemsStarting(object sender, DragItemsStartingEventArgs e)
    {
        var tab = TabFrom(e.Items.FirstOrDefault());
        if (tab is null)
        {
            e.Cancel = true;
            return;
        }
        _dragTab = tab;
        e.Data.RequestedOperation = DataPackageOperation.Move;
        e.Data.Properties.Title = tab.DisplayTitle;
        if (tab.Url is { } url)
        {
            e.Data.SetText(url);
            if (Uri.TryCreate(url, UriKind.Absolute, out var uri)) e.Data.SetWebLink(uri);
        }
    }

    private void OnDragItemsCompleted(ListViewBase sender, DragItemsCompletedEventArgs args)
    {
        _dragTab = null;
        HideIndicator();
    }

    private void OnDragLeave(object sender, DragEventArgs e) => HideIndicator();

    private bool AcceptDrag(DragEventArgs e, string caption)
    {
        if (_dragTab is not null)
        {
            e.AcceptedOperation = DataPackageOperation.Move;
            e.DragUIOverride.Caption = caption;
            e.DragUIOverride.IsCaptionVisible = true;
            return true;
        }
        if (e.DataView.Contains(StandardDataFormats.WebLink) || e.DataView.Contains(StandardDataFormats.Text))
        {
            e.AcceptedOperation = DataPackageOperation.Copy;
            e.DragUIOverride.Caption = "Open in new tab";
            e.DragUIOverride.IsCaptionVisible = true;
            return true;
        }
        e.AcceptedOperation = DataPackageOperation.None;
        return false;
    }

    private async Task<bool> OpenExternalDropAsync(DragEventArgs e)
    {
        if (_dragTab is not null) return false;
        string? text = null;
        if (e.DataView.Contains(StandardDataFormats.WebLink)) text = (await e.DataView.GetWebLinkAsync()).AbsoluteUri;
        else if (e.DataView.Contains(StandardDataFormats.Text)) text = await e.DataView.GetTextAsync();
        if (string.IsNullOrWhiteSpace(text)) return false;
        ViewModel.OpenInput(text, inNewTab: true);
        return true;
    }

    private void OnTodayListDragOver(object sender, DragEventArgs e)
    {
        if (!AcceptDrag(e, _dragTab?.IsPinned == true ? "Unpin" : "Move")) return;
        var (_, y) = InsertionPoint(TodayList, e);
        ShowIndicator(TodayList, y);
    }

    private async void OnTodayListDrop(object sender, DragEventArgs e)
    {
        HideIndicator();
        if (await OpenExternalDropAsync(e) || _dragTab is not { } tab || ViewModel.CurrentSpace is not { } space) return;
        var (index, _) = InsertionPoint(TodayList, e);
        var before = index < space.TodayTabs.Count ? space.TodayTabs[index] : null;
        if (before == tab) return;
        ViewModel.MoveTab(tab, space, pinned: false, before: before, folder: null);
        _dragTab = null;
    }

    private void OnTodayHeaderDragOver(object sender, DragEventArgs e)
    {
        if (!AcceptDrag(e, _dragTab?.IsPinned == true ? "Unpin" : "Move to top")) return;
        ShowIndicator(TodayList, 0);
    }

    private async void OnTodayHeaderDrop(object sender, DragEventArgs e)
    {
        HideIndicator();
        if (await OpenExternalDropAsync(e) || _dragTab is not { } tab || ViewModel.CurrentSpace is not { } space) return;
        ViewModel.MoveTab(tab, space, pinned: false, before: space.TodayTabs.FirstOrDefault(), folder: null, appendToTop: true);
        _dragTab = null;
    }

    private void OnPinnedListDragOver(object sender, DragEventArgs e)
    {
        if (_dragTab is null) { e.AcceptedOperation = DataPackageOperation.None; return; }
        var (_, y) = InsertionPoint(PinnedList, e);
        var folder = FolderUnderPointer(e);
        AcceptDrag(e, folder is not null ? $"Add to {folder}" : _dragTab.IsPinned ? "Move" : "Pin");
        if (folder is null) ShowIndicator(PinnedList, y);
        else HideIndicator();
    }

    private void OnPinnedListDrop(object sender, DragEventArgs e)
    {
        HideIndicator();
        if (_dragTab is not { } tab || ViewModel.CurrentSpace is not { } space) return;
        if (FolderUnderPointer(e) is { } folder)
        {
            ViewModel.MoveTab(tab, space, pinned: true, before: null, folder: folder);
        }
        else
        {
            var (index, _) = InsertionPoint(PinnedList, e);
            var entries = space.PinnedEntries;
            if (index < entries.Count)
            {
                var entry = entries[index];
                if (entry.Tab is { } before)
                {
                    if (before != tab) ViewModel.MoveTab(tab, space, pinned: true, before: before, folder: before.Folder);
                }
                else
                {
                    // Before a folder header: last loose pinned tab.
                    ViewModel.MoveTab(tab, space, pinned: true, before: FirstFolderTab(space), folder: null);
                }
            }
            else
            {
                // At the very end: join the last folder if the list ends inside one.
                var lastFolder = entries.LastOrDefault()?.FolderName;
                ViewModel.MoveTab(tab, space, pinned: true, before: null, folder: lastFolder);
            }
        }
        _dragTab = null;
    }

    private static TabViewModel? FirstFolderTab(SpaceViewModel space) => space.PinnedTabs.FirstOrDefault(t => t.Folder is not null);

    private void OnPinnedHeaderDragOver(object sender, DragEventArgs e)
    {
        if (_dragTab is null) { e.AcceptedOperation = DataPackageOperation.None; return; }
        AcceptDrag(e, _dragTab.IsPinned ? "Move to top" : "Pin");
        ShowIndicator(PinnedList, 0);
    }

    private void OnPinnedHeaderDrop(object sender, DragEventArgs e)
    {
        HideIndicator();
        if (_dragTab is not { } tab || ViewModel.CurrentSpace is not { } space) return;
        var first = space.PinnedTabs.FirstOrDefault(t => t.Folder is null && t != tab);
        ViewModel.MoveTab(tab, space, pinned: true, before: first, folder: null);
        _dragTab = null;
    }

    private void OnFavoritesDragOver(object sender, DragEventArgs e)
    {
        if (_dragTab is null) { e.AcceptedOperation = DataPackageOperation.None; return; }
        AcceptDrag(e, "Add to Favorites");
    }

    private void OnFavoritesDrop(object sender, DragEventArgs e)
    {
        if (_dragTab is { } tab) ViewModel.AddToFavorites(tab);
        _dragTab = null;
    }

    private void OnSpaceDragOver(object sender, DragEventArgs e)
    {
        if (_dragTab is null || (sender as FrameworkElement)?.Tag is not SpaceViewModel space || ViewModel.SpaceOf(_dragTab) == space)
        {
            e.AcceptedOperation = DataPackageOperation.None;
            return;
        }
        AcceptDrag(e, $"Move to {space.Name}");
    }

    private void OnSpaceDrop(object sender, DragEventArgs e)
    {
        if (_dragTab is { } tab && (sender as FrameworkElement)?.Tag is SpaceViewModel space)
            ViewModel.MoveTab(tab, space, pinned: tab.IsPinned, before: null, folder: null, appendToTop: !tab.IsPinned);
        _dragTab = null;
    }

    private static (int Index, double Y) InsertionPoint(ListViewBase list, DragEventArgs e)
    {
        var position = e.GetPosition(list);
        var count = list.Items.Count;
        double bottom = 0;
        for (var i = 0; i < count; i++)
        {
            if (list.ContainerFromIndex(i) is not FrameworkElement container) continue;
            var top = container.TransformToVisual(list).TransformPoint(new Point(0, 0)).Y;
            if (position.Y < top + container.ActualHeight / 2) return (i, top);
            bottom = top + container.ActualHeight;
        }
        return (count, bottom);
    }

    private string? FolderUnderPointer(DragEventArgs e)
    {
        var position = e.GetPosition(PinnedList);
        for (var i = 0; i < PinnedList.Items.Count; i++)
        {
            if (PinnedList.Items[i] is not PinnedEntry { IsFolder: true } entry) continue;
            if (PinnedList.ContainerFromIndex(i) is not FrameworkElement container) continue;
            var top = container.TransformToVisual(PinnedList).TransformPoint(new Point(0, 0)).Y;
            // The middle of a folder row means "into the folder"; its edges mean "before/after".
            if (position.Y >= top + container.ActualHeight * 0.2 && position.Y <= top + container.ActualHeight * 0.8)
                return entry.FolderName;
        }
        return null;
    }

    private void ShowIndicator(UIElement relativeTo, double y)
    {
        var point = relativeTo.TransformToVisual(DropLayer).TransformPoint(new Point(0, y));
        Canvas.SetLeft(DropIndicator, 6);
        Canvas.SetTop(DropIndicator, point.Y - 1);
        DropIndicator.Width = Math.Max(0, DropLayer.ActualWidth - 12);
        DropIndicator.Visibility = Visibility.Visible;
    }

    private void HideIndicator() => DropIndicator.Visibility = Visibility.Collapsed;
}
