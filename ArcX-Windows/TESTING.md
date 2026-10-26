# Testing ArcX for Windows

This guide is for someone who has never worked on ArcX before. It explains how to get the app
running, either by **downloading a ready-to-run test build** (easiest, section 0) or by building
from source in Visual Studio (sections 1–2). It then gives a checklist covering every feature in
the current build.

**What ArcX is:** a web browser in the style of Arc. It has a vertical sidebar of tabs, *Spaces*
(separate groups of tabs, each with its own logins and cookies), pinned tabs, favorites, a
Spotlight-style command bar and automatic tab sleeping. It is written in C# with WinUI 3 and uses
Microsoft Edge WebView2 to show web pages.

**Status:** the app compiles in GitHub Actions CI for x64 and ARM64, and its core logic unit tests pass
there. Every test-build ZIP is also launch-tested automatically on a real Windows runner of the same
architecture: the ZIP is extracted, `ArcX.exe` opens its window, WebView2 starts and a page loads.
**Nobody has used the app interactively yet**, so beyond that check your test pass is the first real
one. Expect bugs, and please report them with the template at the end.

---

## 0. Easiest: download a ready-to-run test build

You don't need Visual Studio, .NET or the source code for this. Each test build is a ZIP that
contains the complete app (self-contained: .NET 8 and the Windows App SDK are inside).

**You need:**

* Windows 11, or Windows 10 version 1809 or newer.
* The **Microsoft Edge WebView2 Runtime**. It's already part of Windows 11 and up-to-date
  Windows 10. If ArcX says *"WebView2 couldn't start"*, install the free *Evergreen Bootstrapper*
  from https://developer.microsoft.com/microsoft-edge/webview2/ and start ArcX again.
* About 300 MB of free disk space.

**Steps:**

1. Find out which ZIP you need: open **Settings › System › About** and look at *System type*.
   * "x64-based processor" (Intel/AMD): **`ArcX-Windows-x64.zip`**
   * "ARM-based processor" (Snapdragon): **`ArcX-Windows-ARM64.zip`**
2. Download it from the repository's **Releases** page:
   https://github.com/Vihaancoding/ArcX/releases. The repository is **private**, so sign in to
   GitHub with an account that has been given access first; otherwise the page shows "404". Open the newest release named
   *"ArcX for Windows test build (…)"* and click the ZIP under **Assets**.
   *Alternative:* the same ZIPs are attached to every run of the **ArcX Windows test build**
   workflow under https://github.com/Vihaancoding/ArcX/actions (scroll to *Artifacts*; you must be
   signed in to GitHub, and the download is a ZIP that contains the ZIP).
3. **Unblock it** (optional but avoids extra warnings): right-click the downloaded ZIP ›
   **Properties**. If there is an **Unblock** checkbox at the bottom, tick it › **OK**.
4. **Extract it:** right-click the ZIP › **Extract All…** › pick a folder (for example your
   Desktop) › **Extract**. Don't run ArcX from inside the ZIP.
5. Open the extracted folder **`ArcX-Windows-x64`** (or `ArcX-Windows-ARM64`) and double-click
   **`ArcX.exe`** (purple ArcX icon).
6. The first time, Windows may say **"Windows protected your PC"** because the test build isn't
   code-signed. Click **More info** › **Run anyway**.
7. ArcX opens. Continue with the checklist in **section 4**. You can skip sections 1–2.

The folder also contains **`QUICKSTART.txt`**, a short version of these steps that includes the
exact commit the build came from, which you need for bug reports. To remove ArcX, close it and
delete the folder. Your ArcX data lives separately in `%LOCALAPPDATA%\ArcX` (see *Where ArcX stores
data* in section 2).

---

## 1. Requirements (building from source)

| What | Details |
| --- | --- |
| **Windows** | Windows 11 (any edition) is recommended. Windows 10 version 1809 (build 17763) or later also works. To check, press **Win+R**, type `winver`, and press Enter. |
| **PC architecture** | x64 (Intel/AMD) or ARM64 (Snapdragon / Windows on ARM). To check, open **Settings › System › About** and look at *System type*. |
| **Visual Studio 2022** | **Community edition** (free), version **17.8 or newer**: https://visualstudio.microsoft.com/vs/community/ |
| **Visual Studio workload** | **WinUI application development**. On Visual Studio versions older than 17.10 it isn't available, so choose **.NET desktop development** and tick the optional component **Windows App SDK C# Templates**. |
| **.NET 8** | The **.NET 8 SDK** (free): https://dotnet.microsoft.com/download/dotnet/8.0. Recent Visual Studio versions may install only .NET 9/10, so install .NET 8 separately to be safe. The app targets .NET 8, and running it needs the .NET 8 runtime, which comes with the SDK. |
| **Windows SDK / WinUI** | **Nothing extra to install.** The Windows SDK projection, the Windows App SDK 1.8 (WinUI 3) and the WebView2 SDK come from NuGet when you build. The Windows App SDK runtime is copied next to `ArcX.exe` (self-contained), so you don't install the "Windows App Runtime" either. |
| **WebView2 Runtime** | Pre-installed on Windows 11 and on up-to-date Windows 10. If ArcX shows *"WebView2 couldn't start"*, install the **Evergreen Bootstrapper** from https://developer.microsoft.com/microsoft-edge/webview2/ and restart ArcX. |
| **Git** | Optional. Visual Studio can clone without it. Command-line Git: https://git-scm.com/download/win |
| **Not needed** | No Developer Mode, no signing certificate, no Microsoft account, no paid software. The app is *unpackaged* (no MSIX). |
| **Optional hardware** | A **precision touchpad** (most laptops from 2018 on) for the swipe test. Something that plays audio (YouTube) for the sleep tests. |

### Installing the Visual Studio workload

1. Run the Visual Studio Installer (Start menu › *Visual Studio Installer*). If Visual Studio isn't
   installed yet, the download from the link above starts it.
2. On **Visual Studio Community 2022**, click **Modify** (or **Install** on a fresh install).
3. On the **Workloads** tab, tick **WinUI application development** (in the *Desktop & Mobile*
   group). On older versions, tick **.NET desktop development**, then in the right-hand panel under
   *Optional*, tick **Windows App SDK C# Templates**.
4. Click **Modify/Install** and wait for it to finish.

### x64 or ARM64?

* **Intel or AMD PC:** use **x64** everywhere in this guide.
* **ARM PC (Snapdragon):** use **ARM64** wherever this guide says x64. An x64 build also runs on ARM
  under emulation, but ARM64 is native and is the one to test.

---

## 2. Setup

### Step 1: Clone the repository

**Option A: inside Visual Studio (no Git knowledge needed)**

1. Start **Visual Studio 2022**. On the start window, click **Clone a repository**.
2. **Repository location:** `https://github.com/Vihaancoding/ArcX.git`
3. **Path:** keep the suggestion, or choose a short folder such as `C:\src\ArcX`.
4. Click **Clone**. When it finishes, Visual Studio opens the folder. Go to Step 2.

**Option B: command line**

```powershell
git clone https://github.com/Vihaancoding/ArcX.git C:\src\ArcX
cd C:\src\ArcX
```

### Step 2: Switch to the `windows` branch

The Windows app exists only on the `windows` branch. The default branch (`main`) contains just the
macOS app.

* **Visual Studio:** in the bottom-right corner of the window, click the branch name (it says
  `main`). Choose **origin/windows** under *Remote branches*. Visual Studio creates a local
  `windows` branch and switches to it. Or use the menu **Git › Manage Branches**, then right-click
  `remotes/origin/windows` › **Checkout**.
* **Command line:**
  ```powershell
  git checkout windows
  ```

To check: the folder `ArcX-Windows` now exists inside the clone, and it contains `ArcX.Windows.sln`.

### Step 3: Open `ArcX.Windows.sln`

1. In Visual Studio, use **File › Open › Project/Solution…** (Ctrl+Shift+O).
2. Browse to `C:\src\ArcX\ArcX-Windows\` and open **`ArcX.Windows.sln`**.
3. On the right, **Solution Explorer** shows three projects: **ArcX.App**, **ArcX.Core** and
   **ArcX.Core.Tests**. If Solution Explorer isn't visible, open it with **View › Solution Explorer**.
4. Visual Studio restores NuGet packages automatically, which takes a minute the first time. You
   can watch progress in the status bar at the bottom.

### Step 4: Select `Debug | x64`

In the toolbar under the menu bar there are two drop-downs next to each other:

1. The first (configuration) must say **Debug**.
2. The second (platform) must say **x64**. On an ARM PC choose **ARM64**. Don't choose *Any CPU*:
   the solution doesn't offer it, because WinUI apps need a real platform.

### Step 5: Select `ArcX (Unpackaged)`

1. In Solution Explorer, **ArcX.App** must be shown in **bold**, which marks the startup project.
   If it isn't, right-click **ArcX.App** › **Set as Startup Project**.
2. The green ▶ button in the toolbar must say **ArcX (Unpackaged)**. If it says something else,
   click the small arrow next to it and choose **ArcX (Unpackaged)**.

### Step 6: Build

* Menu **Build › Build Solution** (Ctrl+Shift+B).
* The **Output** window (View › Output) should end with `Build: 3 succeeded, 0 failed`.
* If the build fails, keep the full Output text for your bug report.

### Step 7: Run with F5

* Press **F5** (or click the green ▶ **ArcX (Unpackaged)** button). F5 runs with the debugger;
  **Ctrl+F5** runs without it, which is faster and closer to real use.
* The ArcX window opens. The first launch can take a few seconds while WebView2 starts.
* To stop, close the ArcX window, or use **Debug › Stop Debugging** (Shift+F5).

**Run without Visual Studio (optional):** after building, the app is in
`ArcX-Windows\src\ArcX.App\bin\x64\Debug\net8.0-windows10.0.19041.0\win-x64\ArcX.exe` (replace
`x64` with `ARM64` for ARM builds). The same folder can also be built from a terminal with
`dotnet build ArcX.Windows.sln -c Debug -p:Platform=x64` inside `ArcX-Windows`.

### Where ArcX stores data (and how to start fresh)

Everything is in **`%LOCALAPPDATA%\ArcX`**. Paste that into the Explorer address bar to open it.

| File / folder | Contents |
| --- | --- |
| `session.json` | Spaces, tabs, favorites, sidebar state |
| `settings.json` | Settings |
| `history.json`, `bookmarks.json`, `archive.json` | History, bookmarks, archived Today tabs |
| `WebView2\` | Web data (cookies, cache, local storage), one profile per Space |
| `errors.log` | Unexpected UI errors (attach to bug reports) |

**Clean start:** close ArcX, then delete the whole `%LOCALAPPDATA%\ArcX` folder. Do this before the
"first launch" tests and whenever a test says *clean profile*.

### Run the unit tests (optional)

**Test › Run All Tests** in Visual Studio (or `dotnet test tests\ArcX.Core.Tests` in `ArcX-Windows`).
34 tests should pass. They cover URL parsing, sleep and archive rules, ad blocking rules, command bar
results, saving and loading, and the Arc importer. They don't test the UI.

---

## 3. A quick tour (read once before testing)

```
┌──────────────────────────┬──────────────────────────────────────────────┐
│ ☰  ←  →  ⟳               │            page title            —  ▢  ✕     │  ← title bar (drag to move)
│ [ 🔒 example.com     ]   │                                              │  ← address pill
│ [fav][fav][fav]          │                                              │  ← favorites grid
│ Personal                 │                                              │  ← current Space name
│ PINNED            [📁+]   │            web page / start page             │
│   pinned tab             │                                              │
│ ──────────────           │                                              │
│ + New Tab                │                                              │
│ TODAY           Clear    │                                              │
│   tab                    │                                              │
│ [≡]   (● ○ ○)      [+]   │                                              │  ← space bar
└──────────────────────────┴──────────────────────────────────────────────┘
```

* **☰** toggles the sidebar. **← → ⟳** are back, forward and reload (⟳ turns into ✕ while loading).
* **Address pill:** shows the current site. Clicking it opens the command bar with the URL.
* **Pinned:** tabs you keep. **Today:** temporary tabs, archived after 12 h unused.
* **Space bar** (bottom): **[≡]** is the *Library* menu (History, Downloads, Tab Memory, Import from
  Arc…, Settings). The dots are your Spaces, with a highlight behind the current one. **[+]** creates a Space.
* **Right-click** almost anything (tabs, folders, favorites, Space icons) for more actions.

---

## 4. Test checklist

How to use it: work through the sections in order, because later ones build on earlier ones. Mark
each test **Pass** or **Fail** and add notes, especially for anything that looks wrong even when
the expected result happened. *Clean profile* means delete `%LOCALAPPDATA%\ArcX` first. Report each
failure with the template in section 6.

Suggested test sites: `https://example.com`, `https://wikipedia.org`, `https://github.com`,
`https://www.youtube.com`, `https://news.ycombinator.com`, `https://www.bbc.com`.

### 4.1 Launch and startup

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| L1 | Clean profile. Start ArcX (double-click `ArcX.exe` in the test build, or F5 in Visual Studio). | The window opens in about 5 s or less. Sidebar on the left, a Space named **Personal**, the start page on the right showing *Good morning/afternoon/evening/night* and a search box. No error dialog. | ☐ Pass ☐ Fail | |
| L2 | Look at the window background on Windows 11. | Translucent **Mica** effect (desktop colors faintly visible behind the sidebar). On Windows 10: acrylic blur, or a solid gray. | ☐ Pass ☐ Fail | |
| L3 | Check `%LOCALAPPDATA%\ArcX` after the first launch. | The folder exists. `WebView2\` appears once a page has been opened. | ☐ Pass ☐ Fail | |
| L4 | Open 2–3 sites (Section 4.3), close ArcX, start it again. | The same Space, tabs and selected tab come back. The selected tab reloads, and other tabs load when clicked. | ☐ Pass ☐ Fail | |
| L5 | Settings (Library › Settings) › *Appearance* › Dark. Then Light. Then *Use system setting*. | The whole UI switches theme at once. Text stays readable, and the caption buttons (— ▢ ✕) change color too. | ☐ Pass ☐ Fail | |
| L6 | (Only if possible) Test on a PC without the WebView2 runtime, or describe the result if you can't. | ArcX shows *"WebView2 couldn't start"* with a download link instead of crashing. | ☐ Pass ☐ Fail ☐ N/A | |

### 4.2 Window management

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| W1 | Drag the window by the empty top strip (to the right of ← → ⟳). | The window moves. The ☰ ← → ⟳ buttons still respond to clicks and don't start a drag. | ☐ Pass ☐ Fail | |
| W2 | Use minimize, maximize/restore and close (top-right). Double-click the top strip. | Standard Windows behavior. Double-click maximizes and restores. | ☐ Pass ☐ Fail | |
| W3 | Resize the window from wide (over 1200 px) to medium (about 1000 px). | The sidebar narrows a little (264 → 236 px). The content resizes smoothly. | ☐ Pass ☐ Fail | |
| W4 | Make the window narrower than about 860 px. | The sidebar hides. Moving the mouse to the far-left edge slides it in as a floating panel. Moving away hides it again. | ☐ Pass ☐ Fail | |
| W5 | At a normal width, press **Ctrl+S** (or click ☰). Hover the left edge, then press Ctrl+S again. | The sidebar hides. Hovering the left edge shows the floating panel. Ctrl+S docks the sidebar again. | ☐ Pass ☐ Fail | |
| W6 | Snap the window (Win+← / Win+→, or hover the maximize button for Snap layouts on Windows 11). | Snapping works and the layout adapts. | ☐ Pass ☐ Fail | |
| W7 | Play a YouTube video and click its full-screen button. Press Esc. | The window goes full screen with no sidebar and no title strip. Esc returns to the normal layout. | ☐ Pass ☐ Fail | |
| W8 | Move the window to a second monitor with a different scaling (if available). | Everything stays sharp, and the drag strip still works. | ☐ Pass ☐ Fail ☐ N/A | |

### 4.3 Tabs: creating, switching, closing

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| T1 | Press **Ctrl+T**, type `example.com`, press Enter. | A new tab appears at the **top of Today** and is selected. Example Domain loads. Its favicon and title show in the sidebar. | ☐ Pass ☐ Fail | |
| T2 | Click **+ New Tab** in the sidebar, type `wikipedia.org`, press Enter. | Same as T1. Two Today tabs now. | ☐ Pass ☐ Fail | |
| T3 | Click each tab in the sidebar. | The clicked tab is highlighted with a raised "card" and its page shows instantly. Background pages keep their state (scroll position, typed text). | ☐ Pass ☐ Fail | |
| T4 | Hover a Today tab and click the small **✕** on its right. | The tab closes. If it was selected, the next tab is selected. | ☐ Pass ☐ Fail | |
| T5 | Select a tab and press **Ctrl+W**. | It closes. With no tabs left, the start page shows. | ☐ Pass ☐ Fail | |
| T6 | Close 3 tabs, then press **Ctrl+Shift+T** three times. | The tabs come back in reverse order, at their old positions. | ☐ Pass ☐ Fail | |
| T7 | With 4+ tabs, use **Ctrl+Tab**, **Ctrl+Shift+Tab**, **Ctrl+PgDn**, **Ctrl+PgUp**. | The selection moves down and up through the tabs, wrapping around (pinned tabs first, then Today). | ☐ Pass ☐ Fail | |
| T8 | Press **Ctrl+1**, **Ctrl+2**, **Ctrl+9**. | Selects the 1st and 2nd tab, and the **last** tab. | ☐ Pass ☐ Fail | |
| T9 | On a page, Ctrl+click or middle-click a link, or click a link that opens a new window (`target=_blank`). | It opens as a new Today tab in the **same Space** and gets selected. No separate browser window appears. | ☐ Pass ☐ Fail | |
| T10 | Right-click a tab › **Duplicate**. | A copy of the tab opens at the top of Today. | ☐ Pass ☐ Fail | |
| T11 | Right-click a tab › **Copy Link**. Paste into Notepad. | The URL is pasted. A small *"Link copied"* toast appears in ArcX. | ☐ Pass ☐ Fail | |
| T12 | Click **Clear** next to TODAY. Then Ctrl+Shift+T. | All Today tabs close and pinned tabs stay. Reopen brings back the most recently cleared tab. | ☐ Pass ☐ Fail | |
| T13 | On a page with a "close window" button (or run `window.close()` in DevTools, F12), trigger window.close. | The tab closes. | ☐ Pass ☐ Fail | |

### 4.4 Drag and drop / reordering

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| D1 | Drag a Today tab up or down within Today. | A colored insertion line shows where it will land. After dropping, the tab is there. The order survives a restart. | ☐ Pass ☐ Fail | |
| D2 | Drag a Today tab onto the **PINNED** header or into the Pinned list. | The drag caption says *Pin*. After dropping, the tab moves into Pinned. | ☐ Pass ☐ Fail | |
| D3 | Drag a pinned tab into the Today list or onto the **TODAY** header. | The caption says *Unpin*. The tab moves to Today (to the top when dropped on the header). | ☐ Pass ☐ Fail | |
| D4 | Drag a pinned tab within Pinned. | It reorders, with the insertion line shown. | ☐ Pass ☐ Fail | |
| D5 | Drag a tab onto the **favorites grid**. With no favorites yet, the drop area is a very thin strip just under the address pill (see known issue KI-18). | The caption says *Add to Favorites*. A favorite tile appears. | ☐ Pass ☐ Fail | |
| D6 | Create a 2nd Space (Section 4.8). Drag a tab onto that Space's icon in the space bar. | The caption says *Move to <Space name>*. The tab disappears from this Space and appears in the other one (Today at the top, or Pinned if it was pinned). It reloads there, because the other Space has separate cookies. | ☐ Pass ☐ Fail | |
| D7 | Drag a link or URL from another app (for example a link from Edge, or selected URL text from Notepad) into the Today list. | The caption says *Open in new tab*. A new tab opens with that URL. | ☐ Pass ☐ Fail | |
| D8 | Drag a tab out of ArcX onto the desktop or into another app's text field. | The other app receives the URL (desktop: a link file; text field: the URL text), if that app accepts it. | ☐ Pass ☐ Fail | |
| D9 | Start a drag and press Esc, or drop on an invalid place. | Nothing changes, and the insertion line disappears. | ☐ Pass ☐ Fail | |

### 4.5 Pinned tabs

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| P1 | Select a Today tab, press **Ctrl+D**. | It moves to the end of Pinned. | ☐ Pass ☐ Fail | |
| P2 | Select a pinned tab, press **Ctrl+D**. | It moves to the top of Today (unpinned). | ☐ Pass ☐ Fail | |
| P3 | Right-click a tab › **Pin** / **Unpin**. | Same as P1/P2. | ☐ Pass ☐ Fail | |
| P4 | Hover a pinned tab and click its **–** button (tooltip *Unload*), or press Ctrl+W on it. | The tab **stays pinned** but unloads (dimmed). Clicking it loads the page again. | ☐ Pass ☐ Fail | |
| P5 | Restart ArcX. | Pinned tabs and their order are kept. | ☐ Pass ☐ Fail | |

### 4.6 Favorites

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| F1 | Right-click a tab › **Add to Favorites** (also: Ctrl+K › *Add to Favorites*). | A tile appears in the grid under the address pill, with the site icon or its first letter. Adding the same URL twice does nothing. | ☐ Pass ☐ Fail | |
| F2 | Click a favorite tile. | If a tab with that URL is open in the current Space it is selected; otherwise a new tab opens. | ☐ Pass ☐ Fail | |
| F3 | Right-click a tile: **Open**, **Open in New Tab**, **Copy Link**, **Remove from Favorites**. | Each does what it says. | ☐ Pass ☐ Fail | |
| F4 | Switch Spaces. | Favorites are the **same in every Space** (global, like Arc). | ☐ Pass ☐ Fail | |
| F5 | Hover a tile. | A tooltip shows the page title. | ☐ Pass ☐ Fail | |

### 4.7 Folders (inside Pinned)

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| FO1 | Select a tab, then click the **folder+** button at the right of the PINNED header and enter `Work`. | A *Work* folder appears in Pinned containing the selected tab (pinned if it wasn't). With no tab selected the button does nothing (KI-4). | ☐ Pass ☐ Fail | |
| FO2 | Right-click another pinned tab › **Move to Folder › Work**. Also try **Move to Folder › New Folder…** | The tab moves into the folder and is indented under it. | ☐ Pass ☐ Fail | |
| FO3 | Click the folder row. | It collapses (▸, closed folder icon) and expands (▾). The state survives a restart. The number on the right is the tab count. | ☐ Pass ☐ Fail | |
| FO4 | Drag a tab onto the **middle** of a folder row. | The caption says *Add to Work*, and the tab goes into the folder. | ☐ Pass ☐ Fail | |
| FO5 | Drag a tab between two tabs inside a folder. | It lands inside that folder at that position. | ☐ Pass ☐ Fail | |
| FO6 | Right-click the folder › **Rename Folder…** › `Projects`. | The folder is renamed and keeps its tabs. | ☐ Pass ☐ Fail | |
| FO7 | Right-click the folder › **Remove Folder (keep tabs)**. | The folder disappears. Its tabs stay pinned as loose pinned tabs. | ☐ Pass ☐ Fail | |
| FO8 | Right-click a tab in a folder › **Move to Folder › No Folder**. | It leaves the folder. A folder with no tabs left disappears. | ☐ Pass ☐ Fail | |

### 4.8 Spaces: create, edit, delete, isolation

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| S1 | Click **[+]** at the bottom-right (or **Ctrl+Shift+N**). Name `Work`, pick a color and an icon, click **Create**. | A new Space icon appears in the space bar and becomes current, with an empty tab list. The window tint and the progress bar take the Space color. | ☐ Pass ☐ Fail | |
| S2 | Create a Space with an **emoji** icon (type one in *…or an emoji*). | The emoji shows in the space bar. | ☐ Pass ☐ Fail | |
| S3 | Right-click a Space icon › **Edit Space…**. Change the name, color and icon. **Save**. | The changes show everywhere: space bar, Space name in the sidebar, start page chips, command bar. | ☐ Pass ☐ Fail | |
| S4 | **Cookie isolation:** in *Personal*, sign in to a site (for example github.com). Switch to *Work* and open the same site. | In *Work* you are **not** signed in. Back in *Personal* you still are, also after restarting ArcX. | ☐ Pass ☐ Fail | |
| S5 | Right-click a Space icon › **Clear Website Data** (the Space must have at least one loaded tab, see KI-5). Reload a site you were signed in to. | You are signed out in that Space only. | ☐ Pass ☐ Fail | |
| S6 | Right-click a Space icon › **Delete Space…** › **Delete**. | It asks for confirmation. The Space and its tabs disappear, and the previous Space becomes current. *Delete* isn't offered when only one Space exists. | ☐ Pass ☐ Fail | |
| S7 | Restart ArcX after S1–S6. | Spaces, names, colors, icons and order are kept. | ☐ Pass ☐ Fail | |

### 4.9 Switching Spaces (including touchpad swipe)

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| SW1 | With 3 Spaces, click each Space icon in the space bar. | The highlight behind the icons **slides** to the clicked one (springy, short). The sidebar content slides in from the side you moved toward. Each Space shows its own tabs and the tab you last used there. | ☐ Pass ☐ Fail | |
| SW2 | Press **Alt+1**, **Alt+2**, **Alt+3**. | Switches to Space 1, 2 and 3. | ☐ Pass ☐ Fail | |
| SW3 | Press **Ctrl+Alt+→** and **Ctrl+Alt+←**. | Next and previous Space. Nothing happens at either end. | ☐ Pass ☐ Fail | |
| SW4 | Press **Ctrl+Shift+P**, type part of a Space name, press Enter. | The command bar lists Spaces only, and Enter switches. | ☐ Pass ☐ Fail | |
| SW5 | **Touchpad:** with the pointer **over the sidebar**, swipe two fingers **left**, then **right**. | Fingers left: the sidebar follows the fingers, then switches to the **next** Space. Fingers right: the **previous** Space. One swipe switches only one Space. | ☐ Pass ☐ Fail ☐ N/A | |
| SW6 | Swipe two fingers left over the sidebar while already on the last Space. | The sidebar stretches a little (rubber band) and springs back. No switch. | ☐ Pass ☐ Fail ☐ N/A | |
| SW7 | Two-finger swipe **vertically** over the sidebar with many tabs. | The tab list scrolls normally. No Space switch. | ☐ Pass ☐ Fail ☐ N/A | |
| SW8 | Two-finger horizontal swipe **over the web page**. | ArcX doesn't switch Spaces. Whatever happens is the page's or WebView2's own behavior (it may scroll horizontally or navigate back). Describe what you see in Notes. | ☐ Pass ☐ Fail ☐ N/A | |
| SW9 | Use a mouse with a tilt wheel (if available) over the sidebar. | It also switches Spaces (expected side effect, see KI-6). | ☐ Pass ☐ Fail ☐ N/A | |
| SW10 | On the start page, click a Space chip (shown with 2+ Spaces). | Switches to that Space. | ☐ Pass ☐ Fail | |

### 4.10 Navigation, back/forward, address and search

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| N1 | Open wikipedia.org and follow 3 links. Use **←** and **→** in the title bar. | Back and forward work. The buttons are grayed out when there's no history in that direction. | ☐ Pass ☐ Fail | |
| N2 | Use **Alt+←**, **Alt+→**, **Ctrl+[**, **Ctrl+]**. | Same as N1. | ☐ Pass ☐ Fail | |
| N3 | Click **⟳**, press **Ctrl+R**, press **F5**. While a slow page loads, click the **✕** that replaces ⟳. | Reload works (once per press, not twice). ✕ stops loading. A thin progress bar in the Space color shows at the top of the page while loading. | ☐ Pass ☐ Fail | |
| N4 | Click the **address pill**, or press **Ctrl+L**. | The command bar opens with the current URL selected. Typing replaces it, and Enter loads in the **current** tab. | ☐ Pass ☐ Fail | |
| N5 | Ctrl+T, type `hello world`, Enter. | It opens a **Google** search for "hello world" in a new tab. | ☐ Pass ☐ Fail | |
| N6 | Ctrl+T and try: `github.com`, `https://example.com/path?q=1`, `localhost:3000`, `192.168.1.1`, `file:///C:/Windows/win.ini`. | Each loads as a URL, not a search (localhost and the IP may show a connection error page, which is fine). | ☐ Pass ☐ Fail | |
| N7 | Settings › Search engine › **DuckDuckGo** (then Bing, Ecosia). Search from Ctrl+T and from the start page. | Searches use the chosen engine, and the placeholder text names it. | ☐ Pass ☐ Fail | |
| N8 | On the start page, type into the search box and press Enter. Click a **Recent** site button. | It opens in a new tab. The Recent list shows recently visited sites (one per site). | ☐ Pass ☐ Fail | |
| N9 | **Find:** on a long page press **Ctrl+F**, type a word. Use Enter, Shift+Enter, F3, Shift+F3, Ctrl+G, ▲▼, then Esc. | The find bar appears at the top-right. All matches are highlighted and it shows "*n* of *m*". Next/previous move between matches. "No results" shows for missing words. Esc closes it and removes the highlight. | ☐ Pass ☐ Fail | |
| N10 | **Split view:** with 2+ tabs press **Ctrl+Shift+=**. Then right-click another tab › **Open in Split View**. Click each side's tab in the sidebar. Press Ctrl+Shift+= again. | Two pages side by side, separated by a thin line. Clicking the split partner's tab swaps it to the main side. The shortcut closes split view. Switching Space also closes it. | ☐ Pass ☐ Fail | |
| N11 | Open `mailto:test@example.com` or a `zoommtg:` link from a page. | WebView2 asks whether to open the external app, or opens it. ArcX doesn't crash. | ☐ Pass ☐ Fail | |
| N12 | Press **F12** on a page. | Edge DevTools opens for that tab. | ☐ Pass ☐ Fail | |

### 4.11 Command bar (Ctrl+T / Ctrl+L / Ctrl+K)

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| C1 | Press **Ctrl+K** with an empty query. | A floating panel with recent **Tabs**, other **Spaces** and a few **Commands**. The first result is highlighted. | ☐ Pass ☐ Fail | |
| C2 | Type `wiki` (after visiting Wikipedia). | Groups appear in order: **Suggestions** (search), **Tabs**, **Bookmarks**, **History**, each only when it has results. No duplicate URLs across groups. | ☐ Pass ☐ Fail | |
| C3 | Use ↑/↓ then Enter. Hover with the mouse and click. | The highlight moves and skips the group headers. Enter or click runs the item: a *Tabs* item switches to that tab (even in another Space), a *Spaces* item switches Space. | ☐ Pass ☐ Fail | |
| C4 | Type `split`, `pin`, `memory`, `settings`, `history`, `downloads`, `import`, `sleep`, `zoom`, `new space`, `clear`. | Matching **Commands** appear and each runs correctly. | ☐ Pass ☐ Fail | |
| C5 | Press Esc, or click outside the panel. | The command bar closes and focus returns to the page. | ☐ Pass ☐ Fail | |

### 4.12 Keyboard shortcuts (focus in the ArcX UI)

Click the sidebar background first so the focus is in ArcX's UI, not the page.

| ID | Shortcut | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| K1 | Ctrl+T / Ctrl+L / Ctrl+K | Command bar (new tab / current tab / current tab) | ☐ Pass ☐ Fail | |
| K2 | Ctrl+W / Ctrl+Shift+T | Close tab / reopen closed tab | ☐ Pass ☐ Fail | |
| K3 | Ctrl+Tab, Ctrl+Shift+Tab, Ctrl+PgDn, Ctrl+PgUp, Ctrl+1…9 | Tab switching | ☐ Pass ☐ Fail | |
| K4 | Alt+1…9, Ctrl+Alt+← →, Ctrl+Shift+P, Ctrl+Shift+N | Space switching / picker / new Space | ☐ Pass ☐ Fail | |
| K5 | Ctrl+S, Ctrl+D, Ctrl+Shift+C | Sidebar / pin / copy link | ☐ Pass ☐ Fail | |
| K6 | Ctrl+F, F3, Shift+F3, Ctrl+G, Ctrl+Shift+G | Find | ☐ Pass ☐ Fail | |
| K7 | Ctrl+= (and numpad +), Ctrl+- (numpad −), Ctrl+0 | Zoom | ☐ Pass ☐ Fail | |
| K8 | Alt+← →, Ctrl+[ ], Ctrl+R, F5 | Navigation | ☐ Pass ☐ Fail | |
| K9 | Ctrl+Shift+= | Split view | ☐ Pass ☐ Fail | |
| K10 | Ctrl+H, Ctrl+Y, Ctrl+J, Ctrl+Alt+M, Ctrl+, | History / History / Downloads / Tab Memory / Settings | ☐ Pass ☐ Fail | |
| K11 | Type in the start page search box and in the find bar: try Ctrl+A, Ctrl+C, Ctrl+V, arrow keys. | Normal text editing works and isn't stolen by ArcX shortcuts. | ☐ Pass ☐ Fail | |

### 4.13 Keyboard shortcuts while a web page has focus

Click inside the web page first (for example on plain text) so the page has keyboard focus.
**This is one of the most important tests**, because it hasn't been verified on real hardware.

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| KP1 | Click in a page, press **Ctrl+T**, **Ctrl+L**, **Ctrl+K**. | The command bar opens. | ☐ Pass ☐ Fail | |
| KP2 | Click in a page, press **Ctrl+W**, then **Ctrl+Shift+T**. | The tab closes and reopens. | ☐ Pass ☐ Fail | |
| KP3 | Click in a page, press **Ctrl+Tab**, **Ctrl+1**, **Alt+2**. | Switches tab / tab 1 / Space 2. | ☐ Pass ☐ Fail | |
| KP4 | Click in a page, press **Ctrl+F**. | **ArcX's** find bar opens (top-right, rounded), not Edge's built-in one. | ☐ Pass ☐ Fail | |
| KP5 | Click in a page, press **Ctrl+=**, **Ctrl+-**, **Ctrl+0**. | The page zooms once per press. Note whether it uses ArcX's zoom (the zoom % appears in the address pill) or Edge's built-in zoom (a small Edge zoom popup). | ☐ Pass ☐ Fail | |
| KP6 | Click in a page, press **Alt+←**, **F5**, **Ctrl+R**. | Exactly **one** back or reload per press (not two). | ☐ Pass ☐ Fail | |
| KP7 | Click in a page, press **Ctrl+S** and **Ctrl+D**. | Toggles the sidebar / pins the tab. Note whether Edge's "Save page" or "bookmark" dialogs appear instead. | ☐ Pass ☐ Fail | |
| KP8 | In a text field on a page (for example the Wikipedia search box), type text and use Ctrl+A, Ctrl+C, Ctrl+V, Ctrl+Z, arrow keys, Backspace. | Normal text editing inside the page works. | ☐ Pass ☐ Fail | |
| KP9 | In a web editor that uses its own shortcuts (Google Docs, github.dev, or similar), press Ctrl+S or Ctrl+K. | Write down whether ArcX or the page handles the key (see KI-7). | ☐ Pass ☐ Fail | |
| KP10 | Press **Ctrl+P** in a page. | WebView2's print dialog may open. Note what happens; ArcX doesn't add printing itself. | ☐ Pass ☐ Fail | |

### 4.14 Zoom

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| Z1 | Press Ctrl+= three times, then Ctrl+- once, then Ctrl+0. | The page grows and shrinks in 10% steps (between 50% and 300%). The address pill shows the zoom, for example *130%*, whenever it isn't 100%. Ctrl+0 resets it and the % disappears. | ☐ Pass ☐ Fail | |
| Z2 | Zoom to 150%, click a link on the same site. | The new page is also at 150% (re-applied after each navigation). | ☐ Pass ☐ Fail | |
| Z3 | Zoom one tab, switch to another. | Zoom is **per tab**. The other tab is at its own zoom. Zoom survives a restart. | ☐ Pass ☐ Fail | |
| Z4 | Hold Ctrl and use the mouse wheel over a page. | WebView2's own (native) zoom happens. It is separate from ArcX's zoom (see KI-1). | ☐ Pass ☐ Fail | |
| Z5 | Zoom a few complex sites (YouTube, Google Maps, GitHub) to 150%. | They're readable. Note layout glitches, which CSS zoom can cause (KI-1). | ☐ Pass ☐ Fail | |

### 4.15 Tab sleeping: suspension, unloading and restoring

Setup: Library [≡] › **Settings** › *Suspend background tabs after* = **1**, *Unload idle tabs after*
= **3** (minutes). Open **Tab Memory** with **Ctrl+Alt+M** and keep it next to the browser. Click
**Refresh** in it whenever you want the current state.

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| Z-S1 | Open 4 tabs (different sites). Stay on tab 1 for about 1.5 minutes, then click Refresh in Tab Memory. | The other 3 tabs show **State = Suspended**. The *Sleep status* line says *Checking every 15 s* and counts suspended tabs. If it reports *suspend attempts refused*, note that (KI-9). | ☐ Pass ☐ Fail | |
| Z-S2 | Click a suspended tab. | It shows **instantly with its page state intact** (scroll position, typed form text). Tab Memory shows it as *Awake*. | ☐ Pass ☐ Fail | |
| Z-S3 | Wait about 3.5 minutes on one tab, then Refresh. | The background tabs show **State = Discarded**. Their sidebar rows are **dimmed**. *Renderer* and *PID* show "–". *Snapshot* shows a size (if the tab was viewed long enough for a snapshot). | ☐ Pass ☐ Fail | |
| Z-S4 | Click a discarded tab. | The page **reloads** at its last URL. A snapshot image may cover it briefly while loading. Title and favicon were kept while it was discarded. Back/forward history is gone (KI-2). | ☐ Pass ☐ Fail | |
| Z-S5 | Play a YouTube video in a tab (sound on), switch to another tab, wait past both limits. | The audio tab is **never** suspended or discarded. Notes show *audio*. Its sidebar row shows a 🔊 button, which mutes and unmutes it. | ☐ Pass ☐ Fail | |
| Z-S6 | Start a large download (Section 4.18), switch away, wait past both limits. | The downloading tab is **never** slept while the download runs. Notes show *downloading*. | ☐ Pass ☐ Fail | |
| Z-S7 | In split view, wait past both limits. | Both visible tabs stay awake. | ☐ Pass ☐ Fail | |
| Z-S8 | In Tab Memory click **Suspend background tabs**, then **Unload background tabs**. | All background tabs become Suspended, then Discarded, except audio and downloading tabs. | ☐ Pass ☐ Fail | |
| Z-S9 | Right-click a background tab › **Sleep Tab Now**. | It becomes Discarded (dimmed) at once. | ☐ Pass ☐ Fail | |
| Z-S10 | Minimize ArcX for 2+ minutes, then restore it and Refresh Tab Memory. | While minimized the status says *Paused (window hidden)*. After restoring, a catch-up check runs (the *last check* time is recent). | ☐ Pass ☐ Fail | |
| Z-S11 | Settings › set both to **0**. | Tabs are never slept. | ☐ Pass ☐ Fail | |
| Z-S12 | Open Task Manager › Processes › expand *ArcX*. Discard some tabs. | The number of WebView2 processes and the memory go down as tabs are discarded (renderer processes exit; same-site tabs may share one). | ☐ Pass ☐ Fail | |

### 4.16 Today tab archiving

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| A1 | Settings › *Archive Today tabs after* = **1** hour (the minimum). Leave a background Today tab unused for over 1 hour with ArcX open. | The tab disappears from Today and shows in Library › **Archived**. Pinned, visible, audio and downloading tabs are never archived. | ☐ Pass ☐ Fail | |
| A2 | Library (Ctrl+H) › Archived › click an entry. | It reopens as a Today tab and leaves the archive. | ☐ Pass ☐ Fail | |
| A3 | Archived › **Clear…** › Clear. | The archive is emptied. | ☐ Pass ☐ Fail | |
| A4 | Settings › Archive = **0**. | Nothing is archived. | ☐ Pass ☐ Fail | |

### 4.17 Library: history and bookmarks

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| B1 | Press **Ctrl+H**. | The Library window opens on **History**: newest first, with title, site and date/time. | ☐ Pass ☐ Fail | |
| B2 | Type in **Filter**. | The list filters by title or URL. | ☐ Pass ☐ Fail | |
| B3 | Click a history entry. | It opens in a new tab in the main window. | ☐ Pass ☐ Fail | |
| B4 | History › **Clear…** › Clear. | History is empty. The command bar no longer suggests history. | ☐ Pass ☐ Fail | |
| B5 | On a page, Ctrl+K › *Bookmark Tab*. Open Library › **Bookmarks**. | The page is listed (favorites are listed too). Bookmarks appear in command bar results. | ☐ Pass ☐ Fail | |
| B6 | Close and reopen the Library window several times. Use Ctrl+H, Ctrl+J and the Library menu. | It opens on the right section each time. | ☐ Pass ☐ Fail | |

### 4.18 Downloads

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| DL1 | Download a file (for example the 7-Zip installer from https://www.7-zip.org). | A toast says *Download started*. Edge's own download popup does **not** appear. The file lands in your Downloads folder. | ☐ Pass ☐ Fail | |
| DL2 | Press **Ctrl+J** during and after the download. | It shows the file name, a progress bar with received/total size while running, then *Done*. | ☐ Pass ☐ Fail | |
| DL3 | Click **Open** and **Show in folder**. | The file opens with its default app / Explorer opens with the file selected. | ☐ Pass ☐ Fail | |
| DL4 | Start a big download (for example a Linux ISO) and click **Cancel**. | It stops and shows *Failed or cancelled*. | ☐ Pass ☐ Fail | |
| DL5 | Click **Clear finished**. | Finished entries disappear and running ones stay. | ☐ Pass ☐ Fail | |

### 4.19 Multiple windows

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| MW1 | Look for a "New window" action in ArcX's menus, and press Ctrl+N with a page focused. | **There is none.** ArcX is a single-window browser (KI-8). Ctrl+N never opens a second ArcX window; if WebView2 reacts to it at all, the result opens as a tab. Note what happens. | ☐ Pass ☐ Fail | |
| MW2 | Open Library (Ctrl+H) and Tab Memory (Ctrl+Alt+M) while browsing. | They are separate windows that can be moved, resized and closed independently. Closing the main window closes them too. | ☐ Pass ☐ Fail | |
| MW3 | Click a link that calls `window.open` with a size (a popup). | It opens as a tab, not a separate window. Sign-in popups (for example "Sign in with Google" on a third-party site) should still complete. Note whether they do. | ☐ Pass ☐ Fail | |
| MW4 | Start `ArcX.exe` a second time while it is running. | A second, independent ArcX window opens, sharing the same data. Whichever window closes **last** overwrites the saved tabs (KI-8). Note any errors. | ☐ Pass ☐ Fail | |

### 4.20 Arc import

You don't need Arc installed. The repo includes a sample file:
`ArcX-Windows\docs\sample-arc\StorableSidebar.json`.

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| AI1 | Library [≡] › **Import from Arc…** on a PC **without** Arc. | The dialog says the file wasn't found automatically and offers **Choose StorableSidebar.json…**. *Import* is disabled until a file is chosen. | ☐ Pass ☐ Fail | |
| AI2 | Choose the sample file and click **Import**. | The report shows: *Spaces: 1 created*. Pinned tabs 2, Today tabs 1, Favorites 1, Bookmarks 0, *Skipped Easels: 1*. The dialog stays open with the report, and *Import* becomes disabled. | ☐ Pass ☐ Fail | |
| AI3 | Close the dialog and look at the sidebar. | A new Space **Work** with 💼 icon and a blue color. Pinned has **Docs** and a folder **Projects** containing **ArcX**. Today has **News**. Favorites has **Gmail**. | ☐ Pass ☐ Fail | |
| AI4 | Import the same file again. | No duplicate Space (same name is merged). The report counts duplicates as skipped. | ☐ Pass ☐ Fail | |
| AI5 | **If you use Arc for Windows:** open Import from Arc… | The path is found automatically under `%LOCALAPPDATA%\Packages\TheBrowserCompany.Arc_…\LocalCache\Local\Arc\StorableSidebar.json`. Import brings in your Spaces, pinned tabs, folders, Today tabs and favorites (and bookmarks if Arc has a `User Data\…\Bookmarks` file). Note anything missing or wrong, but **don't** attach your file, because it contains your browsing data. | ☐ Pass ☐ Fail ☐ N/A | |
| AI6 | Choose a non-JSON or broken file. | The dialog shows *Import failed: …*. No crash, nothing imported. | ☐ Pass ☐ Fail | |

### 4.21 Content blocking (ads/trackers)

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| CB1 | Open a news site with ads (for example bbc.com, cnn.com). Open Tab Memory › Refresh. | The tab's *Notes* show *N blocked*, and the summary shows *requests blocked*. Ad slots may be empty or collapsed. | ☐ Pass ☐ Fail | |
| CB2 | Settings › turn **Block ads and trackers** off and reload the page. Turn it back on. | Off: no new requests are blocked. On: blocking resumes on reload. | ☐ Pass ☐ Fail | |
| CB3 | Visit a blocked domain directly, for example `https://www.hotjar.com`. | The site itself loads (it's first-party). Only third-party requests to listed domains are blocked. | ☐ Pass ☐ Fail | |

### 4.22 General web compatibility, loading and error states

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| G1 | Visit: YouTube (play a video), Google Maps, GitHub (sign in), Gmail or Outlook.com, Wikipedia, Reddit, a site with a cookie banner, a PDF link. | Pages work as in Microsoft Edge. Video plays with sound, and the PDF opens in the built-in viewer. | ☐ Pass ☐ Fail | |
| G2 | Allow and deny permission prompts (location on Google Maps, notifications, camera on a test site such as https://webcamtests.com). | WebView2's permission prompt appears, and the choice is respected. | ☐ Pass ☐ Fail | |
| G3 | Open `https://doesnotexist.invalid`. | WebView2's built-in error page ("Hmmm… can't reach this page"). Loading stops and ArcX keeps working. | ☐ Pass ☐ Fail | |
| G4 | Turn Wi-Fi off, load a page, turn it back on, press F5. | An offline error page, then a successful reload. | ☐ Pass ☐ Fail | |
| G5 | Open `https://expired.badssl.com` and `https://self-signed.badssl.com`. | A certificate warning page. No silent load. | ☐ Pass ☐ Fail | |
| G6 | On a slow or large page, watch the sidebar and the top of the page while loading. | The progress bar animates, then disappears when the page has loaded. The sidebar title updates when the page title arrives. | ☐ Pass ☐ Fail | |
| G7 | Open a page that crashes its renderer: type `edge://kill` in Ctrl+L (if WebView2 allows it), or end a WebView2 renderer process in Task Manager. | The visible tab reloads by itself. A background tab becomes Discarded. ArcX stays open. | ☐ Pass ☐ Fail | |
| G8 | Fill a form, right-click inside a page, select text, use the page context menu (Back, Reload, Copy, Inspect). | The standard WebView2 context menu works. | ☐ Pass ☐ Fail | |

### 4.23 Performance and memory

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| PM1 | Use a Release build for this section. The downloaded test build already is one; from source, set the configuration to **Release** and press Ctrl+F5. Time from launch to a usable window. | About 3 s or less on a modern PC. Write down the measured time. | ☐ Pass ☐ Fail | |
| PM2 | Switch quickly between 10 tabs and between Spaces. | No visible stutter. The Space highlight and sidebar slide stay smooth. | ☐ Pass ☐ Fail | |
| PM3 | Open 20 tabs across 2 Spaces. Check Task Manager (ArcX group) right away and after everything has been discarded (Settings 1/3 min, or *Unload background tabs*). | Memory falls noticeably after unloading. Write down both numbers. | ☐ Pass ☐ Fail | |
| PM4 | Leave ArcX idle and visible for 10 minutes with 1 static page (example.com). Watch CPU in Task Manager. | CPU near 0% when idle. | ☐ Pass ☐ Fail | |
| PM5 | With 100+ history entries and 30+ tabs, type in the command bar. | Results update as you type with no visible lag. | ☐ Pass ☐ Fail | |
| PM6 | Tab Memory › Refresh. Compare the per-tab *Renderer* memory with Task Manager › Details for the same PID. | The numbers roughly match (ArcX shows private bytes, and Task Manager defaults to the private working set). | ☐ Pass ☐ Fail | |

### 4.24 Persistence and data

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| PD1 | Make changes (tabs, pinned, folders, favorites, Spaces, settings). Wait 2 s, then end ArcX from Task Manager (*End task*). Relaunch. | Changes from more than about 1 s before the kill are kept (saving is debounced by 1 s). | ☐ Pass ☐ Fail | |
| PD2 | Close ArcX normally and relaunch. | Everything is kept, including split view off, window theme and search engine. Window size resets to the default (KI-10). | ☐ Pass ☐ Fail | |
| PD3 | Close ArcX, corrupt `session.json` (type random text into it), relaunch. | ArcX starts with a fresh *Personal* Space instead of crashing, and the bad file is kept as `session.json.corrupt`. | ☐ Pass ☐ Fail | |

### 4.25 Accessibility and visuals

| ID | Steps | Expected result | Pass/Fail | Notes |
| --- | --- | --- | --- | --- |
| AX1 | Check text and icons in Light and Dark themes. | Readable contrast, no pure black backgrounds in dark mode, consistent rounded corners. | ☐ Pass ☐ Fail | |
| AX2 | Windows Settings › Accessibility › Contrast themes › turn one on. | ArcX stays usable (KI-11: not fully tuned). | ☐ Pass ☐ Fail | |
| AX3 | Windows Settings › Display › Scale 150% / 200%. | Everything scales and stays sharp. | ☐ Pass ☐ Fail | |
| AX4 | Use Tab and Shift+Tab, Enter and Space to move through the sidebar and dialogs. | Focus is visible, and items can be activated. | ☐ Pass ☐ Fail | |
| AX5 | Turn on Narrator (Ctrl+Win+Enter) and move over the sidebar buttons. | Note which buttons are announced without a useful name (KI-11). | ☐ Pass ☐ Fail | |

---

## 5. Known limitations and known issues

**Known limitations** are deliberate trade-offs or platform constraints in this version. Please
don't report them as bugs; do report if they behave *worse* than described. **Known issues** are
real defects found by code review that aren't fixed yet. You don't need to report those again, but
notes on how much they matter in practice are welcome.

### Known limitations

| ID | Limitation |
| --- | --- |
| KI-1 | **Zoom uses CSS zoom.** The WinUI 3 WebView2 control doesn't expose WebView2's zoom factor, so Ctrl+= / Ctrl+- / Ctrl+0 apply CSS `zoom` to the page and re-apply it after each navigation. Some sites can lay out differently than with real browser zoom. Ctrl+mouse wheel uses WebView2's native zoom, which ArcX doesn't track. |
| KI-2 | **Unloaded (discarded) tabs lose back/forward history.** WebView2 can't save and restore a tab's session history, so an unloaded tab reloads its last URL with an empty history and scroll at the top. *Suspended* tabs keep everything. |
| KI-3 | **Arc import doesn't bring passwords, cookies or history.** Passwords and cookies are encrypted by Chromium on Windows (DPAPI and app-bound encryption), and ArcX doesn't try to decrypt them. History is a SQLite database and isn't read in this version. Easels, Notes, Boosts, split-view layouts and extensions aren't imported either. The importer has only been tested against sample data, not a real Arc for Windows installation. |
| KI-6 | **Space swipe uses horizontal scroll input.** Windows doesn't tell apps when a touchpad gesture begins or ends. ArcX switches after a fixed distance and treats a short pause as the end of the gesture. Mice with a tilt wheel trigger it too, and it only works with the pointer over the sidebar. |
| KI-7 | **Shortcuts while a page has focus** depend on WebView2 passing keys back to the app. Keys that a page uses itself (web editors) may go to the page instead. This is untested on real hardware (Section 4.13). |
| KI-8 | **Single browser window.** No "New window", and links that open windows become tabs. Starting ArcX twice gives two windows that share data, and the last one closed overwrites the saved session. |
| KI-10 | **Window size and position aren't remembered.** ArcX always opens at 1440×920. |
| KI-11 | **Accessibility isn't complete.** Icon-only buttons have tooltips but no explicit screen-reader names, and high-contrast themes are only roughly supported. |
| KI-12 | **Small built-in blocklist.** About 90 well-known ad and tracker domains, network blocking only (no hiding of empty ad boxes). |
| KI-13 | **Session-only lists.** The *reopen closed tab* list (last 50) and the Downloads list are cleared when ArcX closes. History keeps 20,000 entries and the archive 2,000. |
| KI-14 | **Sidebar width is fixed** (264 or 236 px depending on window width). It can't be resized by dragging. |
| KI-15 | **Favorite icons** are loaded from `https://<site>/favicon.ico` outside the Space's profile. Sites that serve their icon elsewhere show the first letter instead. |
| KI-16 | **Today tabs left open overnight are archived at the next launch** when they've been unused for longer than the archive time (12 h by default). This matches the macOS app and can be turned off in Settings. |
| KI-17 | **Not yet run on real Windows hardware.** CI compiles the app and runs the core unit tests, but no interactive test had been done before this checklist. |

### Known issues (found in code review, not fixed yet)

| ID | Issue | Workaround |
| --- | --- | --- |
| KI-4 | The **folder+** button in the PINNED header does nothing when no tab is selected. It gives no feedback. | Select a tab first, or use right-click › *Move to Folder › New Folder…*. |
| KI-5 | **Clear Website Data** does nothing (silently) if the Space has no loaded tab, because it needs a live WebView2 of that Space. | Open any page in that Space first. |
| KI-9 | If WebView2 refuses `TrySuspendAsync` for hidden tabs, tabs stay *Awake* until the unload stage. Tab Memory counts these as *suspend attempts refused*. Whether this happens on real hardware is unknown. | Unloading (stage 2) still frees memory. |
| KI-18 | With **no favorites**, the favorites drop area is only about 8 px tall, which makes the first drag-to-favorites hard. | Right-click a tab › *Add to Favorites*. |
| KI-19 | Deleting a Space whose tabs are all unloaded removes its web data folder only at the **next launch**. | None needed: the folder is deleted next time ArcX starts. |

---

## 6. Bug report template

Copy everything between the lines into a GitHub issue at
https://github.com/Vihaancoding/ArcX/issues (title starting with `[Windows]`), or into a message.

```markdown
### [Windows] <short summary>

**Checklist item:** <e.g. 4.13 KP4 — Ctrl+F while a page has focus>

**Steps to reproduce**
1.
2.
3.

**Expected result**


**Actual result**


**Reproducibility:** Always / Sometimes (about _ out of _ tries) / Once

**Screenshot / video:** <attach; Win+Shift+S for a screenshot, Win+Alt+R records with Xbox Game Bar>

**Windows version:** <from winver, e.g. Windows 11 24H2, build 26100.xxxx>
**Architecture:** x64 / ARM64 (and which build you ran: test-build ZIP x64/ARM64, or built from source)
**Commit SHA:** <test build: the "Commit" line in QUICKSTART.txt; from source: run `git rev-parse --short HEAD` in the clone, or in Visual Studio use Git › View Branch History and take the top commit>
**Visual Studio version:** <only if built from source: Help › About Microsoft Visual Studio>
**WebView2 runtime version:** <ArcX › Library › Settings › About>

**Error messages / logs**
- Dialog text (if any):
- `%LOCALAPPDATA%\ArcX\errors.log` (attach or paste relevant lines):
- Visual Studio Output window (Debug pane) around the time of the bug, if running with F5:
- Build errors (if the build failed): full Output (Build pane) text
```

**Privacy:** don't attach `session.json`, `history.json`, the `WebView2` folder or Arc's
`StorableSidebar.json` without checking them first. They contain your browsing data and may contain
login cookies.
