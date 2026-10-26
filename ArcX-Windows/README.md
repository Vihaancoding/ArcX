# ArcX for Windows (C# · WinUI 3 · WebView2)

ArcX for Windows is the Windows version of ArcX, an Arc-style browser. The macOS app lives on this
repository's `main` branch; the Windows app lives on the **`windows`** branch in this
`ArcX-Windows/` folder.

It keeps the same model as the macOS app: a vertical sidebar, **Spaces** with their own cookies and
storage, pinned tabs with folders, **Today** tabs that archive themselves, a favorites grid, a
Spotlight-style command bar, split view and automatic tab sleeping. It is adapted to Windows: Mica
instead of `NSVisualEffectView`, Segoe UI Variable instead of SF Pro, and Segoe Fluent Icons instead
of SF Symbols.

* Windows 11 (designed for it). Also runs on Windows 10 1809 (build 17763) and later. x64 and ARM64.
* C# 12 / .NET 8, WinUI 3 (Windows App SDK 1.8), Microsoft Edge WebView2, MVVM with CommunityToolkit.Mvvm.
* **Free to build and run.** Only free NuGet packages. The app is **unpackaged**: no MSIX, no signing
  certificate, no Developer Mode.

> **Testing:** ready-to-run test builds (`ArcX-Windows-x64.zip`, `ArcX-Windows-ARM64.zip`) are
> attached to the *ArcX for Windows test build* pre-releases at
> https://github.com/Vihaancoding/ArcX/releases. Extract the ZIP and run `ArcX.exe`; nothing else
> needs to be installed besides the WebView2 runtime that ships with Windows 11. Setup for
> testers, the full checklist, known limitations and a bug report template are in
> **[TESTING.md](TESTING.md)**.

## Status

| Area | Status |
| --- | --- |
| Build | ✅ Compiles in GitHub Actions on `windows-latest` (x64 and ARM64), 0 warnings. Workflow: `.github/workflows/windows-build.yml` at the repository root. |
| Test builds | Self-contained Release ZIPs for x64 and ARM64, built by `.github/workflows/windows-package.yml`. Each ZIP is extracted and launched on a Windows runner of the same architecture before it is published (`packaging/smoke-test.ps1`). |
| Core logic | ✅ 34 xUnit tests pass in CI (URL parsing, sleep/archive rules, blocking, command bar, persistence, Arc import). |
| App behavior | ⚠️ **Implemented but not yet tested interactively on Windows.** The first manual pass follows [TESTING.md](TESTING.md). |

### Features (implemented)

| Feature | Notes |
| --- | --- |
| Sidebar | Address pill, favorites grid, Space name, **Pinned** with collapsible folders, *New Tab*, **Today**, and a space bar with a spring-animated sliding indicator |
| Spaces | Name, color, icon (Fluent glyph or emoji); create, edit, delete; **one WebView2 profile per Space** (`CoreWebView2Profile`), so cookies, storage, cache and permissions are isolated and persistent |
| Switching Spaces | Space bar, Alt+1…9, Ctrl+Alt+← →, Ctrl+Shift+P, start page chips, and a **two-finger touchpad swipe over the sidebar** (horizontal `PointerWheelChanged` deltas) |
| Drag and drop | Reorder; drop into Pinned to pin, onto a folder to file, into Today to unpin, onto Favorites, or onto a Space icon to move it there; links from other apps open as tabs |
| Command bar | Ctrl+T / Ctrl+L / Ctrl+K. Groups: Suggestions, Tabs, Spaces, Bookmarks, History, Commands. In-memory data only, keyboard driven |
| Search | Google by default; DuckDuckGo, Bing or Ecosia in Settings |
| Navigation | Back, forward, reload/stop, find on page (native WebView2 Find API), zoom, Ctrl+W, Ctrl+Shift+T, split view |
| Downloads | Handled by ArcX (the WebView2 flyout is suppressed): progress, open, show in folder, cancel |
| History, bookmarks, archive | Library window (Ctrl+H / Ctrl+J) |
| Start page | Greeting, search, Space chips, recent sites |
| Today tabs | Archived after 12 h unused (configurable), restorable from Library › Archived |
| Tab sleeping | Stage 1: `TrySuspendAsync` after N minutes (default 10). Stage 2: dispose the WebView2 after the unload time (default 60), keeping URL, title, favicon and a `CapturePreviewAsync` snapshot. Never for visible tabs, tabs playing audio or tabs that are downloading |
| Tab Memory | Debug window (Ctrl+Alt+M): per-tab renderer PID and private bytes, state, snapshot size, idle time, and why a tab is kept awake |
| Content blocking | `WebResourceRequested` filters against a bundled list of about 90 ad/tracker domains, third-party only, **no injected JavaScript** |
| Persistence | JSON in `%LOCALAPPDATA%\ArcX` (session, settings, history, bookmarks, archive). Web data in `%LOCALAPPDATA%\ArcX\WebView2` |
| Arc import | Spaces, pinned tabs and folders, Today tabs, favorites (from `StorableSidebar.json`), and Chromium bookmarks |
| Design | The macOS design tokens: spacing 4/8/12/16/20/24/32/40, radii 7/9/12/18, layered light/dark neutrals, short spring/ease-out motion (`Themes/Tokens.xaml`, `Themes/Motion.cs`) |

## Setup (short version)

Full beginner instructions are in [TESTING.md › Setup](TESTING.md#2-setup).

1. Install **Visual Studio 2022 Community** 17.8+ with the **WinUI application development**
   workload. On versions before 17.10, use **.NET desktop development** plus the optional
   **Windows App SDK C# Templates** component. Also install the **.NET 8 SDK**.
2. Clone the repository and switch to the `windows` branch:
   ```powershell
   git clone https://github.com/Vihaancoding/ArcX.git
   cd ArcX
   git checkout windows
   ```
3. Open `ArcX-Windows\ArcX.Windows.sln` and pick **Debug | x64** (**ARM64** on ARM PCs).
4. Make sure **ArcX.App** is the startup project and the launch profile is **ArcX (Unpackaged)**.
   Press **F5**.

The Windows SDK projection, the Windows App SDK and the WebView2 SDK all come from NuGet. The
WebView2 *runtime* ships with Windows 11 and current Windows 10. If it's missing, install the
free Evergreen runtime from https://developer.microsoft.com/microsoft-edge/webview2/.

Command line (inside `ArcX-Windows`):

```powershell
dotnet build ArcX.Windows.sln -c Debug -p:Platform=x64
.\src\ArcX.App\bin\x64\Debug\net8.0-windows10.0.19041.0\win-x64\ArcX.exe
dotnet test tests\ArcX.Core.Tests
```

## Keyboard shortcuts

| Action | Keys |
| --- | --- |
| New tab / open location / command bar | Ctrl+T / Ctrl+L / Ctrl+K |
| Close tab / reopen closed tab | Ctrl+W / Ctrl+Shift+T |
| Next / previous tab | Ctrl+Tab / Ctrl+Shift+Tab (also Ctrl+PgDn / Ctrl+PgUp) |
| Tab 1–9 | Ctrl+1…Ctrl+9 (Ctrl+9 = last) |
| Space 1–9 / next–previous / picker / new | Alt+1…Alt+9 / Ctrl+Alt+→ ← / Ctrl+Shift+P / Ctrl+Shift+N |
| Toggle sidebar | Ctrl+S |
| Pin / unpin, copy link | Ctrl+D, Ctrl+Shift+C |
| Find / next / previous | Ctrl+F / F3 or Ctrl+G / Shift+F3 or Ctrl+Shift+G |
| Zoom in / out / reset | Ctrl+= / Ctrl+- / Ctrl+0 |
| Back / forward / reload | Alt+← / Alt+→ (Ctrl+[ / Ctrl+]) / Ctrl+R or F5 |
| Split view | Ctrl+Shift+= |
| History / downloads / tab memory / settings | Ctrl+H (Ctrl+Y) / Ctrl+J / Ctrl+Alt+M / Ctrl+, |

## Architecture (MVVM)

```
ArcX-Windows/
  ArcX.Windows.sln
  src/ArcX.Core/          net8.0, no Windows dependencies (builds and tests on any OS)
    Models/               records, settings, palette/icons, search engines
    Services/             UrlParser, JsonStore, AppPaths, BlockList (+ bundled list),
                          SleepPolicy/ArchivePolicy, CommandSearch, Formatting
    Import/               ArcSidebarParser, ChromiumBookmarksParser, ArcLocator
  src/ArcX.App/           WinUI 3, unpackaged
    MainWindow            Mica, title bar, layout, web view placement, shortcuts
    Themes/               Tokens.xaml, Styles.xaml, Motion.cs
    ViewModels/           BrowserViewModel (central state), Space/Tab/CommandBar/Find/
                          Downloads/Memory/Settings view models
    Services/             WebContentService (environment + profiles), TabWebHost (one tab's
                          WebView2), TabSleepService, IBrowserShell
    Views/                SidebarView, CommandBarView, StartPageView, LibraryWindow,
                          MemoryWindow, SettingsDialog, SpaceEditorDialog, ArcImportDialog
  tests/ArcX.Core.Tests/  xUnit
  docs/sample-arc/        sample StorableSidebar.json for testing the importer
  packaging/              QUICKSTART.txt template and the launch smoke test for test-build ZIPs
  TESTING.md              setup, test checklist, known limitations, bug template
```

## Known limitations

The full list, including issues found in code review, is in [TESTING.md › Known limitations](TESTING.md#5-known-limitations-and-known-issues).

* **Zoom uses CSS zoom.** The WinUI 3 WebView2 control doesn't expose WebView2's zoom factor, so
  ArcX applies CSS `zoom` and re-applies it after each navigation. Ctrl+mouse wheel uses WebView2's
  native zoom.
* **Unloaded tabs lose back/forward history.** WebView2 can't save and restore a tab's session
  history. Suspended tabs keep everything.
* **Arc import doesn't bring passwords, cookies or history.** Chromium on Windows encrypts passwords
  and cookies (DPAPI and app-bound encryption), and ArcX doesn't try to decrypt them. History
  (SQLite) isn't read yet. The macOS importer's Keychain decryption is macOS-only. Arc for Windows'
  `StorableSidebar.json` is under
  `%LOCALAPPDATA%\Packages\TheBrowserCompany.Arc_*\LocalCache\Local\Arc` and uses the same layout as
  on macOS. The importer has only been tested with sample data.
* Single browser window. Window size isn't remembered. The touchpad swipe relies on horizontal
  scroll input. Shortcuts while a page has focus are untested on real hardware. The blocklist is
  small. Accessibility isn't complete.

## Roadmap

These are not started.

1. Arc **history** import with `Microsoft.Data.Sqlite` (MIT).
2. Back/forward history for unloaded tabs (persist and replay a small per-tab stack).
3. Password autosave per Space via WebView2's built-in password manager.
4. Peek / Little Arc: a floating window for links opened from other apps, and registering ArcX as a
   browser (per-user, no MSIX).
5. Fuzzy search across tabs and Spaces in the command bar.
6. Unpacked Chromium extensions (`CoreWebView2Profile.AddBrowserExtensionAsync`), for example uBlock Origin Lite.
7. A bigger, updatable host blocklist.
8. Accessibility pass (screen-reader names, high contrast, Narrator testing).
9. Optional MSIX packaging for distribution (self-signed, still free).
10. Automated UI tests (WinAppDriver / Appium) in CI.
11. Fixes for the known issues listed in TESTING.md (folder button without a selection, Clear Website
    Data without a loaded tab, empty favorites drop area, remembering window size).
