# ArcX launch video — plan

**Format:** 1080×1920, 30 fps, 20.0 s, H.264 + AAC. Original synthesised score and SFX (see Audio).
**Tone:** confident, a bit cheeky. **Brand purple:** #6F51FB, used as a solid field. Space colours are the app's own palette (#7C5CFF, #2EB8E6, #FF8A3D…).
All pages are placeholders (“Example Article Title”, example.com). No real browsing data, no numbers, no reviews.

| Time | Scene | On-screen copy | Grounded in |
|---|---|---|---|
| 0.0–2.5 | Hook | Arc? Dia? Fast. Private. Actually Mac. | README: stock WKWebView, native app |
| 2.5–5.0 | Spaces + pinned | Spaces, colour-coded. | Space.palette, sidebar tint, pinned tabs |
| 5.0–7.6 | Command bar ⌘T | One bar. Finds anything. | Groups: Tabs, Spaces, Bookmarks, History, Commands |
| 7.6–10.0 | Private tab ⇧⌘N | Private means never saved. (Not to history. Not to disk.) | README: not in session.json/History/Archive; indigo Private group + badge |
| 10.0–13.4 | Summarise ⌥⌘S | Summaries stay on your Mac. (Local model by default.) | README: Ollama on 127.0.0.1 by default; 3 points; Copy / Save as Note / Regenerate; “on this Mac” |
| 13.4–15.4 | Copy Citation ⌥⌘C | Citations, no crying. (MLA, APA or Harvard.) | Citation.swift styles |
| 15.4–16.9 | Import | Moving in? Bring the lot. (Arc and Dia bookmarks, history, passwords.) | ArcImporter, DiaImporter |
| 16.9–18.2 | Auto-hide + split | Sidebar hides. Split view shows. | README: auto-hiding sidebar, split view |
| 18.2–20.0 | End | ArcX — A native Mac browser. github.com/Vihaancoding/ArcX/releases | |

## Things to know before posting
- **Private tabs and Dia import live on branch `m14/eager-thompson-kl8pww`, not `main`.** Make sure the release you link to includes them.
- Summaries are local only *by default*. Anthropic's API is an opt-in in Settings, so the video says "local model by default", not "never leaves".
- Dia import = bookmarks, history, passwords (per DiaImporter). It does not bring over Dia's spaces or tabs, so the video doesn't claim that.
- The UI is a faithful re-creation in HTML, not a screen recording (no macOS here). Layout, labels, shortcuts and colours follow the source. Swap in real captures if you want pixel-exactness.
- Citation text in the video is placeholder, not output of the app.
- Keep key content inside y 250–1500 (platform UI safe zone) — already done.

Source: `video-source/index.html` (deterministic; `render(t)` draws any frame).

## Look (v2)
Redesigned after v1 read as generic AI output (dark gradient, glow blobs, gradient-text logo, emoji icons, tiny UI).
Reworked against the Impeccable design skill's craft floor (used as guidance only; none of its code was run):
solid #6F51FB field, cream display type in Bricolage Grotesque (OFL, bundled in `video-source/fonts/`), masked line reveals with exponential ease-out,
drawn SVG icons, light-mode app at real 13 px proportions scaled up, app bleeding off the bottom edge, flat offset shadows, no gradient text.

## Audio
Fully synthesised in `video-source/make_audio.py` (numpy, no samples, no third-party music, so nothing to license). 120 bpm, A minor (Am–F–C–G–Am).
Sparse kick pulse and riser in the hook, beat drops as the app rises at 2.0 s, plucked arp + bass + hats, clap from 6 s, impact on the end card at 18.3 s.
SFX are timed to the visuals: line-reveal whooshes, keycap ticks, typing ticks, a low thunk when the private tab locks in, pings on the three summary points,
a chime on "Citation copied", blips on the imports finishing. Mastered to about -15 LUFS, true peak under -2 dB. Re-run with `python3 make_audio.py audio.wav`, then mux.
You can drop a licensed/trending track in-app over the music bed if you prefer; the SFX stand on their own.
