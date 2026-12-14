# Wren motion guide

The rules every animation on the Wren site follows, so changes later keep the same feel.

## Brand
- **Feeling:** calm, quick, private, handmade.
- **Look:** soft lavender surfaces, one purple accent (`#6F51FB`), rounded corners, plenty of space, the system font.
- **Voice:** plain and a little warm. No hype.
- **Never:** invented numbers, fake reviews or fake browsing data. Animations show only things Wren really does.

## Rules
1. One idea moves at a time; never the whole screen at once.
2. Motion explains the product. Nothing moves just to show off.
3. Soft ease-out curves, 250 to 600 ms per move.
4. Nothing flashes. No loop is shorter than a couple of seconds.
5. Honour `prefers-reduced-motion`: show one still frame, no animation.
6. Pause everything that is off-screen or in a hidden tab.

## Hero loop (14 seconds, `docs/index.html`)
| Time | Scene |
|---|---|
| 0–2 s | Empty window; the arch mark draws itself in. |
| 2–5 s | Tabs slide into the sidebar; two pin. |
| 5–8 s | **⌘T** presses, the command bar opens and types a search, the page changes. |
| 8–11 s | The window moves between three Spaces and the whole tint shifts (purple, green, orange). |
| 11–13 s | A private tab appears dark, then dissolves with no trace. |
| 13–14 s | Everything settles back to the first frame so the loop has no jump. |

Timings are percentages of one 14 s CSS animation (`@keyframes` in `docs/index.html`). Change the duration in one place per element and keep the percentages.

## Card loops
- **Spaces:** a ring moves between three coloured chips.
- **Private tabs:** a dark tab appears and dissolves.
- **Summarise:** lines of text fold away and three points appear with an "On your Mac" chip.

## Edge cases
- **Reduce Motion:** a still window; first Space ring highlighted; no private tab or command bar.
- **Phones:** the window scales down (all sizes are in `em`); no horizontal scroll.
- **Dark mode:** the same timing with the dark palette.
- **Battery:** an `IntersectionObserver` pauses each animation off-screen, and when the tab is hidden.
