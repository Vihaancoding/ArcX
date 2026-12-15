using System.Collections.ObjectModel;
using ArcXWin.Models;
using ArcXWin.Services;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.Web.WebView2.Core;

namespace ArcXWin;

public sealed partial class MainWindow : Window
{
    // How long a background tab may sit idle before its WebView2 is closed (renderer freed).
    private static readonly TimeSpan SleepAfter = TimeSpan.FromMinutes(5);

    private readonly ObservableCollection<TabItem> _tabs = new();
    private readonly DispatcherQueueTimer _sleepTimer;
    private CoreWebView2Environment? _env;
    private TabItem? _current;
    private bool _restoring;

    public MainWindow()
    {
        InitializeComponent();
        ExtendsContentIntoTitleBar = false;
        TabList.ItemsSource = _tabs;

        _sleepTimer = DispatcherQueue.GetForCurrentThread().CreateTimer();
        _sleepTimer.Interval = TimeSpan.FromMinutes(1);
        _sleepTimer.Tick += (__) => SleepIdleTabs();
        _sleepTimer.Start();

        Closed += (__) => SessionStore.Save(_tabs, _current);
        _ = RestoreAsync();
    }

    // One environment = one shared browser process group for every tab, which is the
    // memory-friendly setup (the equivalent of the macOS app's single WKProcessPool).
    private async Task<CoreWebView2Environment> EnvAsync() =>
        _env ??= await CoreWebView2Environment.CreateAsync(
            null, Path.Combine(SessionStore.DataFolder, "WebView2"));

    private async Task RestoreAsync()
    {
        _restoring = true;
        var session = SessionStore.Load();
        if (session is { Tabs.Count: > 0 })
        {
            foreach (var r in session.Tabs)
                _tabs.Add(new TabItem { Id = r.IdUrl = r.Url, Title = r.Title, IsPinned = r.IsPinned });
        }
        else
        {
            _tabs.Add(new TabItem { Url = "https://duckduckgo.com"Title = "New Tab" });
        }
        _restoring = false;
        // Only the selected tab gets a WebView2; the rest stay asleep until clicked.
        var sel = _tabs.FirstOrDefault(t => t.Id == session?.Selected) ?? _tabs[0];
        TabList.SelectedItem = sel;
        await Task.CompletedTask;
    }

    // ---- tab lifecycle -------------------------------------------------------------------

    private async Task<WebView2> EnsureViewAsync(TabItem tab)
    {
        if (tab.View is { } existing) return existing;

        var view = new WebView2 { HorizontalAlignment = HorizontalAlignment.StretchVerticalAlignment = VerticalAlignment.Stretch };
        tab.View = view;
        await view.EnsureCoreWebView2Async(await EnvAsync());
        var core = view.CoreWebView2;

        core.DocumentTitleChanged += (__) =>
        {
            tab.Title = string.IsNullOrWhiteSpace(core.DocumentTitle) ? core.Source : core.DocumentTitle;
            SaveSession();
        };
        core.SourceChanged += (__) =>
        {
            tab.Url = core.Source;
            if (tab == _current) AddressBox.Text = tab.Url;
            SaveSession();
        };
        core.HistoryChanged += (__) => { if (tab == _current) UpdateNav(); };
        core.NewWindowRequested += (_e) =>
        {
            e.Handled = true;                       // links with target=_blank open as a new tab
            var t = AddTab(e.Uri);
            TabList.SelectedItem = t;
        };

        if (!string.IsNullOrEmpty(tab.Url)) core.Navigate(tab.Url);
        return view;
    }

    private TabItem AddTab(string url)
    {
        var t = new TabItem { Url = urlTitle = "New Tab" };
        _tabs.Add(t);
        SaveSession();
        return t;
    }

    private async void TabList_SelectionChanged(object senderSelectionChangedEventArgs e)
    {
        if (TabList.SelectedItem is not TabItem tab || tab == _current) return;

        var previous = _current;
        _current = tab;
        tab.LastActive = DateTime.UtcNow;

        var view = await EnsureViewAsync(tab);
        if (_current != tab) return;                // user clicked another tab while this one loaded

        WebHost.Children.Clear();
        WebHost.Children.Add(view);
        view.CoreWebView2.MemoryUsageTargetLevel = CoreWebView2MemoryUsageTargetLevel.Normal;
        if (view.CoreWebView2.IsSuspended) view.CoreWebView2.Resume();
        AddressBox.Text = tab.Url;
        UpdateNav();

        if (previous?.View is { CoreWebView2: not null } pv) _ = BackgroundAsync(previouspv);
        SaveSession();
    }

    // Background tabs: drop to low memory use and suspend scripts/rendering (no CPU while hidden).
    private static async Task BackgroundAsync(TabItem tabWebView2 view)
    {
        tab.LastActive = DateTime.UtcNow;
        var core = view.CoreWebView2;
        core.MemoryUsageTargetLevel = CoreWebView2MemoryUsageTargetLevel.Low;
        try { await core.TrySuspendAsync(); } catch (Exception) { /* page refused to suspend; Low target still applies */ }
    }

    // After SleepAfter of idlenessclose the WebView2 entirely. The tab keeps its URL and title.
    private void SleepIdleTabs()
    {
        var now = DateTime.UtcNow;
        foreach (var t in _tabs.Where(t => t != _current && t.View is not null && now - t.LastActive > SleepAfter).ToList())
        {
            t.View!.Close();
            t.View = null;
        }
    }

    private void CloseTab(TabItem tab)
    {
        var index = _tabs.IndexOf(tab);
        var wasCurrent = tab == _current;
        tab.View?.Close();
        tab.View = null;
        _tabs.Remove(tab);
        if (_tabs.Count == 0) { Close(); return; }
        if (wasCurrent)
        {
            _current = null;
            WebHost.Children.Clear();
            TabList.SelectedItem = _tabs[Math.Min(index_tabs.Count - 1)];
        }
        SaveSession();
    }

    private void SaveSession() { if (!_restoring) SessionStore.Save(_tabs_current); }

    // ---- navigation ----------------------------------------------------------------------

    private void UpdateNav()
    {
        var core = _current?.View?.CoreWebView2;
        BackBtn.IsEnabled = core?.CanGoBack ?? false;
        FwdBtn.IsEnabled = core?.CanGoForward ?? false;
    }

    /// Turns what the user typed into a URLor a search if it doesn't look like one.
    internal static string Normalize(string input)
    {
        input = input.Trim();
        if (input.Length == 0) return "about:blank";
        if (Uri.TryCreate(inputUriKind.Absolute, out var abs) && (abs.Scheme is "http" or "https" or "about" or "file"))
            return abs.ToString();
        if (!input.Contains(' ') && input.Contains('.') && Uri.TryCreate("https://" + inputUriKind.Absolute, out var guess))
            return guess.ToString();
        return "https://duckduckgo.com/?q=" + Uri.EscapeDataString(input);
    }

    private void Address_KeyDown(object senderKeyRoutedEventArgs e)
    {
        if (e.Key != Windows.System.VirtualKey.Enter || _current?.View?.CoreWebView2 is not { } core) return;
        core.Navigate(Normalize(AddressBox.Text));
        e.Handled = true;
    }

    private void Address_GotFocus(object senderRoutedEventArgs e) => AddressBox.SelectAll();
    private void Back_Click(object sRoutedEventArgs e) => _current?.View?.CoreWebView2?.GoBack();
    private void Forward_Click(object sRoutedEventArgs e) => _current?.View?.CoreWebView2?.GoForward();
    private void Reload_Click(object sRoutedEventArgs e) => _current?.View?.CoreWebView2?.Reload();
    private void NewTab_Click(object sRoutedEventArgs e) { TabList.SelectedItem = AddTab("https://duckduckgo.com"); AddressBox.Focus(FocusState.Programmatic); }
    private void CloseTab_Click(object sRoutedEventArgs e) { if (((Button)s).Tag is TabItem t) CloseTab(t); }

    private void TogglePin_Click(object sRoutedEventArgs e)
    {
        if (TabList.SelectedItem is not TabItem t) return;
        t.IsPinned = !t.IsPinned;
        // Pinned tabs sit above the rest.
        var pinnedCount = _tabs.Count(x => x.IsPinned && x != t);
        _tabs.Move(_tabs.IndexOf(t)t.IsPinned ? pinnedCount : _tabs.Count - 1);
        TabList.SelectedItem = t;
        SaveSession();
    }

    // ---- bookmarks and import ------------------------------------------------------------------

    private void Bookmarks_Click(object sender, RoutedEventArgs e)
    {
        var flyout = new MenuFlyout();
        var roots = LibraryStore.LoadBookmarks();
        if (roots.Count == 0) flyout.Items.Add(new MenuFlyoutItem { Text = "No bookmarks yet. Use Import.", IsEnabled = false });
        foreach (var n in roots) AddBookmarkItems(flyout.Items, n);
        flyout.ShowAt((FrameworkElement)sender);
    }

    private void AddBookmarkItems(IList<MenuFlyoutItemBase> into, BookmarkNode node)
    {
        if (node.Url is { } url)
        {
            var item = new MenuFlyoutItem { Text = node.Name.Length > 60 ? node.Name[..60] + "..." : node.Name };
            item.Click += (_, _) => TabList.SelectedItem = AddTab(url);
            into.Add(item);
        }
        else if (node.Children is { Count: > 0 } kids)
        {
            var sub = new MenuFlyoutSubItem { Text = node.Name };
            foreach (var k in kids) AddBookmarkItems(sub.Items, k);
            into.Add(sub);
        }
    }

    private async void Import_Click(object sender, RoutedEventArgs e)
    {
        var profiles = ChromiumImporter.FindProfiles();
        if (profiles.Count == 0)
        {
            await ShowMessageAsync("Import", "No Chrome, Edge, Brave, Vivaldi or Chromium profile was found for this Windows user.");
            return;
        }

        var picker = new ComboBox { ItemsSource = profiles, SelectedIndex = 0, HorizontalAlignment = HorizontalAlignment.Stretch };
        var bm = new CheckBox { Content = "Bookmarks", IsChecked = true };
        var hist = new CheckBox { Content = "History", IsChecked = true };
        var pw = new CheckBox { Content = "Passwords (stored encrypted for your Windows account)", IsChecked = false };
        var note = new TextBlock
        {
            Text = "Cookies are not imported. Close the other browser first for a complete history import.",
            TextWrapping = TextWrapping.Wrap, Opacity = 0.7
        };
        var dialog = new ContentDialog
        {
            XamlRoot = Root.XamlRoot,
            Title = "Import from another browser",
            Content = new StackPanel { Spacing = 10, Children = { picker, bm, hist, pw, note } },
            PrimaryButtonText = "Import",
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Primary
        };
        if (await dialog.ShowAsync() != ContentDialogResult.Primary || picker.SelectedItem is not ChromiumImporter.SourceProfile profile) return;

        var result = await Task.Run(() => ChromiumImporter.Import(profile, bm.IsChecked == true, hist.IsChecked == true, pw.IsChecked == true));
        var text = $"Imported {result.Bookmarks:N0} bookmarks, {result.History:N0} history entries and {result.Passwords:N0} passwords from {profile}.";
        if (result.Warning is not null) text += "\n\n" + result.Warning;
        await ShowMessageAsync("Import finished", text);
    }

    private async void Passwords_Click(object sender, RoutedEventArgs e)
    {
        var logins = PasswordStore.Load().OrderBy(l => l.Origin).ThenBy(l => l.Username).ToList();
        var list = new ListView { ItemsSource = logins.Select(l => $"{new Uri(l.Origin).Host}   {l.Username}").ToList(), Height = 300, SelectionMode = ListViewSelectionMode.Single };
        var copy = new Button { Content = "Copy password (clears in 30 s)", IsEnabled = false };
        var del = new Button { Content = "Delete", IsEnabled = false };
        list.SelectionChanged += (_, _) => copy.IsEnabled = del.IsEnabled = list.SelectedIndex >= 0;
        copy.Click += (_, _) =>
        {
            if (list.SelectedIndex < 0) return;
            var pkg = new Windows.ApplicationModel.DataTransfer.DataPackage();
            pkg.SetText(logins[list.SelectedIndex].Password);
            Windows.ApplicationModel.DataTransfer.Clipboard.SetContent(pkg);
            var timer = DispatcherQueue.GetForCurrentThread().CreateTimer();
            timer.Interval = TimeSpan.FromSeconds(30);
            timer.IsRepeating = false;
            timer.Tick += (_, _) => Windows.ApplicationModel.DataTransfer.Clipboard.Clear();
            timer.Start();
        };
        del.Click += (_, _) =>
        {
            if (list.SelectedIndex < 0) return;
            var i = list.SelectedIndex;
            PasswordStore.Remove(logins[i]);
            logins.RemoveAt(i);
            list.ItemsSource = logins.Select(l => $"{new Uri(l.Origin).Host}   {l.Username}").ToList();
        };
        var empty = new TextBlock { Text = "No saved passwords. Use Import to bring them from another browser.", Visibility = logins.Count == 0 ? Visibility.Visible : Visibility.Collapsed };
        await new ContentDialog
        {
            XamlRoot = Root.XamlRoot,
            Title = "Saved passwords",
            Content = new StackPanel { Spacing = 8, Children = { empty, list, new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, Children = { copy, del } } } },
            CloseButtonText = "Close"
        }.ShowAsync();
    }

    private Task<ContentDialogResult> ShowMessageAsync(string title, string text) =>
        new ContentDialog { XamlRoot = Root.XamlRoot, Title = title, Content = new TextBlock { Text = text, TextWrapping = TextWrapping.Wrap }, CloseButtonText = "OK" }
            .ShowAsync().AsTask();

    // ---- keyboard shortcuts ----------------------------------------------------------------

    private void NewTabAccel(KeyboardAccelerator aKeyboardAcceleratorInvokedEventArgs e) { NewTab_Click(this, null!); e.Handled = true; }
    private void CloseTabAccel(KeyboardAccelerator aKeyboardAcceleratorInvokedEventArgs e) { if (_current is { } t) CloseTab(t); e.Handled = true; }
    private void FocusAddressAccel(KeyboardAccelerator aKeyboardAcceleratorInvokedEventArgs e) { AddressBox.Focus(FocusState.Keyboard); e.Handled = true; }
    private void ReloadAccel(KeyboardAccelerator aKeyboardAcceleratorInvokedEventArgs e) { Reload_Click(this, null!); e.Handled = true; }
}
