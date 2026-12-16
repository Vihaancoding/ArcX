# ArcX for Windows (scaffold)

WinUI 3 (C#) shell around **WebView2**, the Edge/Chromium engine that ships with Windows 11.
No browser is bundled: every tab shares the system's WebView2 runtime and one browser process group.

What's in:
* Arc-style sidebar: nav row, URL pill, one tab list with pinned tabs on top, new tab button
* One `WebView2` environment for all tabs; only the selected tab's view is in the visual tree
* Background tabs: `MemoryUsageTargetLevel.Low` + `TrySuspendAsync()`; after 5 idle minutes the
  WebView2 is closed entirely (tab keeps URL/title and is recreated on click)
* Session saved to `%LocalAppData%\ArcX\session.json` and restored lazily
* Ctrl+T / Ctrl+W / Ctrl+L / Ctrl+R

Import: bookmarks, history and (optionally) passwords from Chrome, Edge, Brave, Vivaldi and Chromium (read-only;
cookies are not imported; Chrome 127+ app-bound "v20" passwords can only come in via CSV). Passwords are stored DPAPI-encrypted per Windows user (passwords.bin). Bookmarks: Ctrl+D or the star stars a page; the library button opens them.

Not yet ported from the macOS app: Spaces, profiles, split view, command bar, content blocking,
autofill and save-password prompts, passkeys (Windows Hello), CSV import, downloads UI, permissions UI, Arc import, briefing, screen time.

## Build (on Windows, .NET 8 SDK + Windows App SDK runtime)

```powershell
dotnet build ArcXWin/ArcXWin.csproj -c Debug -p:Platform=x64
```

The `ArcX Windows build` GitHub Action builds x64 and ARM64 and uploads the exe as an artifact.
This scaffold has not been compiled yet; the first CI run may need small fixes.

## Running it

Download the `ArcX-Windows-x64` (or `ARM64`) artifact from the latest `ArcX Windows build` run,
unzip, and run `ArcX.exe`. It is self-contained (no Windows App SDK install); it only needs the
Edge WebView2 Runtime, which Windows 11 and current Windows 10 already have.

Also in: favicons, load bar, address suggestions from history and bookmarks, history recording,
save-password prompt and autofill (https only), fullscreen video, Ctrl+T/W/L/D/Tab/1-9 working inside pages,
sized popups (sign-in windows) handled by WebView2. Chromium's own find (Ctrl+F), zoom, print and
DevTools (F12) work as usual.
