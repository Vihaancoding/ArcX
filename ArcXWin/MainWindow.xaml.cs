using System.Collections.ObjectModel;
using System.Reflection;
using System.Text.Json;
using ArcXWin.Models;
using ArcXWin.Services;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Microsoft.Web.WebView2.Core;

namespace ArcXWin;

public sealed record Suggestion(string Url, string Title)
{
    public override string ToString() => string.IsNullOrWhiteSpace(Title) ? Url : $"{Title}  -  {Url}";
}

public sealed partial class MainWindow : Window
{
    // How long a background tab may sit idle before its WebView2 is closed (renderer freed).
    private static readonly TimeSpan SleepAfter = TimeSpan.FromMinutes(5);
    private const string Home = "https://duckduckgo.com";

    private readonly ObservableCollection<TabItem> _tabs = new();
    private readonly DispatcherQueueTimer _tick;
    private readonly Dictionary<string, HistoryEntry> _history = new();
    private List<Suggestion> _bookmarkFlat = new();
    private bool _historyDirty;
    private CoreWebView2Environment? _env;
    private string? _pageScript;
    private TabItem? _current;
    private bool _restoring;

    public MainWindow()
    {
        InitializeComponent();
        AppWindow.Resize(new Windows.Graphics.SizeInt32(1360, 860));
        TabList.ItemsSource = _tabs;
        LoadLibrary();

        _tick = DispatcherQueue.GetForCurrentThread().CreateTimer();
        _tick.Interval = TimeSpan.FromMinutes(1);
        _tick.Tick += (_, _) => { SleepIdleTabs(); FlushHistory(); };
        _tick.Start();

        Closed += (_, _) => { SessionStore.Save(_tabs, _current); FlushHistory(); };
        Restore();
    }

    // ---- library (history and bookmarks kept in memory for suggestions) ----------------------------

    private void LoadLibrary()
    {
        _history.Clear();
        foreach (var h in LibraryStore.LoadHistory()) _history[h.Url] = h;
        RebuildBookmarkIndex();
    }

    private void RebuildBookmarkIndex()
    {
        var flat = new List<Suggestion>();
        void Walk(BookmarkNode n)
        {
            if (n.Url is not null) flat.Add(new Suggestion(n.Url, n.Name));
            if (n.Children is not null) foreach (var c in n.Children) Walk(c);
        }
        foreach (var n in LibraryStore.LoadBookmarks()) Walk(n);
        _bookmarkFlat = flat;
        UpdateStar();
    }

    private void RecordVisit(string url, string title)
    {
        if (!url.StartsWith("http", StringComparison.OrdinalIgnoreCase)) return;
        _history.TryGetValue(url, out var old);
        _history[url] = new HistoryEntry(url, string.IsNullOrWhiteSpace(title) ? (old?.Title ?? "") : title, (old?.Visits ?? 0) + 1, DateTime.UtcNow);
        _historyDirty = true;
    }

    private void FlushHistory()
    {
        if (!_historyDirty) return;
        _historyDirty = false;
        try { LibraryStore.SaveHistory(_history.Values.OrderByDescending(h => h.LastVisit).Take(50000).ToList()); }
        catch (IOException) { _historyDirty = true; }
    }

    // ---- startup / restore ---------------------------------------------------------------------------

    private void Restore()
    {
        _restoring = true;
        var session = SessionStore.Load();
        if (session is { Tabs.Count: > 0 })
        {
            foreach (var r in session.Tabs)
                _tabs.Add(new TabItem { Id = r.Id, Url = r.Url, Title = r.Title, IsPinned = r.IsPinned });
        }
        else
        {
            _tabs.Add(new TabItem { Url = Home, Title = "New Tab" });
        }
        _restoring = false;
        // Only the selected tab gets a WebView2; the rest stay asleep until clicked.
        TabList.SelectedItem = _tabs.FirstOrDefault(t => t.Id == session?.Selected) ?? _tabs[0];
    }

    // One environment = one shared browser process group for every tab, which is the
    // memory-friendly setup (the equivalent of the macOS app's single WKProcessPool).
    private async Task<CoreWebView2Environment> EnvAsync() =>
        _env ??= await CoreWebView2Environment.CreateWithOptionsAsync(null, Path.Combine(SessionStore.DataFolder, "WebView2"), new CoreWebView2EnvironmentOptions());

    private string PageScript()
    {
        if (_pageScript is not null) return _pageScript;
        using var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("page.js")!;
        using var r = new StreamReader(s);
        return _pageScript = r.ReadToEnd();
    }

    // ---- tab lifecycle -------------------------------------------------------------------------------

    private async Task<WebView2?> EnsureViewAsync(TabItem tab)
    {
        if (tab.View is { } existing) return existing;

        var view = new WebView2 { HorizontalAlignment = HorizontalAlignment.Stretch, VerticalAlignment = VerticalAlignment.Stretch };
        tab.View = view;
        try
        {
            await view.EnsureCoreWebView2Async(await EnvAsync());
        }
        catch (Exception ex)
        {
            tab.View = null;
            await ShowMessageAsync("Can't start the web engine",
                "ArcX needs the Microsoft Edge WebView2 Runtime (included with Windows 11 and current Windows 10). " + ex.Message);
            return null;
        }
        var core = view.CoreWebView2;
        await core.AddScriptToExecuteOnDocumentCreatedAsync(PageScript());

        core.DocumentTitleChanged += (_, _) =>
        {
            tab.Title = string.IsNullOrWhiteSpace(core.DocumentTitle) ? core.Source : core.DocumentTitle;
            if (tab == _current) Title = tab.Title + " - ArcX";
            SaveSession();
        };
        core.SourceChanged += (_, _) =>
        {
            tab.Url = core.Source;
            if (tab == _current) { AddressBox.Text = tab.Url; UpdateStar(); }
            SaveSession();
        };
        core.HistoryChanged += (_, _) => { if (tab == _current) UpdateNav(); };
        core.NavigationStarting += (_, _) => { if (tab == _current) LoadBar.Visibility = Visibility.Visible; };
        core.NavigationCompleted += (_, e) =>
        {
            if (tab == _current) LoadBar.Visibility = Visibility.Collapsed;
            if (e.IsSuccess) RecordVisit(core.Source, core.DocumentTitle);
        };
        core.FaviconChanged += async (_, _) => await UpdateFaviconAsync(tab, core);
        core.NewWindowRequested += (_, e) =>
        {
            // Sized popups (OAuth sign-in windows) must keep window.opener, so let WebView2 open them itself.
            if (e.WindowFeatures.HasSize) return;
            e.Handled = true;
            TabList.SelectedItem = AddTab(e.Uri);
        };
        core.ContainsFullScreenElementChanged += (_, _) => SetFullScreen(core.ContainsFullScreenElement);
        core.WebMessageReceived += (_, e) => HandleMessage(tab, core, e.WebMessageAsJson);

        if (!string.IsNullOrEmpty(tab.Url)) core.Navigate(tab.Url);
        return view;
    }

    private static async Task UpdateFaviconAsync(TabItem tab, CoreWebView2 core)
    {
        try
        {
            if (string.IsNullOrEmpty(core.FaviconUri)) { tab.Favicon = null; return; }
            using var stream = await core.GetFaviconAsync(CoreWebView2FaviconImageFormat.Png);
            var bmp = new BitmapImage();
            await bmp.SetSourceAsync(stream);
            tab.Favicon = bmp;
        }
        catch (Exception) { /* icon is cosmetic */ }
    }

    private TabItem AddTab(string url)
    {
        var t = new TabItem { Url = url, Title = "New Tab" };
        _tabs.Add(t);
        SaveSession();
        return t;
    }

    private async void TabList_SelectionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (TabList.SelectedItem is not TabItem tab || tab == _current) return;

        var previous = _current;
        _current = tab;
        tab.LastActive = DateTime.UtcNow;
        PasswordBar.IsOpen = false;
        LoadBar.Visibility = Visibility.Collapsed;
        Title = tab.Title + " - ArcX";
        AddressBox.Text = tab.Url;

        var view = await EnsureViewAsync(tab);
        if (view is null || _current != tab) return;     // failed, or user clicked another tab meanwhile

        WebHost.Children.Clear();
        WebHost.Children.Add(view);
        view.CoreWebView2.MemoryUsageTargetLevel = CoreWebView2MemoryUsageTargetLevel.Normal;
        if (view.CoreWebView2.IsSuspended) view.CoreWebView2.Resume();
        UpdateNav();
        UpdateStar();

        if (previous?.View is { CoreWebView2: not null } pv) _ = BackgroundAsync(previous, pv);
        SaveSession();
    }

    // Background tabs: drop to low memory use and suspend scripts/rendering (no CPU while hidden).
    private static async Task BackgroundAsync(TabItem tab, WebView2 view)
    {
        tab.LastActive = DateTime.UtcNow;
        try
        {
            var core = view.CoreWebView2;
            core.MemoryUsageTargetLevel = CoreWebView2MemoryUsageTargetLevel.Low;
            await core.TrySuspendAsync();
        }
        catch (Exception) { /* page refused to suspend; the Low target still applies */ }
    }

    // After SleepAfter of idleness, close the WebView2 entirely. The tab keeps its URL and title.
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
        if (wasCurrent) WebHost.Children.Clear();
        tab.View?.Close();
        tab.View = null;
        _tabs.Remove(tab);
        if (_tabs.Count == 0) { Close(); return; }
        if (wasCurrent)
        {
            _current = null;
            TabList.SelectedItem = _tabs[Math.Min(index, _tabs.Count - 1)];
        }
        SaveSession();
    }

    private void SaveSession() { if (!_restoring) SessionStore.Save(_tabs, _current); }

    private void SetFullScreen(bool on)
    {
        AppWindow.SetPresenter(on ? AppWindowPresenterKind.FullScreen : AppWindowPresenterKind.Default);
        SidebarCol.Width = on ? new GridLength(0) : new GridLength(272);
        Sidebar.Visibility = on ? Visibility.Collapsed : Visibility.Visible;
    }

    // ---- page messages: shortcuts, save password, autofill -----------------------------------------------

    private void HandleMessage(TabItem tab, CoreWebView2 core, string json)
    {
        try
        {
            using var doc = JsonDocument.Parse(json);
            var root = doc.RootElement;
            switch (root.GetProperty("t").GetString())
            {
                case "key" when tab == _current:
                    HandleShortcut(root.GetProperty("key").GetString() ?? "", root.GetProperty("shift").GetBoolean());
                    break;
                case "need":
                    Autofill(core);
                    break;
                case "save" when tab == _current:
                    OfferSave(core.Source, root.GetProperty("user").GetString() ?? "", root.GetProperty("pass").GetString() ?? "");
                    break;
            }
        }
        catch (Exception e) when (e is JsonException or KeyNotFoundException or InvalidOperationException) { /* malformed page message */ }
    }

    private void HandleShortcut(string key, bool shift)
    {
        switch (key)
        {
            case "t": TabList.SelectedItem = AddTab(Home); FocusAddress(); break;
            case "w": if (_current is { } t) CloseTab(t); break;
            case "l": FocusAddress(); break;
            case "d": ToggleBookmark(); break;
            case "tab": CycleTab(shift ? -1 : 1); break;
            default:
                if (int.TryParse(key, out var n) && n >= 1 && _tabs.Count > 0)
                    TabList.SelectedItem = n == 9 ? _tabs[^1] : _tabs[Math.Min(n - 1, _tabs.Count - 1)];
                break;
        }
    }

    private void CycleTab(int step)
    {
        if (_tabs.Count == 0 || _current is null) return;
        var i = (_tabs.IndexOf(_current) + step + _tabs.Count) % _tabs.Count;
        TabList.SelectedItem = _tabs[i];
    }

    private static bool SameHost(string a, string b) =>
        Uri.TryCreate(a, UriKind.Absolute, out var ua) && Uri.TryCreate(b, UriKind.Absolute, out var ub)
        && string.Equals(ua.Host, ub.Host, StringComparison.OrdinalIgnoreCase);

    private static void Autofill(CoreWebView2 core)
    {
        // Only fill on https pages, and only with logins saved for this exact host.
        if (!Uri.TryCreate(core.Source, UriKind.Absolute, out var uri) || uri.Scheme != Uri.UriSchemeHttps) return;
        var match = PasswordStore.Load().FirstOrDefault(l => SameHost(l.Origin, core.Source));
        if (match is null) return;
        core.PostWebMessageAsJson(JsonSerializer.Serialize(new { t = "fill", user = match.Username, pass = match.Password }));
    }

    private void OfferSave(string pageUrl, string user, string pass)
    {
        if (string.IsNullOrEmpty(pass) || !Uri.TryCreate(pageUrl, UriKind.Absolute, out var uri) || uri.Scheme != Uri.UriSchemeHttps) return;
        var origin = uri.GetLeftPart(UriPartial.Authority);
        var same = PasswordStore.Load().Where(l => SameHost(l.Origin, origin) && l.Username == user).ToList();
        if (same.Any(l => l.Password == pass)) return;       // already saved
        var update = same.Count > 0;

        var action = new Button { Content = update ? "Update" : "Save" };
        action.Click += (_, _) =>
        {
            foreach (var old in same) PasswordStore.Remove(old);
            PasswordStore.Add(new[] { new SavedLogin(origin, user, pass) });
            PasswordBar.IsOpen = false;
        };
        PasswordBar.Title = update ? "Update saved password?" : "Save password?";
        PasswordBar.Message = (user.Length > 0 ? user + " on " : "") + uri.Host;
        PasswordBar.ActionButton = action;
        PasswordBar.IsOpen = true;
    }

    // ---- navigation ----------------------------------------------------------------------------------

    private void UpdateNav()
    {
        var core = _current?.View?.CoreWebView2;
        BackBtn.IsEnabled = core?.CanGoBack ?? false;
        FwdBtn.IsEnabled = core?.CanGoForward ?? false;
    }

    /// Turns what the user typed into a URL, or a search if it doesn't look like one.
    internal static string Normalize(string input)
    {
        input = input.Trim();
        if (input.Length == 0) return "about:blank";
        if (input.StartsWith("localhost", StringComparison.OrdinalIgnoreCase) && !input.Contains(' ')) return "http://" + input;
        if (Uri.TryCreate(input, UriKind.Absolute, out var abs) && (abs.Scheme is "http" or "https" or "about" or "file"))
            return abs.ToString();
        if (!input.Contains(' ') && input.Contains('.') && Uri.TryCreate("https://" + input, UriKind.Absolute, out var guess))
            return guess.ToString();
        return "https://duckduckgo.com/?q=" + Uri.EscapeDataString(input);
    }

    private async void NavigateTo(string url)
    {
        if (_current is null) return;
        var view = await EnsureViewAsync(_current);
        view?.CoreWebView2.Navigate(url);
    }

    private void Address_TextChanged(AutoSuggestBox sender, AutoSuggestBoxTextChangedEventArgs args)
    {
        if (args.Reason != AutoSuggestionBoxTextChangeReason.UserInput) return;
        sender.ItemsSource = Suggest(sender.Text);
    }

    private List<Suggestion> Suggest(string query)
    {
        var terms = query.ToLowerInvariant().Split(' ', StringSplitOptions.RemoveEmptyEntries);
        if (terms.Length == 0 || query.Length < 2) return new();
        bool Match(string url, string title)
        {
            var hay = (url + " " + title).ToLowerInvariant();
            return terms.All(t => hay.Contains(t));
        }
        var bookmarks = _bookmarkFlat.Where(b => Match(b.Url, b.Title)).Take(3);
        var history = _history.Values.Where(h => Match(h.Url, h.Title))
            .OrderByDescending(h => h.Visits).ThenByDescending(h => h.LastVisit).Take(6)
            .Select(h => new Suggestion(h.Url, h.Title));
        return bookmarks.Concat(history).GroupBy(s => s.Url).Select(g => g.First()).Take(7).ToList();
    }

    private void Address_QuerySubmitted(AutoSuggestBox sender, AutoSuggestBoxQuerySubmittedEventArgs args)
    {
        NavigateTo(args.ChosenSuggestion is Suggestion s ? s.Url : Normalize(args.QueryText));
        // Hand focus to the page so keys go to it.
        _current?.View?.Focus(FocusState.Programmatic);
    }

    private void FocusAddress()
    {
        AddressBox.Focus(FocusState.Keyboard);
        if (FindTextBox(AddressBox) is { } tb) tb.SelectAll();
    }

    private static TextBox? FindTextBox(DependencyObject root)
    {
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(root); i++)
        {
            var child = VisualTreeHelper.GetChild(root, i);
            if (child is TextBox tb) return tb;
            if (FindTextBox(child) is { } found) return found;
        }
        return null;
    }

    private void Back_Click(object s, RoutedEventArgs e) => _current?.View?.CoreWebView2?.GoBack();
    private void Forward_Click(object s, RoutedEventArgs e) => _current?.View?.CoreWebView2?.GoForward();
    private void Reload_Click(object s, RoutedEventArgs e) => _current?.View?.CoreWebView2?.Reload();
    private void NewTab_Click(object s, RoutedEventArgs e) { TabList.SelectedItem = AddTab(Home); FocusAddress(); }
    private void CloseTab_Click(object s, RoutedEventArgs e) { if (((Button)s).Tag is TabItem t) CloseTab(t); }
    private void Duplicate_Click(object s, RoutedEventArgs e) { if (TabList.SelectedItem is TabItem t) TabList.SelectedItem = AddTab(t.Url); }

    private void CloseOthers_Click(object s, RoutedEventArgs e)
    {
        if (TabList.SelectedItem is not TabItem keep) return;
        foreach (var t in _tabs.Where(t => t != keep && !t.IsPinned).ToList()) CloseTab(t);
    }

    private void TogglePin_Click(object s, RoutedEventArgs e)
    {
        if (TabList.SelectedItem is not TabItem t) return;
        t.IsPinned = !t.IsPinned;
        // Pinned tabs sit above the rest.
        var pinnedCount = _tabs.Count(x => x.IsPinned && x != t);
        _tabs.Move(_tabs.IndexOf(t), t.IsPinned ? pinnedCount : _tabs.Count - 1);
        TabList.SelectedItem = t;
        SaveSession();
    }

    // ---- bookmarks -----------------------------------------------------------------------------------

    private void UpdateStar()
    {
        var on = _current is not null && _bookmarkFlat.Any(b => b.Url == _current.Url);
        StarBtn.Content = on ? "" : "";
    }

    private void ToggleBookmark()
    {
        if (_current is null || !_current.Url.StartsWith("http", StringComparison.OrdinalIgnoreCase)) return;
        var roots = LibraryStore.LoadBookmarks();
        var url = _current.Url;
        if (_bookmarkFlat.Any(b => b.Url == url))
        {
            void Strip(List<BookmarkNode> list)
            {
                list.RemoveAll(n => n.Url == url);
                foreach (var n in list) if (n.Children is not null) Strip(n.Children);
            }
            Strip(roots);
        }
        else
        {
            var folder = roots.FirstOrDefault(n => n.Name == "Bookmarks" && n.Children is not null);
            if (folder is null) { folder = new BookmarkNode { Name = "Bookmarks", Children = new() }; roots.Insert(0, folder); }
            folder.Children!.Add(new BookmarkNode { Name = _current.Title, Url = url });
        }
        LibraryStore.SaveBookmarks(roots);
        RebuildBookmarkIndex();
    }

    private void Star_Click(object s, RoutedEventArgs e) => ToggleBookmark();

    private void Bookmarks_Click(object sender, RoutedEventArgs e)
    {
        var flyout = new MenuFlyout();
        var roots = LibraryStore.LoadBookmarks();
        if (roots.Count == 0) flyout.Items.Add(new MenuFlyoutItem { Text = "No bookmarks yet. Press Ctrl+D or use Import.", IsEnabled = false });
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

    // ---- import and saved passwords ------------------------------------------------------------------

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
        FlushHistory();
        LoadLibrary();
        var text = $"Imported {result.Bookmarks:N0} bookmarks, {result.History:N0} history entries and {result.Passwords:N0} passwords from {profile}.";
        if (result.Warning is not null) text += "\n\n" + result.Warning;
        await ShowMessageAsync("Import finished", text);
    }

    private async void Passwords_Click(object sender, RoutedEventArgs e)
    {
        var logins = PasswordStore.Load().OrderBy(l => l.Origin).ThenBy(l => l.Username).ToList();
        List<string> Labels() => logins.Select(l => $"{(Uri.TryCreate(l.Origin, UriKind.Absolute, out var u) ? u.Host : l.Origin)}   {l.Username}").ToList();
        var list = new ListView { ItemsSource = Labels(), Height = 300, SelectionMode = ListViewSelectionMode.Single };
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
            list.ItemsSource = Labels();
        };
        var empty = new TextBlock
        {
            Text = "No saved passwords. Sign in to a site and choose Save, or use Import.",
            Visibility = logins.Count == 0 ? Visibility.Visible : Visibility.Collapsed
        };
        await new ContentDialog
        {
            XamlRoot = Root.XamlRoot,
            Title = "Saved passwords",
            Content = new StackPanel
            {
                Spacing = 8,
                Children = { empty, list, new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, Children = { copy, del } } }
            },
            CloseButtonText = "Close"
        }.ShowAsync();
    }

    private Task<ContentDialogResult> ShowMessageAsync(string title, string text) =>
        new ContentDialog { XamlRoot = Root.XamlRoot, Title = title, Content = new TextBlock { Text = text, TextWrapping = TextWrapping.Wrap }, CloseButtonText = "OK" }
            .ShowAsync().AsTask();

    // ---- keyboard shortcuts (when the sidebar has focus; pages use page.js) --------------------------------

    private void NewTabAccel(KeyboardAccelerator a, KeyboardAcceleratorInvokedEventArgs e) { HandleShortcut("t", false); e.Handled = true; }
    private void CloseTabAccel(KeyboardAccelerator a, KeyboardAcceleratorInvokedEventArgs e) { HandleShortcut("w", false); e.Handled = true; }
    private void FocusAddressAccel(KeyboardAccelerator a, KeyboardAcceleratorInvokedEventArgs e) { FocusAddress(); e.Handled = true; }
    private void StarAccel(KeyboardAccelerator a, KeyboardAcceleratorInvokedEventArgs e) { ToggleBookmark(); e.Handled = true; }
}
