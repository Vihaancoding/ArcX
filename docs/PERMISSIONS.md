# Website permissions in ArcX

## How each permission works

| Permission | Request path | Gate | System check | Status |
|---|---|---|---|---|
| Camera, microphone | `getUserMedia` → `WKUIDelegate.requestMediaCapturePermissionFor` → `PermissionCoordinator` | ArcX prompt or saved choice (profile + origin) | `AVCaptureDevice` status/request | Needs manual verification on a Mac |
| Location | page shim wraps `navigator.geolocation` → `PermissionBridge` → `PermissionCoordinator` | ArcX prompt or saved choice | `CLLocationManager` status (read only) | Needs manual verification; WebKit then applies its own checks |
| Notifications | page shim replaces `Notification` → `PermissionBridge` → `UNUserNotificationCenter` | ArcX prompt or saved choice | `UNUserNotificationCenter` authorization | Needs manual verification; delivered only while the page is loaded |
| Screen sharing | `getDisplayMedia` shim → `PermissionBridge` → `ScreenShareCoordinator` (ScreenCaptureKit) | macOS sharing picker, every time; only "Block" is saved | picker carries the consent | Needs manual verification |
| Clipboard (read) | `navigator.clipboard.read/readText` shim → `PermissionCoordinator` → `NSPasteboard` | ArcX prompt or saved choice | none (see limits) | Needs manual verification |
| Downloads | `WKDownloadDelegate` → `~/Downloads` | none (not a permission) | sandbox `files.downloads.read-write` | Pre-existing |
| File selection | `runOpenPanelWith` → `NSOpenPanel` | user picks files | sandbox `files.user-selected.read-write` | Pre-existing |

Nothing is requested at launch. macOS prompts appear the first time a site that you allowed needs the device.

## Limitations (not faked in the UI)

- **Screen sharing:** WebKit has no public API for `getDisplayMedia` in a third-party `WKWebView`, so ArcX replaces it in the page. Video only (no system or tab audio), about 10 fps, at most 1280 px wide, frames pass through JPEG and a canvas, so expect lower quality and some CPU cost than Safari. Sites that need audio or high frame rates will be limited. The sharing indicator and "Stop sharing" come from macOS.
- **Clipboard:** reading is gated by ArcX and then served from `NSPasteboard` (text and HTML only, no images). Writing from a page (copy buttons) is handled by WebKit and needs a click; ArcX does not gate it. Pages that read the pasteboard outside `navigator.clipboard` (paste events) are WebKit's and unchanged. macOS 15.4+ may add its own pasteboard-access alert; not verified.
- **Notifications:** no push when the page is closed (no Web Push for third-party apps here). The `Notification` and geolocation gates are JavaScript wrappers: they are a user-facing gate, not a boundary against a hostile page.
- **Persistence:** only explicit "Remember my choice" answers are saved (`sitepermissions.json`, per profile). "Allow" without remembering lasts until ArcX quits. macOS's own decisions are never stored or overridden by ArcX. In private tabs nothing is remembered: a choice made there lasts only for that session and is never written to `sitepermissions.json`.
- Background tabs have no window to show a prompt in, so their requests are refused rather than granted.
- Needs a signed build to see macOS prompts attribute to ArcX; "Sign to Run Locally" works.

## Manual verification checklist

Use `https://webcamtests.com` / `https://meet.jit.si` (camera, mic), `https://www.gps-coordinates.net` (location), `https://web-push-book.gauntface.com/demos/notification-examples/` (notifications) or any page calling `Notification.requestPermission()`.

1. **Camera + mic call:** open a Jit.si room → prompt "wants to use your camera and microphone" → Allow (remember on) → macOS prompts once → video and audio work. Reload: no ArcX prompt; works.
2. **Deny:** Don't Allow with remember on → page reports denied; reload: no prompt, still denied. Site Permissions shows "Blocked".
3. **Change later:** Site Permissions › set Camera to Allow/Ask/Block; while on a call set to Block → the camera stops.
4. **System denied:** turn ArcX off in System Settings › Privacy › Camera → allow a site → ArcX explains and offers Open System Settings; popover shows the orange warning. Turn it back on → works without restart of the site.
5. **Navigation during a prompt:** trigger a prompt, then navigate/redirect/close the tab → prompt disappears, request denied, no stale grant. Trigger two requests quickly → prompts appear one at a time.
6. **Tabs / Spaces / Profiles:** allow site A in profile 1; open A in a Space on profile 2 → asks again. Site B on profile 1 asks. Switching tabs/Spaces shows each tab's own state.
7. **Notifications:** `Notification.requestPermission()` → prompt → allow → macOS prompt → `new Notification("hi")` shows a banner titled with the site; clicking it focuses the tab. Block → no banner.
8. **Location:** Allow → macOS Location prompt (first time) → position returned. Block → error code 1.
9. **Downloads:** click a download link → file appears in Downloads; duplicates get " 2".
9a. **Screen sharing:** on a meeting site click Share screen → macOS picker → choose a window → the site shows it; stop from the macOS control and from the site; Block in Site Permissions → request fails with NotAllowedError; navigate away mid-share → sharing stops.
9b. **Clipboard:** copy text elsewhere; on a page run `navigator.clipboard.readText()` after a click → ArcX prompt → text returned; Block → NotAllowedError; copy buttons still work.
10. **Restart:** quit and reopen ArcX → saved Allow/Block choices still shown; "Reset This Site" clears them.
11. **Delete profile:** its saved choices are gone.
