# ArcX launch video — plan

**Format:** 1080×1920, 30 fps, 20.0 s, H.264, silent (add trending audio in-app when posting).
**Tone:** confident, a bit cheeky. **Brand purple:** #6F51FB. Space colours are the app's own palette (#7C5CFF, #2EB8E6, #FF8A3D…).
All pages are placeholders (“Example Article Title”, example.com). No real browsing data, no numbers, no reviews.

| Time | Scene | On-screen copy | Grounded in |
|---|---|---|---|
| 0.0–2.5 | Hook | Coming from Arc or Dia? Want fast. Want private. Want it to just feel like a Mac app. Meet ArcX. | README: stock WKWebView, native app |
| 2.5–5.0 | Spaces + pinned | Spaces with their own colour | Space.palette, sidebar tint, pinned tabs |
| 5.0–7.6 | Command bar ⌘T | One bar to find anything | Groups: Tabs, Spaces, Bookmarks, History, Commands |
| 7.6–10.0 | Private tab ⇧⌘N | Private tabs never get saved | README: not in session.json/History/Archive; indigo Private group + badge |
| 10.0–13.4 | Summarise ⌥⌘S | Summarise it. On your Mac. | README: Ollama on 127.0.0.1 by default; 3 points; Copy / Save as Note / Regenerate; “on this Mac” |
| 13.4–15.4 | Copy Citation ⌥⌘C | Cite it in one keystroke. MLA, APA or Harvard. | Citation.swift styles |
| 15.4–16.9 | Import | Bring your stuff. Import from Arc and Dia. | ArcImporter, DiaImporter |
| 16.9–18.2 | Auto-hide + split | Sidebar hides. Split view shows up. | README: auto-hiding sidebar, split view |
| 18.2–20.0 | End | ArcX — A native Mac browser. github.com/Vihaancoding/ArcX/releases | |

## Things to know before posting
- **Private tabs and Dia import live on branch `m14/eager-thompson-kl8pww`, not `main`.** Make sure the release you link to includes them.
- Summaries are local only *by default*. Anthropic's API is an opt-in in Settings, so the video says "local model by default", not "never leaves".
- Dia import = bookmarks, history, passwords (per DiaImporter). It does not bring over Dia's spaces or tabs, so the video doesn't claim that.
- The UI is a faithful re-creation in HTML, not a screen recording (no macOS here). Layout, labels, shortcuts and colours follow the source. Swap in real captures if you want pixel-exactness.
- Citation text in the video is placeholder, not output of the app.
- Keep key content inside y 250–1500 (platform UI safe zone) — already done.

Source: `video-source/index.html` (deterministic; `render(t)` draws any frame).
