# ArcX for Windows (C# · WinUI 3 · WebView2)

The Windows version of [ArcX](https://github.com/Vihaancoding/ArcX), an Arc-style browser. It has the
same model as the macOS app: a vertical sidebar, Spaces with their own cookies and storage, pinned
tabs with folders, Today tabs that archive themselves, a favorites grid, a Spotlight-style command
bar and split view. It is adapted to Windows: Mica instead of `NSVisualEffectView`, Segoe UI Variable
instead of SF Pro, and Segoe Fluent Icons instead of SF Symbols.

* Windows 11 (designed for it). Also runs on Windows 10 1809 (build 17763) and later.
* C# 12 / .NET 8, WinUI 3 (Windows App SDK 1.8), Microsoft Edge WebView2, MVVM with CommunityToolkit.Mvvm.
* **Free to build and run.** Everything is a free NuGet package (Windows App SDK, WebView2 SDK,
  CommunityToolkit.Mvvm and xUnit are MIT-licensed or free Microsoft redistributables). The app is
  **unpackaged**: no MSIX, no signing certificate, no Developer Mode.

## Run it in Visual Studio 2022 Community

1. Install **Visual Studio 2022 Community** 17.8 or newer (free) from https://visualstudio.microsoft.com/vs/community/.
   In the installer, select the **WinUI application development** workload. On versions before
   17.10 it is **.NET desktop development** plus the optional **Windows App SDK C# Templates**
   component. That's all. You don't need a separate Windows SDK, because the build gets it from NuGet.
2. Make sure the **WebView2 Runtime** is installed. It ships with Windows 11 and current Windows 10.
   If ArcX says it is missing, install the free *Evergreen Bootstrapper* from
   https://developer.microsoft.com/microsoft-edge/webview2/.
3. Clone and open the solution:
   ```powershell
   git clone https://github.com/Vihaancoding/ArcX-Windows.git
   cd ArcX-Windows
   start ArcX.Windows.sln
   ```
4. In the toolbar, choose **Debug** and **x64**. On an ARM PC (Snapdragon) choose **ARM64** instead.
5. Make sure **ArcX.App** is the startup project (it is listed first, so it normally is). If not,
   right-click **ArcX.App** › *Set as Startup Project*. The launch profile next to the green
   button must say **ArcX (Unpackaged)**.
6. Press **F5**. NuGet packages are restored on the first build, which takes a minute.

### Command line (no Visual Studio)

```powershell
dotnet build ArcX.Windows.sln -c Debug -p:Platform=x64
.\src\ArcX.App\bin\x64\Debug\net8.0-windows10.0.19041.0\win-x64\ArcX.exe
dotnet test tests\ArcX.Core.Tests   # core logic tests (also run on Linux/macOS)
```

The build output folder is self-contained for the Windows App SDK (`WindowsAppSDKSelfContained`).
You can copy that folder to another PC with the .NET 8 Desktop Runtime and run `ArcX.exe` there.

## What carries over from the macOS app

| macOS ArcX | ArcX for Windows |
| --- | --- |
| `NSVisualEffectView` sidebar with a space tint | Mica window backdrop (Desktop Acrylic on Windows 10, solid color as a last resort). A faint tint in the space color sits on top. |
| SF Pro, SF Symbols | Segoe UI Variable (Segoe UI on Windows 10), Segoe Fluent Icons / MDL2 glyphs |
| `WKWebView` | WebView2 (Chromium, the Evergreen runtime that Windows keeps up to date) |
| `WKWebsiteDataStore(forIdentifier:)` per space | One WebView2 user data folder with **one `CoreWebView2Profile` per space** (`CoreWebView2ControllerOptions.ProfileName`). Cookies, local storage, IndexedDB, cache and permissions are isolated and persistent. |
| Two-finger trackpad swipe (`NSEvent` scroll phases) | Two-finger **precision touchpad** swipe over the sidebar, read from `PointerWheelChanged` horizontal deltas. Windows has no gesture phases, so a swipe commits at a distance threshold, and a quiet period ends it. |
| `WKContentRuleList` | `WebResourceRequested` filters, one URI filter per listed domain, so only matching requests reach ArcX. Third-party requests are answered with 403. **No injected JavaScript.** |
| Tab sleep: destroy `WKWebView`, keep snapshot | Two stages. First `CoreWebView2.TrySuspendAsync()` (with `MemoryUsageTargetLevel.Low`), then **dispose the WebView2** of long-idle tabs, keeping URL, title, favicon and a `CapturePreviewAsync` JPEG snapshot. |
| Never sleep media / downloading tabs | Never sleeps visible tabs, tabs where `IsDocumentPlayingAudio` is true, or tabs with running downloads. |
| `~/Library/Containers/…/ArcX` JSON | `%LOCALAPPDATA%\ArcX\*.json` (session, settings, history, bookmarks, archive). WebView2 data is in `%LOCALAPPDATA%\ArcX\WebView2`. |
| Tab Memory window | **Tab Memory** window (Ctrl+Alt+M). For each tab it shows the renderer process ID and private bytes (from `GetProcessExtendedInfosAsync`), its state (awake/suspended/discarded), snapshot size, idle time and why it is kept awake. |
| Design tokens (`DS.Spacing/Radius/Palette/Motion`) | `Themes/Tokens.xaml` and `Themes/Motion.cs` hold the same values: spacing 4/8/12/16/20/24/32/40, radii 7/9/12/18, layered light/dark neutrals with no pure black, and short ease-out curves. The SwiftUI springs become Composition natural-motion springs with the same response and damping. |

### Features

* **Sidebar.** An address pill, the favorites grid, the space name, **Pinned** with collapsible
  folders, *New Tab*, and **Today**. At the bottom is the space bar: library menu, space icons with
  a spring-animated sliding indicator, and *New Space*.
* **Spaces.** Each has a name, color and icon (a Fluent glyph or any emoji) and its own profile.
  Switch with the space bar, Alt+1…9, Ctrl+Alt+← / →, Ctrl+Shift+P, the start page chips, or a
  two-finger swipe over the sidebar. The sidebar content slides in the direction of travel.
  Right-click a space icon to edit it, clear its website data or delete it (which deletes the profile too).
* **Drag and drop.** Reorder tabs in Pinned and Today. Drop a tab into Pinned to pin it, onto a
  folder to file it, into Today to unpin it, onto Favorites to add a favorite, or onto a space icon
  to move it to that space. An insertion line and drag captions show the target. Links dragged
  in from other apps open as new tabs.
* **Command bar** (Ctrl+T new tab, Ctrl+L / Ctrl+K current tab). Results are grouped as Suggestions,
  Tabs, Spaces, Bookmarks, History and Commands, built from in-memory data only. Use ↑/↓ and Enter;
  Esc closes it.
* **Search engine.** Google by default. DuckDuckGo, Bing or Ecosia in Settings (Ctrl+,).
* **Navigation.** Back, forward, reload/stop, find on page with the native WebView2 Find API
  (match count, all matches highlighted), zoom, Ctrl+W, Ctrl+Shift+T (the last 50 closed tabs), and
  split view (Ctrl+Shift+=, or right-click a tab › *Open in Split View*).
* **Downloads.** ArcX handles downloads itself, replacing the default WebView2 flyout. A toast
  confirms each one. The Library shows progress, *Open*, *Show in folder* and *Cancel*.
* **History, bookmarks, archive** in the Library window (Ctrl+H / Ctrl+J).
* **Start page.** A greeting, one search field, space chips and recent sites.
* **Today tabs** are archived after 12 hours unused (configurable; 0 = never) and can be restored
  from Library › Archived.
* **Responsive.** Wide windows get a 264 px sidebar and medium ones 236 px. Below 860 px, or after
  Ctrl+S, the sidebar hides. Hovering the left edge brings it back as a floating panel.

## Keyboard shortcuts

| Action | Keys |
| --- | --- |
| New tab / open location / command bar | Ctrl+T / Ctrl+L / Ctrl+K |
| Close tab / reopen closed tab | Ctrl+W / Ctrl+Shift+T |
| Next / previous tab | Ctrl+Tab / Ctrl+Shift+Tab (also Ctrl+PgDn / Ctrl+PgUp) |
| Tab 1–9 | Ctrl+1…Ctrl+9 (Ctrl+9 = last) |
| Space 1–9 / next–previous / picker | Alt+1…Alt+9 / Ctrl+Alt+→ ← / Ctrl+Shift+P |
| New space | Ctrl+Shift+N |
| Toggle sidebar | Ctrl+S |
| Pin / unpin, copy link | Ctrl+D, Ctrl+Shift+C |
| Find / next / previous | Ctrl+F / F3 or Ctrl+G / Shift+F3 or Ctrl+Shift+G |
| Zoom in / out / reset | Ctrl+= / Ctrl+- / Ctrl+0 |
| Back / forward / reload | Alt+← / Alt+→ (Ctrl+[ / Ctrl+]) / Ctrl+R or F5 |
| Split view | Ctrl+Shift+= |
| History / downloads | Ctrl+H (Ctrl+Y) / Ctrl+J |
| Tab memory debug view | Ctrl+Alt+M |
| Settings | Ctrl+, |
| Developer tools | F12 (WebView2) |

## Architecture (MVVM)

```
ArcX.Windows.sln
src/ArcX.Core/            net8.0, no Windows dependencies (builds and tests anywhere)
  Models/                 TabRecord, SpaceRecord, SessionRecord, Bookmark, HistoryEntry, ArchivedTab,
                          AppSettings, SpacePalette/SpaceIcons, SearchEngines
  Services/               UrlParser, JsonStore (atomic writes), AppPaths, BlockList (+ bundled list),
                          SleepPolicy/ArchivePolicy (pure decision logic), CommandSearch, Formatting
  Import/                 ArcSidebarParser (StorableSidebar.json), ChromiumBookmarksParser, ArcLocator
src/ArcX.App/             WinUI 3, unpackaged
  App.xaml, MainWindow    Mica, custom title bar, layout, web view placement, shortcuts
  Themes/                 Tokens.xaml (design tokens), Styles.xaml, Motion.cs (springs, ease-out)
  ViewModels/             BrowserViewModel (central state), SpaceViewModel, TabViewModel,
                          CommandBarViewModel, FindViewModel, DownloadsViewModel, MemoryViewModel,
                          SettingsViewModel, FavoriteViewModel, LibraryEntry
  Services/               WebContentService (environment + profiles), TabWebHost (one tab's WebView2:
                          events, blocking, find, zoom, snapshot, suspend, dispose), TabSleepService
  Views/                  SidebarView, CommandBarView, StartPageView, LibraryWindow, MemoryWindow,
                          SettingsDialog, SpaceEditorDialog, ArcImportDialog
tests/ArcX.Core.Tests/    xUnit: URL parsing, sleep/archive policies, blocking, command bar, JSON, Arc import
```

View models never touch window code: they talk to the window through `IBrowserShell`, which
`MainWindow` implements. All UI bindings are compile-checked `x:Bind`.

## Performance and battery

* **One sweep timer** (15–60 s, from the sleep setting). It runs only while the window is visible
  and pauses when it is minimized or hidden. A catch-up sweep runs when the window comes back.
* **Stage 1, suspend** (default 10 min): `TrySuspendAsync` freezes the hidden renderer and trims
  memory. Selecting the tab resumes it at once, with page state intact.
* **Stage 2, unload** (default 60 min): the WebView2 is closed. Only URL, title, favicon and a
  700 px JPEG snapshot stay. The snapshot covers the page while it reloads.
* Visible tabs, split-view partners, tabs playing audio and tabs with running downloads are never
  slept. Content-blocking filters are per domain, so ordinary requests don't cross into .NET at all.
* To check it, open **Tab Memory** (Ctrl+Alt+M), set *Suspend after* to 1 minute in Settings,
  switch away from a few tabs, then click *Run sleep check now*. Renderer processes disappear from
  Task Manager (under ArcX › WebView2) as tabs are unloaded.

## Importing from Arc (Library menu › Import from Arc…)

Arc for Windows is an MSIX app, so its data is in its package's virtualized folder:
`%LOCALAPPDATA%\Packages\TheBrowserCompany.Arc_<publisher id>\LocalCache\Local\Arc`. ArcX finds it
automatically, or you can pick `StorableSidebar.json` by hand.

* **Imported:** spaces (name, color, emoji icon), pinned tabs with folders, Today tabs and favorites
  from `StorableSidebar.json`. Arc for Windows writes the same layout as the Mac app
  (`sidebar.containers[].spaces/items`, items with `childrenIds`, `data.tab.savedURL`), so the parser
  is a direct port of the macOS one: defensive, it counts unknown item kinds as *skipped*, merges
  same-name spaces and skips duplicate URLs. Chromium `Bookmarks` files are imported too, if Arc has
  them under `User Data\<profile>\`.
* **Not imported on Windows (honest list):**
  * **Passwords and cookies.** The macOS importer reads the *Arc Safe Storage* Keychain item and
    decrypts Chromium's `v10` AES-CBC values. That is macOS-only. On Windows, Chromium-based browsers
    protect the key with DPAPI and, in recent versions, app-bound encryption tied to the browser's own
    service. ArcX doesn't try to get around that. Export passwords from Arc as CSV and import them
    into a password manager instead.
  * **History.** It's a SQLite database. Reading it would add a native SQLite dependency, so it is
    left for later (see below).
  * Easels, Notes, Boosts, Little Arc, split-view layouts (their tabs are imported individually) and
    extensions.
* I built the Windows paths and the `StorableSidebar.json` layout from public Arc export tools and
  from the macOS format. I could not test them against a real Arc for Windows install. If Arc
  changes the format, the import reports warnings instead of failing.

## Known limitations

* **Zoom.** The WinUI 3 `WebView2` control doesn't expose the controller's `ZoomFactor`, so
  Ctrl+= / Ctrl+- / Ctrl+0 use CSS `zoom`, re-applied after each navigation. Ctrl+mouse wheel still
  uses the engine's native zoom.
* **Unloaded tabs lose their back/forward list.** WebView2 has no API like WebKit's
  `interactionState`, so an unloaded tab reloads its last URL. Suspended tabs (stage 1) keep everything.
* **Touchpad swipe** depends on the touchpad sending horizontal wheel input, which precision
  touchpads do. Mice with a tilt wheel trigger it too. Swipes over web content stay with the page.
* **Shortcuts while a page has focus.** WebView2 forwards keys it doesn't handle to the window's
  `KeyboardAccelerators`. Keys a page handles itself (for example in a web editor) win.
* **Per-tab memory** is the private bytes of the tab's renderer process. Same-site tabs can share a
  renderer, and the view says so. GPU and browser processes are reported separately.
* Single window. Dragging tabs into another window isn't supported.

## What to add next

1. **History import from Arc** with `Microsoft.Data.Sqlite` (MIT). Copy the locked database to a temp
   file first, as the macOS importer does.
2. **Session restore for unloaded tabs.** Persist a small per-tab back/forward stack and replay it.
3. **Password autofill** through WebView2's built-in password manager per profile
   (`CoreWebView2Profile.IsPasswordAutosaveEnabled`), with a Settings toggle.
4. **Peek / Little Arc.** A small floating window for links opened from other apps. Register ArcX as
   a browser with the free `HKCU` registration, without MSIX.
5. **Tab search across spaces** with fuzzy ranking in the command bar (`CommandSearch` is ready for it).
6. **Extensions.** WebView2 supports `CoreWebView2Profile.AddBrowserExtensionAsync` for unpacked
   Chromium extensions, so an uBlock Origin Lite toggle is feasible.
7. **Bigger, updatable blocklist.** Load EasyList-style host lists into `BlockList` at startup.
8. **Accessibility pass.** `AutomationProperties.Name` on icon-only buttons and Narrator testing for
   the command bar and the drag-and-drop alternatives (the context menus already cover them).
9. **MSIX packaging (optional, still free).** For a Start menu tile and auto-updates via App
   Installer, with a self-signed test certificate. This is only needed for distribution.
10. **UI tests** with WinAppDriver or Appium (free) on the CI runner.
