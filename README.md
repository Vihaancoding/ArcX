# Wren — an Arc-style browser for macOS (Swift · SwiftUI · WebKit)

A native macOS browser with Arc's layout (vertical sidebar, Spaces, pinned tabs, command bar,
split view). It uses stock `WKWebView` only, so it keeps WebKit's battery and memory behavior.

* macOS 15+, Apple Silicon, Xcode 16+
* No third-party packages, no paid Apple Developer account. It is signed with **Sign to Run Locally**.
* App Sandbox: network client, user-selected files (read/write), Downloads folder.

## Install

Wren is an early, experimental build, so expect bugs.

1. Download the latest `Wren-X.Y.Z.dmg` from [Releases](../../releases/latest).
2. Open it and drag **Wren** into **Applications**.
3. Open Wren. macOS blocks it the first time because Wren isn't notarized.
4. Go to **System Settings › Privacy & Security**, scroll down, click **Open Anyway** and confirm.

Needs macOS 15 or later on an Apple Silicon Mac. Wren checks GitHub for new versions and tells you when one is out.

## Run it

### Option A: XcodeGen (recommended)

```bash
brew install xcodegen          # free
cd Wren
xcodegen generate              # creates Wren.xcodeproj from project.yml
open Wren.xcodeproj
```

In Xcode, pick the **Wren** scheme and **My Mac**, then press **⌘R**.
Press **⌘U** to run the unit tests (`WrenTests/`), which check that custom tab icons survive
saving and loading the session, and the profile rules (first run, migration, isolation, deletion).

Signing is preset to *Sign to Run Locally* (`CODE_SIGN_IDENTITY = "-"`). If Xcode asks, open
**Target Wren › Signing & Capabilities** and either leave *Sign to Run Locally* selected or choose
your free *Personal Team* (Xcode › Settings › Accounts › add your Apple ID).

### Option B: plain Xcode (no XcodeGen)

1. Xcode › File › New › Project › **macOS › App**. Product Name `Wren`, Interface **SwiftUI**,
   Language **Swift**, and no tests or Core Data.
2. Delete the generated `ContentView.swift` and `WrenApp.swift`.
3. Drag the folders inside `Wren/` (`App`, `Models`, `State`, `Web`, `Views`, `Import`,
   `Support`) into the project navigator. Choose *Copy items if needed* and *Create groups*, with the Wren target checked.
4. Target › **General**: Minimum Deployments **macOS 15.0**.
5. Target › **Build Settings**: set *Swift Language Version* to **Swift 5**.
6. Target › **Signing & Capabilities** › App Sandbox: check **Outgoing Connections (Client)**,
   **User Selected File: Read/Write** and **Downloads Folder: Read/Write**. Set Signing Certificate
   to **Sign to Run Locally**, or use your Personal Team.
7. Target › **Build Phases › Link Binary With Libraries**: add `libsqlite3.tbd`.
8. Press **⌘R**.

## Installer (DMG)

Pushing a version tag such as `v1.0.2` builds `Wren-1.0.2.dmg` on GitHub and attaches it to a Release
(workflow *Wren DMG release*). The disk image opens to a drag-to-Applications window; its artwork and
icon positions live in `dmg/` (`background.html` is the source, `render-background.js` re-renders the PNGs,
`settings.py` sets the window layout). Wren is not notarized, so on first launch macOS asks you to allow it
under System Settings › Privacy & Security › Open Anyway.

## Updates

Wren looks for a newer release on GitHub Releases. It asks
`https://api.github.com/repos/Vihaancoding/Wren/releases/latest` for the latest published release
(drafts and pre-releases are ignored) and compares its tag with the running version.

* **When.** Automatically a few seconds after launch, at most once every 24 hours, and silently: you
  only see something when there is a newer version. **Wren › Check for Updates…** and **Check Now** in
  Settings › General › Updates check right away and always show the result.
* **Privacy.** Wren contacts GitHub (api.github.com) to look for a newer version. It sends no personal
  information: the request carries only `User-Agent: Wren` and an `Accept` header, no cookies and no
  identifiers. This is the one network request Wren makes on its own; everything else is a page you
  open, a feed you add or a feature you turn on. The full policy is in [docs/privacy.html](docs/privacy.html).
* **Turning it off.** Settings › General › Updates › *Check for updates automatically*. Manual checks
  still work.
* **What happens.** A small card in the corner says "Wren 1.0.2 is available" with the first lines of
  the release notes (as plain text) and *Download*, *Later* and *Skip This Version*. It waits while the
  Welcome Tour or the command bar is open. *Download* saves `Wren-X.Y.Z.dmg` to your Downloads folder
  (never overwriting a different file: it adds " (1)"), checks it against the release's `.sha256` file
  and deletes it if they don't match, then opens it so the usual drag-to-Applications window appears.
* **What it can't do.** Wren is ad-hoc signed and not notarized, so it can't install itself the way
  Sparkle-based apps do. Quit Wren, drag the new copy to Applications and replace the old one. macOS
  may then ask you to allow Wren again under System Settings › Privacy & Security › Open Anyway.

## Design: Apple × Arc

* **Design tokens.** `Support/DesignSystem.swift` holds the 4-pt spacing scale, the radius hierarchy
  (control 7, item 9, panel 12, floating 18), system-font type styles, the layered light/dark palette
  (no pure black) and short spring/ease-out motion curves.
* **Sidebar.** The whole interface: nav row, URL pill (the only address bar), a 2-column favorites
  grid, a named space header, and one tab list where pinned tabs sit above a thin divider and open
  tabs below it (with Tidy and Clear). Each space washes the sidebar in a soft gradient of its color.
  Hierarchy does the receding (quiet inactive rows, one clear selection); the column is never faded.
  Hidden, it slides out from the left edge with its toolbar, Archive and Spaces; the overlay stays
  open while a menu or the Library is showing.
  Sizes, icon sizes, radii and colors are tokens in `Support/DesignSystem.swift`.
* **Spaces.** Swipe with two fingers over the sidebar to switch spaces, or use ⌃1…9, ⌥⌘← / ⌥⌘→,
  ⌘⇧P, or the space bar. The sidebar follows your fingers. The active-space indicator slides between icons.
* **Profiles.** A profile holds its own cookies, logins, website storage, cache and history. Every
  Space uses one profile and several spaces can share one, so switching spaces switches the profile;
  there is no separate profile switcher. Pick a space's profile in the New Space dialog (or create a
  profile right there), or right-click a space › *Space Settings…* to rename, recolor, move it to
  another profile (its tabs reload signed in as that profile) or delete it. Settings › Profiles lists
  every profile with the spaces using it, and creates, renames and deletes profiles. A profile can't
  be deleted while a space uses it.
* **Favorites** belong to a space, like its pinned tabs: every space has its own grid, and
  switching spaces swaps it. Adding (Add to Favorites, or dropping a tab or link on the grid),
  removing and reordering only change the current space, even when spaces share a profile. A
  favorite keeps one tab (page, scroll position, back/forward) that has no row in the tab list and
  uses its space's profile. ⌘W unloads it; removing the favorite closes it. Sessions from before
  per-space favorites move the old shared list into the space that was selected, not into every space.
* **Drag and drop.** Reorder tabs. Drop a tab above the divider (or on it) to pin it, below to unpin it.
  Drop it on a space icon to move it to that space. Insertion points and targets are highlighted.
* **Custom tab icons.** Like Arc, any tab can show an emoji or an SF Symbol instead of its favicon.
  Right-click a tab (or use ⋯ › Change Icon…, or *Change Tab Icon…* in the command bar) to open a small
  picker: search about 60 curated symbols, tint them with the space colors, open the Character Viewer
  for an emoji, or reset to the website icon. The icon shows in the sidebar, favorites, command bar,
  split-view headers and the start page. It is saved with the session and kept when a tab is moved,
  pinned, duplicated, archived or reopened with ⇧⌘T.
* **Pinned tabs remember where they were pinned.** Like Arc, once a pinned tab navigates away from
  its pinned URL, the sidebar shows a "/" before its title and its icon turns into a back arrow on
  hover: click it (or ⌥⌘R, or *Back to Pinned URL* in the context menu) to go back. ⌘W on a pinned tab
  unloads it and resets it to its pinned URL. *Set Pinned URL to This Page* makes the current page the new home.
* **Zoom** uses Safari's steps (50%–300%) and is remembered per site, like Chrome: every tab on that
  site follows. A small capsule with − / + / Reset appears after each zoom change, and the address
  field shows the level when it isn't 100% (click it for the controls). Reset all sites in Settings › Privacy.
* **Print and save.** ⌘P prints (with preview, paper size and scaling), *Page Setup…*, *Export as PDF…*
  (paginated), *Save Page As…* (⇧⌘S, a `.webarchive` with images and styles) and *Reload From Origin* (⇧⌘R).
* **Extensions (macOS 15.4+).** Wren hosts web extensions with WebKit's own `WKWebExtension` engine, the
  one Safari uses. Add an unpacked folder with `manifest.json`, a `.zip`, a Chrome `.crx`, or an app that
  contains a Safari extension (Settings › Extensions, or the command bar). Content scripts, background
  service workers, toolbar popups, `tabs`, `storage` and messaging work; native messaging and
  Chrome-only APIs don't. Extensions open from the puzzle-piece button next to Back/Forward.
  Wren lists the permissions an extension asks for before adding it, and copies its files into its
  own container, so the original folder can be deleted.
* **Rename tabs.** Double-click a tab in the sidebar (or right-click › *Rename Tab…*, the ⋯ menu,
  Tabs › Rename Tab…, or the command bar) and type a name. Return saves, Escape cancels. The name
  stays when the page title changes, and is kept when the tab is pinned, moved, duplicated, archived
  or reopened. Clear the name, or choose *Use Page Title*, to go back to the page's title.
* **Today tabs** are archived after 12 hours of inactivity by default. Change this in Settings, or
  use the space header's "⋯" menu. Archived tabs can be restored from the sidebar's Archive row or Library button, History › Archived,
  or ⌘K › Show Archive.
* **Command bar (⌘T / ⌘L / ⌘K).** Results are grouped as Suggestions, Tabs, Spaces, Bookmarks,
  History and Commands, and it is fully keyboard-driven.
* **Start page.** A greeting, one search field, space chips, pinned destinations and recent sites.
* **Responsive.** The sidebar defaults to 264 pt; drag its right edge (or use Settings › Appearance)
  to make it 200–420 pt, capped at 40% of the window.
* **Auto-hiding sidebar.** Hide the sidebar (⌘S), or make the window narrower than 860 pt, and the
  page fills the window with no toolbar. Hover the left edge and the sidebar slides out with
  everything in it: sidebar toggle, back, forward, reload, extensions, the URL pill and your tabs.
  The traffic lights hide with it. The thin margin above the page still drags the window.
* **Peek.** ⇧-click a link, or right-click › *Open Link in Peek*, to open it in a floating card over
  the current page. Links from pinned and favorite tabs to other sites and sized sign-in popups ("Sign in with…")
  open there too, so `window.opener` keeps working. Click outside, press Esc or ⌘W to close it; press ⌘O
  or the expand button to keep it as a Today tab with its history. WebKit's *Open Link in New Window*
  is relabelled *Open Link in New Tab*, which is what it does.
* **Passwords.** When you sign in, a card offers to save (or update) the password in your login
  Keychain, with *Not Now* and *Never for This Website*. Two-step sign-ins (email first, password
  on the next page) are recognised. Focusing a sign-in field lists the saved accounts for that site;
  picking one fills the username and password. Settings › Passwords lists, searches, copies and
  deletes saved and imported passwords, and can turn the feature off.
* **Picture in Picture.** ⌥⌘P floats the page's main video. Leaving a tab whose video plays with
  sound moves it into Picture in Picture automatically; coming back puts it back in the page
  (Settings › General).
* **Welcome tour.** On a brand-new install Wren shows a small card in the corner of the window; it
  doesn't block the sidebar, the address pill or the page. *Start Browsing* (Return) closes it. *New to
  Wren* has you try two things for real (open the command bar, pin a tab), and each step moves on when
  you do it or skip it. *Coming from Arc or Dia* goes straight to *Import from Arc…* and *Import from Dia…*. Spaces and profiles, Peek
  and split view, and privacy are optional *More Tips*. Close it at any time with Esc or the close
  button. Installs that already had saved data are not shown it. Whether it was seen, the last step and
  how it ended stay in this Mac's preferences only. Replay it from Help › Welcome Tour or ⌘K › *Show
  Welcome Tour*.
* **Search engine.** Google is the default. DuckDuckGo, Bing and Ecosia can be chosen in Settings.
* **Private tabs (⇧⌘N).** File › New Private Tab, the command bar, or right-click a link › *Open Link in
  Private Tab*. Private tabs sit in their own indigo "Private" group at the bottom of the tab list, and
  the URL pill shows a *Private* badge. They share one in-memory `WKWebsiteDataStore.nonPersistent()`,
  never a profile's store, which is thrown away when the last private tab closes (or with *Close All*,
  or on quit). Nothing about them is written to disk: they are not in `session.json`, History, the
  Archive or ⇧⌘T, Screen Time doesn't record their sites, passwords are neither offered nor saved,
  no snapshots or favicons are kept, and they are never put to sleep or archived. A private page
  can't be added to Favorites, notes, the Reading Queue, Quick Capture or a saved session, and it is
  left out of the command bar's recent tabs (typing still finds it, marked *Private*). Extensions
  don't run in them; content blocking still does. They don't hide you: the sites you visit, your
  network provider and your employer or school can still see your visits. Files you download stay in
  your Downloads folder; they leave Wren's Downloads list when the private tabs close.
* **Summarise This Page (⌥⌘S).** Three short points in a panel beside the page, with *Copy*, *Save
  as Note* and *Regenerate*. By default it runs on this Mac with [Ollama](https://ollama.com)
  (`http://127.0.0.1:11434`, the first installed Llama model; run `ollama pull llama3.2` once), so
  nothing leaves your Mac. If you set the Ollama address to another computer, Settings warns you and
  the panel names that computer instead of "on this Mac". A summary that is still running can be
  cancelled, and it stops when you close the panel or switch tabs. The page is read once when you ask (its text, capped at 12,000 characters,
  title and address). Anthropic's API is used only if you turn it on in Settings › Summaries, choose
  it and save an API key (kept in your Keychain); then the page text is sent to Anthropic. The page
  text is marked as untrusted data in the prompt, the answer is shown as plain text, and summaries
  are cached in memory only (never for private tabs, never on disk).
* **Copy Citation (⌥⌘C).** Copies a citation of the current page in MLA 9, APA 7 or Harvard (Tools ›
  Copy Citation As, or the command bar); ⌥⌘C uses the last style, MLA 9 at first. Authors, dates, site
  name, title and the canonical address come from the page's citation, Dublin Core, Open Graph and
  JSON-LD tags, read once; tracking parameters are dropped. It pastes with italics in Pages, Word and
  Google Docs (plain text, RTF and HTML on one pasteboard item). When no author or date is found the
  confirmation says so: check those citations by hand.

Not possible in this build: dragging tabs into *another window*, because Wren is a single-window app.

## Keyboard shortcuts

| Action | Keys |
| --- | --- |
| New tab / command bar | ⌘T |
| Open location / command bar | ⌘L / ⌘K |
| Close tab / reopen closed tab | ⌘W / ⇧⌘T |
| Next / previous tab | ⌘⇧] / ⌘⇧[ (also ⌃⇥ / ⌃⇧⇥) |
| Tab 1–9 | ⌘1…⌘9 |
| Switch space (picker) / space 1–9 / next–previous | ⌘⇧P / ⌃1…⌃9 / ⌥⌘→ ⌥⌘← |
| Toggle sidebar (hover the left edge to peek) | ⌘S |
| Pin / unpin tab, copy link | ⌘D, ⇧⌘C |
| Find on page / next / previous | ⌘F / ⌘G / ⇧⌘G |
| Zoom in / out / actual size | ⌘= / ⌘- / ⌘0 |
| Print / save page as / reload from origin | ⌘P / ⇧⌘S / ⇧⌘R |
| Back to pinned URL | ⌥⌘R |
| Back / forward / reload / stop | ⌘[ / ⌘] / ⌘R / ⌘. |
| Split view | ⌃⇧= |
| Peek a link / keep Peek as tab / close Peek | ⇧-click / ⌘O / Esc |
| Picture in Picture | ⌥⌘P |
| History, bookmarks and archive | ⌘Y |
| Tab memory debug view | ⌥⌘M |
| New private tab | ⇧⌘N |
| Summarise this page | ⌥⌘S |
| Copy citation (last style) | ⌥⌘C |
| Quick Capture | ⌥⌘N |

## Architecture (MVVM)

```
Wren/
  App/        WrenApp (scenes), BrowserCommands (menus & shortcuts)
  Models/     Space, BrowserTab ("Tab"), Codable records
  State/      BrowserState (view model, + Summary, Citation, Workspace extensions), TabSleepManager
  Web/        WebViewRepresentable (+ WebViewController: WKNavigationDelegate, WKUIDelegate),
              BrowserWebView (link context menu), DownloadManager (WKDownloadDelegate),
              ContentBlocker (WKContentRuleList), PasswordManager (save + autofill),
              ExtensionManager (WKWebExtensionController + tab/window adapters)
  Views/      Sidebar, CommandBar, MainContent (split view, find bar), Peek, PasswordPrompt, Settings,
              History, MemoryDebug, ArcImport, DiaImport, SummaryPanel, SpaceSwitcher (+ downloads popover)
  Import/     ArcImporter, DiaImporter, ChromiumProfileData (shared Chromium reading), ArcSidebarParser,
              SQLite wrapper, ChromiumDecryptor, KeychainStore
  Support/    Persistence, URL parsing, favicons, colors, visual effect, memory stats,
              PageSummary (providers, prompt, parser, cache), Citation (formatters, pasteboard),
              UpdateChecker (release check, version compare, checksum), UpdateController
```

The tab model is `BrowserTab` and not `Tab`, because SwiftUI on macOS 15 already has a `Tab` type.

Data is stored in `~/Library/Containers/local.wren.browser/Data/Library/Application Support/Wren/`
(`session.json` with profiles and spaces, each space with its tabs and favorites, `history.json`, `bookmarks.json`, `archive.json`, `extensions.json`,
and the extensions' files in `Extensions/`). Each
Profile has its own persistent `WKWebsiteDataStore(forIdentifier:)`, keyed by the profile's id, and
every tab's web view uses its space's profile store. Sessions from before profiles turn each space
into a profile of its own that keeps the space's old data store, so nobody is signed out.

## How WebKit's advantages are kept

* **Stock WKWebView only.** No private API and no Chromium flags. Apart from the password script
  below, the only JavaScript Wren runs is one-off `evaluateJavaScript` calls. These run on events (read
  the favicon link after load, read/restore scroll position, check or toggle Picture in Picture,
  read the page's text or citation tags when you ask for a summary or a citation).
  Nothing polls. (Extensions you add run their own content scripts through WebKit's extension
  engine; with none installed, nothing is injected.)
* **Password script.** Saving and autofill use one small user script in its own `WKContentWorld`
  ("WrenPasswords"). Pages can't see its variables or message handler. It only listens for focus,
  submit, click and Enter events, and draws the account list in a closed shadow root that accepts
  only real clicks. The site is taken from WebKit's `WKFrameInfo.securityOrigin`, not from the page,
  so a frame only gets its own site's passwords, and https passwords are never offered to http
  pages. Settings › Passwords turns it off, and then nothing is injected.
* **Tab sleeping.** `TabSleepManager` destroys the `WKWebView` of background tabs after N minutes
  (default 10, set in Settings › General). This frees the tab's WebContent process. A sleeping
  tab keeps its URL, title, favicon, scroll position, WebKit `interactionState` (back/forward list)
  and a JPEG-compressed snapshot. The view is recreated when you select the tab. Tabs that are playing
  media, in Picture in Picture, fullscreen, using the camera or microphone, or downloading are never put to sleep.
* **No hidden work.** The sleep timer runs every 15–60 s with 50% tolerance, and only while an
  Wren window is visible. It is removed when the app is hidden or occluded, and a catch-up check runs
  when a window becomes visible again. The progress bar animates only while a page is loading. The memory
  view refreshes only when you ask.
* **No preview web views.** Command bar suggestions come from in-memory tabs, bookmarks and history.
  Favicons are loaded with `URLSession`.
* **Native media.** AirPlay is allowed, and element fullscreen is on. Picture in Picture uses WebKit's own
  video controls.
* **Content blocking** uses a compiled `WKContentRuleList` (about 80 ad and tracker domains plus a few
  ad-slot CSS hiding rules). You can turn it off in Settings › Privacy.

To check that sleeping works: open the **Tab Memory** window (⌥⌘M), set sleep to 1 minute and
switch away from a few tabs. Then press *Run Sleep Check Now*, or wait. In Activity Monitor, the
"Web Content" processes go away as tabs fall asleep.

## Importing from Arc (File › Import from Arc…)

1. **Choose Arc Folder…** opens an `NSOpenPanel` at `~/Library/Application Support/Arc`.
   Wren reads only inside the folder you grant (security-scoped access), and assumes no sandbox exemptions.
2. **Import** reads:
   * `StorableSidebar.json`: spaces (name, color, emoji/icon), pinned tabs, folders (shown as
     collapsible groups under Pinned), favorites (the grid at the top of the sidebar) and open tabs.
     Arc keeps one favorites list per profile, so they go to the first imported space only.
     Parsing is defensive: unknown fields and item kinds are counted as *skipped* and never fail the import.
     Spaces with the same name are merged and duplicate URLs are skipped.
   * `User Data/<profile>/Bookmarks`: bookmarks, shown in the History & Bookmarks window and the command bar.
   * `User Data/<profile>/History`: copied to a temp folder first, because Arc locks it while running,
     then read with the system SQLite3 library. The newest 10,000 entries are imported.
3. **Optional and sensitive: Passwords & Cookies.** This is behind a confirmation screen that explains the
   risk. It reads the "Arc Safe Storage" Keychain item, and macOS asks you to allow that. It derives the
   key with PBKDF2-SHA1 (salt `saltysalt`, 1003 rounds) and decrypts Chromium's `v10` AES-128-CBC values.
   Passwords go only into your login Keychain, where autofill finds them. Cookies go only into the matching profile's
   `WKHTTPCookieStore` (Arc's Default profile maps to the first Wren profile; other Arc profiles
   become Wren profiles of their own when their spaces are imported). Nothing decrypted is logged or written anywhere else.
   **Safer alternative:** export passwords from Arc as CSV and use **Import Passwords CSV…**, then delete the CSV.
4. A summary lists what was imported, what was skipped, and any errors.

### What can't be imported from Arc

* **Extensions.** Arc doesn't export them. Add each one again in Settings › Extensions (see below).
* **Boosts.** These are Arc-specific page modifications. Re-creating them would mean injecting user
  scripts, which Wren deliberately avoids.
* **Easels and Notes.** These are Arc-only formats.
* **Split-view layouts.** The tabs are imported individually.
* Little Arc, Air Traffic Control and Arc Max features.
* **Keychain access from the sandbox.** If macOS refuses access to "Arc Safe Storage" for a
  sandboxed, locally signed app, the importer reports this clearly. Use the CSV route instead.

## Importing from Dia (File › Import from Dia…)

Dia (from The Browser Company) is built on Chromium, so Wren reads the same standard Chromium files
as for Arc, with the same code (`Import/ChromiumProfileData.swift`).

1. **Choose Dia Folder…** opens an `NSOpenPanel` at `~/Library/Application Support/Dia`. That location
   is where Dia is expected to keep its data but isn't verified for every Dia version, so the panel
   says so: pick the folder that contains `User Data` if it's elsewhere. Wren reads only inside the folder
   you grant (security-scoped access). If Dia has several profiles (`Default`, `Profile 1`, …), each one
   is listed by its name from `Preferences` and you choose which to import.
2. **Import** reads, for each chosen profile, `User Data/<profile>/Bookmarks` and
   `User Data/<profile>/History` (copied to a temp folder first, newest 10,000 entries). Both go into the
   profile of the Space you are in.
3. **Optional and sensitive: Passwords & Cookies**, behind the same confirmation screen as Arc. It reads
   the "Dia Safe Storage" Keychain item (macOS asks you), uses the same PBKDF2-SHA1 / AES-128-CBC `v10`
   decryption, saves passwords only to your login Keychain and cookies only to the current Space's
   profile. If macOS refuses Keychain access to the sandboxed app, the summary says so; use **Import
   Passwords CSV…** with a CSV exported from Dia instead, then delete the CSV.

### What can't be imported from Dia

* **Spaces and open tabs.** Dia keeps them in Chromium's binary session files, which have no documented
  format, so Wren doesn't read them. The summary lists this as skipped.
* **Extensions.** Add each one again in Settings › Extensions.
* **Dia's assistant, Skills and chat history.** Dia-only features with no Wren equivalent.

## Known limitations

* There is no public API for per-`WKWebView` memory use. The debug view shows the app process footprint,
  which tabs are awake or asleep, and snapshot sizes. Use Activity Monitor for the WebContent processes.
* Picture in Picture is detected before sleeping by a one-off DOM check (`webkitPresentationMode`).
  A tab whose video is *playing* is never slept, whether or not it is in PiP.
* ⌥⌘P and automatic Picture in Picture look at videos in the page itself, not inside cross-origin
  iframes (for example an embedded YouTube player). Use the player's own PiP button there.
* Password saving is heuristic: it reacts to form submits, submit-button clicks and Enter in a
  password field. Sign-ins that do none of these won't be offered for saving. WebKit has no public
  API for the system's own password AutoFill (Safari/iCloud Keychain) in third-party browsers.

## Screen Time, limits and Focus

All of this runs inside Wren and stays on your Mac. Nothing is sent anywhere.

- **Screen Time** (Settings › Screen Time) counts time on web pages while Wren is the active app, a window is visible, the Mac is awake and you used the keyboard or pointer in the last five minutes. Background tabs are not counted; each moment belongs to one site, so split view and Peek never double count. Days run midnight to midnight in your Mac's time zone (time across midnight is split between the two days), and 90 days are kept in `screentime.json`. Time stops counting when the Mac or its displays go to sleep, and no single update adds more than a minute, so a missed sleep notice can't credit a whole night.
- **Limits** (same pane): an optional daily limit and per-site limits (a site covers its subdomains). Wren warns in the sidebar when about a fifth of a limit (at most 10 minutes) is left. At the limit the page is replaced by a calm interruption screen with *Close Tab*, *Continue for 15 Minutes* and *Change Limits…*; limits can be paused or turned off in Settings. Accuracy: time is credited every 30 seconds and on every tab or focus change, so a limit can overrun by up to about 30 seconds.
- **Focus** (command bar: *Start Focus…*, the site-controls menu, or Settings › Focus): optional 25/50 minute timer or until you stop it, a list of sites to avoid, and an option to hold back website notifications. A blocked site shows the interruption screen with *Allow for 10 Minutes* and *End Focus*. It only affects Wren; it does not turn on macOS Focus. It applies to every Space and Profile, survives a restart, and a timed session ends by itself at its end date. Focus has no timer of its own and shares Screen Time's clock; a page behind an interruption screen is not counted.
- **Archive** is the one recovery list of closed tabs: tabs you close, archive, tidy, clear, or leave unused are kept with their Space, reason and time (Library › Archive). It is separate from History (a record of visits). Favorites are bookmarks, not tabs, and never appear in it.

See `docs/PERMISSIONS.md` for website permissions.

## License

Wren is open source under the [MIT License](LICENSE). The app icon is not covered by the licence.
