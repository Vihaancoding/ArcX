# Wren motion guide

How things move on the Wren site, so later changes keep the same feel.

## Brand
- **Feeling:** calm, quick, private, handmade.
- **Look:** flat backgrounds, one purple accent (`#6F51FB`), Geist type, Space colours purple (Home), green (Work), orange (Study).
- **Never:** invented numbers, reviews or features. Animations show only things Wren really does. The pages inside the hero window are made up sites (Saltbox Kitchen, Trailhead Atlas, Parcel docs, Tidewater Review), not real ones.

## Rules
1. One thing moves at a time.
2. One curve everywhere: `cubic-bezier(0.22, 1, 0.36, 1)`. 500 ms for position, 300 ms (never under 200 ms) for hover colour and opacity.
3. Animate only `transform` and `opacity`.
4. Nothing flashes; typing and key presses are the only instant changes.
5. `prefers-reduced-motion`: the hero shows one still frame (`STILL` in `hero.js`), reveals become a plain fade, the tagline is shown at full colour.
6. Pause anything off screen or in a hidden tab.

## Hero loop (12 s, `docs/hero.js`)
A tiny timeline: each element has keyframes `[time, value]` for `x`, `y` (em), `s` (scale) or `o` (opacity), eased with the base curve; `'step'` jumps instead. Every value is a function of time, so the loop is seamless as long as each track ends where it starts (`__wrenHero.loopGap()` lists any that do not). `__wrenHero.seek(t)` freezes any moment for screenshots.

| Time | Beat |
|---|---|
| 0 to 0.5 s | Rest: Home Space (purple), recipe page. |
| 0.5 to 4.5 s | **⌘T** keycaps press, the command bar rises, suggestions, "ridgeback loop" is typed, results replace suggestions, **return**, the trail map opens and its tab slides in at the top of the sidebar. |
| 4.5 to 7.4 s | The cursor clicks Work, then Study. The window colour crossfades and the sidebar and page swipe left together. |
| 7.4 to 10.8 s | **⌥⌘S**: the article dims, the Summary panel slides in with "On your Mac", three points arrive one by one. |
| 10.8 to 12 s | Click Home, swipe back, cursor returns to rest. Home was reset at 6.2 s while off screen, so the last frame equals the first. |

The captions under the window follow the beats (all three visible on desktop, one at a time on phones).

## Sizing
Everything in the window is in `em`; `.stage` sets `font-size: min(100cqw, 1080px) / 60`, so the whole window scales with its container and never causes horizontal scroll or layout shift.

## Page
- Sections rise 32 px and fade in over 700 ms, once (`IntersectionObserver` in `site.js`).
- Tagline: words go from 30% to full opacity one at a time as it scrolls in (a scroll listener throttled with `requestAnimationFrame`).
- Mobile menu: full height panel, links arrive 60 ms apart, the toggle lines turn into a cross.
