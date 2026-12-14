# Wren tutorial

A short guide to Wren, the Arc-style browser for macOS. It covers the interface, navigation,
tabs, bookmarks and history, downloads, privacy and customization. The last part explains how
Wren is built, for anyone who wants to make a browser like it.

The first time you open Wren it shows a small **Welcome Tour** card in the corner of the window. It
doesn't block anything, so you can start browsing straight away (press Return or Esc to close it).
Choose *New to Wren* to try opening the command bar and pinning a tab, or *Coming from Arc or Dia* to
import from either browser (see "Coming from Arc or Dia" in section 3). *More Tips* covers the sidebar, Spaces, Peek and split
view, and privacy. You can replay it any time from **Help › Welcome Tour**, or by pressing ⌘K and
choosing *Show Welcome Tour*.

Shortcuts are shown for the Mac (⌘ = Command, ⌥ = Option, ⇧ = Shift, ⌃ = Control).
The full list is in the README.

---

## 1. Interface and core navigation

Wren has no traditional toolbar. Everything is in the **sidebar** on the left:

- **Navigation row:** the sidebar button, Back, Forward and Reload, plus the extensions button.
- **URL pill:** the address bar. Click it, or press **⌘L**, to type a web address or a search.
  If you type something that isn't a web address, Wren searches with your search engine.
- **Favorites grid:** a 2-column grid of sites you use often.
- **Space header:** the name of the current Space (see section 2).
- **Tab list:** pinned tabs sit above a thin divider. Open tabs sit below it.

**Command bar (⌘T, ⌘L or ⌘K):** the fastest way to get anywhere. Type to search your open tabs,
bookmarks, history, Spaces and commands. Use the arrow keys and Return to pick a result.

**Start page:** appears in a new tab. It has a search field, your Spaces, pinned destinations and recent sites.

**Hiding the sidebar:** press **⌘S** to hide it, or make the window narrower than 860 pt. The page then
fills the window. Move the pointer to the left edge to slide the sidebar back out.

**Going back and forward:** use the Back and Forward buttons, or **⌘[** and **⌘]**. Reload is **⌘R**,
and stop is **⌘.**.

---

## 2. Tabs, Spaces and windows

**Opening and closing tabs**

- New tab: **⌘T**. Close tab: **⌘W**. Reopen the last closed tab: **⇧⌘T**.
- Switch tabs with **⌘1** to **⌘9**, or **⌘⇧]** and **⌘⇧[** for next and previous.

**Pinning**

- Drag a tab above the divider to pin it, or press **⌘D** to pin or unpin the current tab.
- Pinned tabs stay in place and remember their address. If you navigate away, click the **back arrow**
  that appears on hover (or press **⌥⌘R**) to return to the pinned page.

**Spaces (like tab groups, with their own profile)**

- A Space is a group of tabs, favorites and pinned tabs, with its own color.
- Switch Spaces with a two-finger swipe over the sidebar, **⌃1** to **⌃9**, or **⌘⇧P** for the Space picker.
- To move a tab to another Space, drag it onto that Space's icon.

**Renaming and icons**

- Double-click a tab to rename it. Press Return to save or Escape to cancel.
- Right-click a tab to give it an emoji or symbol instead of its website icon.

**Split view:** press **⌃⇧=** to view two pages side by side.

**Peek:** hold **⇧** and click a link to open it in a floating card over the page. Press Esc to close it,
or **⌘O** to keep it as a tab.

**Keeping the browser light:** a tab you haven't used for a while is put to sleep. It keeps its address and
scroll position and reloads when you select it again. Tabs that are playing media or downloading are never put to sleep.
Old tabs are archived after 12 hours by default. Restore them from the sidebar's **Archive** row, or the Library (**⌘Y**).

---

## 3. Bookmarks and history

**Bookmarks:** open the Library with **⌘Y** to see bookmarks and history in one window. Bookmarks also
show up in the command bar, so you can type part of a name to find one.

**History:** the Library's History list shows every site you've visited, with the newest first.
Use the search box to find a page. Archived tabs are listed under History › Archived.

**Clearing history:** in the History window, click **Clear History…**. Confirm to remove it.

**Coming from Arc or Dia:** use **File › Import from Arc…** or **File › Import from Dia…**, then
**Choose … Folder** (Wren opens the usual place: `~/Library/Application Support/Arc` or
`~/Library/Application Support/Dia`) and **Import**. Wren reads only the folder you choose and uploads nothing.

- From **Arc**: Spaces, pinned tabs and folders, favorites, open tabs, bookmarks and history.
- From **Dia**: bookmarks and history, into the profile of the Space you're in. If Dia has several
  profiles, tick the ones you want. Dia's spaces and open tabs can't be imported, because Dia keeps them
  in files with no documented format. Dia's assistant and Skills have no Wren equivalent.
- From either, optionally: saved **passwords and cookies**. This shows a warning first, and macOS asks
  whether Wren may read "Arc Safe Storage" or "Dia Safe Storage" from your Keychain. The safer choice is
  to export your passwords as a CSV file, use **Import Passwords CSV…**, then delete the CSV.

---

## 4. Downloads and saving pages

- Click a download link as usual. Wren shows progress in the downloads list.
  Files are saved in your **Downloads** folder.
- To save a page, press **⇧⌘S** (Save Page As). It saves a `.webarchive` file with its images and styles.
- To keep a page as a PDF, use **File › Export as PDF…**. To print, press **⌘P**.

### Summaries

Press **⌥⌘S** (**Tools › Summarise This Page**) for three short points about the page, in a panel
beside it. **Copy** copies them, **Save as Note** adds them to the page's notes, and **Regenerate** asks
again. Press **⌥⌘S** again to close the panel.

Summaries run on your Mac with Ollama, so nothing leaves it:

1. Install Ollama from ollama.com and open it (or run `ollama serve` in Terminal).
2. Run `ollama pull llama3.2` once.
3. Check it in **Settings › Summaries › Test Connection**.

If Ollama isn't running or has no model, the panel says so and links to Settings. If you set the Ollama
address to another computer, Settings warns you that pages are sent there, and the panel names that
computer instead of "on this Mac". You can instead use
Anthropic's API: in **Settings › Summaries**, choose **Anthropic**, turn on **Allow summaries in the
cloud** and save your API key (it is kept in your Keychain). Then the text of each page you summarise is
sent to Anthropic. Summaries can miss things, so check the page for anything that matters.

### Citations

Press **⌥⌘C** (**Tools › Copy Citation**) to copy a citation of the page, ready to paste into Pages, Word
or Google Docs with its italics. **Tools › Copy Citation As** offers **MLA 9**, **APA 7** and **Harvard**;
**⌥⌘C** then uses the style you picked last. If the page doesn't say who wrote it or when, the
confirmation tells you, so you can fill that in yourself.

---

## 5. Privacy and security

**Check the padlock.** A lock next to the address means the connection is encrypted (HTTPS).
Be careful with sites that have no lock, especially if they ask for passwords or payment details.

**Profiles keep your data apart.** Each profile has its own cookies, logins, cache and history.
Every Space uses one profile, so Spaces that share a profile share their logins. To keep two accounts
apart, give their Spaces different profiles. Create or manage profiles in **Settings › Profiles**.

**Private tabs.** Press **⇧⌘N** (or **File › New Private Tab**, or right-click a link › **Open Link in
Private Tab**). Private tabs appear in their own indigo **Private** group at the bottom of the tab list,
and the address shows a **Private** badge. While they are open they share cookies and website data with
each other only. When the last one closes (or you click **Close All** in the group, or quit Wren), that
data is thrown away. Wren doesn't keep their history, doesn't save them with your tabs, doesn't add them
to the Archive or to Reopen Closed Tab, doesn't count their sites in Screen Time, and doesn't offer to
save passwords in them. A private page can't be added to Favorites, notes, the Reading Queue or a saved
session. Extensions don't run in private tabs; content blocking does.

A private tab doesn't hide you. The sites you visit, your network provider and your employer or school
can still see your visits. Files you download stay in your Downloads folder (they leave Wren's
Downloads list when the private tabs close). For a separate set of
logins you want to keep, use a profile instead.

**Clearing data:**

- For one profile: **Settings › Profiles**, then **Clear Cookies & Website Data**.
- For one site: open the site's controls from the command bar, using **Clear Data for This Site…**.
- For history: see section 3.

**Website permissions:** cameras, microphones and locations are asked for each site the first time.
See `docs/PERMISSIONS.md` for how each permission works.

**Passwords:** when you sign in, Wren can offer to save the password in your Mac's Keychain.
Choose **Not Now**, or **Never for This Website**. Saved accounts appear when you click a sign-in field.
Manage them in **Settings › Passwords**.

**Content blocking:** Wren blocks about 80 known ad and tracker domains. Turn this off in **Settings › Privacy**
if a site doesn't work.

**Screen Time and Focus:** Wren can show how long you spend on websites (**Settings › Screen Time**),
set daily or per-site limits, and start a Focus session that blocks distracting sites. All of this stays on your Mac.

**Updates:** once a day, a few seconds after it opens, Wren asks GitHub (api.github.com) whether a newer
version has been released. It sends no personal information, and apart from the pages you open and the feeds you add, this is
the only request Wren makes on its own. The full policy is in [privacy.html](privacy.html). If there is one, a small card in the corner offers *Download*, *Later* or *Skip This Version*.
*Download* saves the disk image to your Downloads folder, checks it against its published checksum and
opens it: quit Wren, then drag the new Wren to Applications and replace the old one. Because Wren isn't
notarized, macOS may ask you to allow it again under **System Settings › Privacy & Security › Open Anyway**.
Check by hand with **Wren › Check for Updates…**, or turn automatic checks off in **Settings › General › Updates**.

---

## 6. Customization

- **Search engine:** Google is the default. Change it to DuckDuckGo, Bing or Ecosia in **Settings**.
- **Sidebar width:** drag the sidebar's right edge (200 to 420 pt), or set it in **Settings › Appearance**.
- **Zoom:** **⌘=** and **⌘-** zoom in and out, and **⌘0** resets the zoom. Wren remembers the zoom for each site.
- **Extensions:** add them from **Settings › Extensions** or the command bar. Wren shows what an extension
  can access before you add it. Install only extensions you trust, such as an ad blocker from a known publisher.
  Extensions open from the puzzle-piece button next to Back and Forward.
- **Tab icons:** right-click a tab to give it an emoji or symbol instead of its website icon.

---

## 7. For developers: how Wren is built

Wren is a real browser, so it is a good example for anyone building one. It follows the usual
architecture, and it doesn't write its own rendering engine.

| Part of a browser | How Wren does it |
| --- | --- |
| **UI shell and window** | SwiftUI for the sidebar, command bar and settings (`Wren/Views/`). |
| **Rendering and JavaScript** | Apple's **WebKit**, through the stock `WKWebView`. Wren doesn't write an HTML, CSS or JavaScript engine. |
| **Input and URL handling** | `Support/` parses what you type. A valid address gets `https://` added if it is missing. Anything else becomes a search. |
| **Navigation stack** | `WebViewController` handles back, forward and reload with WebKit's own history, and updates the URL pill as pages change. |
| **Multiple tabs** | Each tab has its own `BrowserTab` model. Background tabs are put to sleep by `TabSleepManager`, which saves their scroll position and history. Pop-ups (`target="_blank"`) open as a new tab or in Peek. |
| **Privacy** | One data store per Profile. Content blocking uses a compiled `WKContentRuleList`. Passwords go into the Keychain. |
| **Persistence** | JSON files in the app's container (`session.json`, `history.json`, `bookmarks.json`, `archive.json`). Layout and design tokens are in `Support/DesignSystem.swift`. |

If you want to build your own browser, start with the same parts: a window with an address bar and buttons,
an embedded engine (WebKit on Mac, or Chromium's Content API or Gecko elsewhere), URL parsing,
the navigation stack, per-tab views, and storage. The README describes how Wren connects these parts.
