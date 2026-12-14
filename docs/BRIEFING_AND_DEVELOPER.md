# Morning Briefing, workspace tools and Developer Mode

What each feature reads, where its data lives, and what it does **not** do.

## Morning Briefing

Open it with **⇧⌘B**, the start page button, the command bar ("Morning Briefing"), the Tools menu or
the site-controls menu. Settings › Briefing can show it on the first launch of each day (off by
default) or remove it completely.

| Module | Data source | Notes |
|---|---|---|
| Status strip | system clock, current Space, Focus, Screen Time, tab count | no invented metrics; "LIVE" means a tab currently holds a loaded page |
| Briefing | counts over the data below | the summary is plain counting, **not** an AI model |
| Priorities | Quick Capture items of kind *priority* | at most three are open at once |
| Continue | open tabs (this profile), Archive, saved sessions, Spaces | "OPEN" and "ARCHIVED" are labelled differently |
| Intelligence feed | RSS/Atom feeds **you** add | see below |
| Reading queue | pages you saved on purpose | never filled automatically |
| Your day | Calendar / Reminders via EventKit | off until you switch a source on and macOS grants access |
| Focus | Focus Mode and Screen Time | same clock and totals as Settings |
| Notes | notes on pages that are open now | |

### Intelligence feed
* Only feeds you add are contacted. A feed is fetched when the briefing opens **and** its cache is older
  than 30 minutes, when you add it, or when you press refresh (not more than once a minute).
  There is no timer and no background polling.
* Requests are ephemeral: no cookies, no ArcX identity beyond a plain `ArcX` user agent, 15 s timeout,
  2 MB cap, http(s) only.
* A failed refresh keeps the last good articles and shows the reason ("The server answered 503.").
* Articles are opened only by an explicit choice (new tab / current tab) and can be saved to the queue.

### Your day
Calendar events and reminders due today are read with EventKit **after** you switch the source on and
allow access. States are distinct: *off*, *needs permission*, *denied in System Settings*, *loading*,
*no events today*, and the list. The entitlement is `com.apple.security.personal-information.calendars`.

## Local data

`workspace.json` in ArcX's Application Support folder holds the reading queue, notes, captures, saved
sessions, feed list and feed cache. It is written atomically (debounced, and at quit) and never uploaded.
Notes, queue items, captures and sessions carry the profile they were created in and are only shown in
that profile. Nothing here is sent to any AI service.

## Quick Capture

In the command bar type **`+`** then the text: *Priority*, *Task*, *Note* or *Read later* is one Return
(or arrow) away. `+` alone with a page open offers "Save the current page to read later". "Capture This
Page" is also an action. Captures are searchable from the command bar.

## Notes

"Add Note to This Page…" (Tools menu, site controls, command bar) opens a small editor. Notes are keyed by
the page's normalized address (scheme-insensitive, no `www.`, no fragment, no trailing slash, no tracking
parameters), can be edited, copied and deleted, are found by the command bar, and re-open their page.

## Tab tools
* **Search Open Tabs** (⇧⌘A): every Space of the current profile, all words must match title or address.
* **Close Duplicate Tabs…**: groups by normalized address. The selected tab stays, else a pinned one, else the most
  recently used. Pinned tabs and the split partner are never offered. Always asks first; closed tabs go to the Archive.
* **Saved sessions**: "Save Space as Session…". Restoring *adds* tabs: nothing is closed or replaced, the selected tab
  stays selected, and pages already open in the target Space are skipped (the API can also reopen everything).
  Tabs return to their original Space when it still exists in the same profile; otherwise the current Space.
  Pinned state is not restored (they come back as ordinary tabs).

## Developer Mode

Settings › Developer (on by default). Off removes the Developer menu and context menu and makes pages not
inspectable.

| Shortcut | Action |
|---|---|
| ⌥⌘I | Web Inspector |
| ⌥⌘U | View Page Source |
| ⌥⌘J | JavaScript console panel |
| ⌥⌘L | Navigation diagnostics |
| ⌥⌘V | Viewport tools |
| ⇧⌘A | Search open tabs |

* **Web Inspector.** Pages are `isInspectable` (macOS 13.3+), so right-click › *Inspect Element* and Safari's
  Develop menu work. WebKit has no public call that opens the inspector window, so the **Open Web Inspector**
  action uses WebKit's own `_inspector` selector after checking that it exists; if it does not, ArcX says to use
  Inspect Element instead. *Not verified on a real Mac in CI* (the inspector window is not testable headless).
* **Navigation diagnostics** lists what `WKNavigationDelegate` reports: start, server redirects, commit, finish,
  failure (with the error), content-process crash, web view created/released, plus start→commit/finish timing.
  It is **not** a network inspector: WebKit gives an app no per-request data. In memory only, last 300 events.
* **Console panel.** Runs one expression, only when you press Run (⌘↩), in the page's own JavaScript context.
  Output is shown, not stored. The Web Inspector console is the full console. No native API is exposed to pages.
* **Source.** The page's main resource as loaded, taken from WebKit's web archive (not a re-download, not the DOM).
* **Viewport.** Presets and custom sizes resize the page area (clamped to the window, with the real size shown) and
  *Reset to Normal* restores it. It is **not device emulation**: user agent, touch, pixel density and `@media`
  hover/pointer features are those of this Mac.
* **Page context menu › Developer**: Open Web Inspector, Reload, Hard Reload, View Page Source, Copy Page URL,
  Copy Title and URL, Open Page in New Tab / Split View, Clear Data for This Site… (confirms; this profile's
  records for the domain only), Diagnostics. Items that cannot apply (no web page) are hidden. Link and image
  addresses use WebKit's own *Copy Link* / *Copy Image Address* items, which are already in that menu.

## Manual checklist (needs a real Mac)
1. ⇧⌘B: layout at 760 pt wide, full screen, light and dark system appearance; Reduce Motion on (no pulsing dots).
2. Settings › Briefing › Calendar on → macOS prompt → events appear; deny → "Access is off" message.
3. Add a real feed (e.g. a blog's `/feed`), refresh, open an article in a new tab, save one to the queue.
4. Right-click a page › Developer › Open Web Inspector; ⌥⌘I; Safari › Develop › ArcX.
5. Restore a session twice; confirm no duplicates and no closed tabs.
6. Clear Data for This Site while signed in somewhere; confirm sign-out and that another profile is untouched.

## Reading tools

- **Summarise This Page** (Tools, ⌥⌘S): three short points about the current page, from the model set
  up in Settings › Focus (Llama on this Mac by default; a cloud model only if you turned one on and
  gave it a key). The page's text is sent only when you ask, and the panel says which model was used.
  Summaries are cached for the session, so asking again costs no model call. Save as Note keeps one.
- **Copy Citation** (Tools, ⌥⌘C): copies a citation for the current page in MLA 9, APA 7 or Harvard,
  using the page's author, date and site tags. It is pasted with italics into Pages, Word and Google
  Docs. ⌥⌘C repeats the last style picked from Copy Citation As. Check pages with no author or date.
- **Allow Ads on This Site** (Tools): turns ad and tracker blocking off for one site that breaks with
  it on. Settings › Privacy lists those sites with Block Again.
