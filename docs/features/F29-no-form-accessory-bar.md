# F29 — No form bar above the keyboard

| | |
|---|---|
| **Status** | spec 2026-12-05; built, its L1 test passes and is shown to fail (2026-12-06); full L1 run and device checks owed (§9.3) |
| **Requested** | 2026-12-05, by Olof, on the iPhone Duo: the keyboard "is oversized and takes a lot of screen estate" (third screenshot). Asked: remove WebKit's ‹ › ✓ bar above the keyboard in the dashboard. |
| **Touches** | App/Browser (the web view's class), L1 |
| **Testers** | No ‹ › ✓ bar above the keyboard when typing in the dashboard |

## 1. Why

When a field in the page has focus, WKWebView puts its form accessory bar
(‹ previous, › next, ✓ done) between the page and the keyboard. On the Duo
the owner's screenshot shows it at about 45 pt (y 870–945 of 1568 px at 3x
is 25 pt of bar plus its glass margins; the band from the composer's status
row to the prediction row is 45 pt). It sits on top of a keyboard that
already takes 40 % of the screen.

The bar does nothing useful here. The dashboard has one text field on
screen at a time, the chat composer, so ‹ and › have nowhere to go. ✓ is
the only thing on it that does anything (it blurs the field).

Nothing in the app suppresses the bar today. The only keyboard code is
`AppBarController` (holds F15's app bar still while the keyboard is up,
`App/Browser/AppBarController.swift:52`), and L1's typing helper already
budgets for the bar: `typeInThePage` allows 0–120 pt between the page and
the keys, "the prediction row and WebKit's form bar (^ v ✓), 112 pt on the
iPhone 17" (`UITests/OfflineHarnessTests.swift`).

### 1.1 What the composer does about the keyboard (KiroCrew 0.7.1)

Read from the pinned bundle (`kiro_crew/static/dist/assets/App-*.js`):

- The composer is a `textarea` (`data-composer-input`), with no
  `inputmode` or `enterkeyhint`. Enter sends by default (`sendOnEnter:
  "enter"`), on touch devices too. Sending keeps focus.
- **The page never blurs it on a phone.** The only `blur()` aimed at the
  composer runs on a hardware-keyboard chat switch. Escape blurs nothing,
  and neither does scrolling the list. On touch devices the page also skips
  auto-focus (`(pointer: coarse)`).
- The viewport is `interactive-widget=resizes-content, viewport-fit=cover`,
  and the root is `h-dvh`. Nothing reads the keyboard inset. The
  `visualViewport` listener only places popovers.

So today the ✓ is the **only explicit** way to put the keyboard away. Taking
the bar away leaves what WebKit itself does: a tap on the page outside the
field moves focus off it and the keyboard goes down. §4.2 makes that a
tested property rather than an assumption.

### 1.2 The strip under the composer (noted, not fixed here)

In the screenshot, chat text shows through a strip about 10 pt tall
between the composer card's bottom edge and the "Conductor mode" status
row. The text is cut off by the card. Findings, §9.2.

## 2. What the owner sees

Working:

- Tap the composer and the keyboard comes up with its prediction row, and
  nothing between that row and the page. The page ends at the top of the
  prediction row, and the composer sits about 45 pt lower on the Duo.
- Tap anywhere in the page outside the composer (the messages, the
  header) and the keyboard goes down. Sending doesn't put it away, the same
  as before.
- iPad: no visible change. iPad's keyboard has no form bar, only its
  shortcuts row. With a hardware keyboard, the system's small floating
  bar stays as it is.

Failing:

- If a WebKit update stops honouring the override (§4.1), the bar comes
  back. That's cosmetic and nothing breaks. L1 catches it: the control run
  and the real run measure the same height (§6).
- If a tap outside stops blurring the field, the keyboard can only be put
  away by leaving the page (Settings, app switch). L1's dismiss step catches
  that. §4.2 has the fix to apply then.

## 3. Non-goals

- The keyboard's own size (the Duo's "oversized" keyboard is the system's)
  and its prediction row: both are iOS's, and the row is the user's setting.
- The strip under the composer (§1.2, §9.2): reported, not fixed.
- The share-sheet extension and `PopupCatcher`'s off-screen web view: no
  fields are ever focused there.
- Our own native text fields (Settings, sign-in). They have no form bar.

## 4. Design

### 4.1 The web view's class

New `App/Browser/DashboardWebView.swift`:

```swift
final class DashboardWebView: WKWebView {
    /// -UITestKeepFormBar: L1's control, the bar as WebKit draws it.
    var keepsFormBar = false
    override var inputAccessoryView: UIView? {
        keepsFormBar ? super.inputAccessoryView : nil
    }
}
```

`BrowserViewModel.makeWebView` (`App/Browser/BrowserViewModel.swift`,
`let view = WKWebView(frame:configuration:)`) constructs a
`DashboardWebView` instead, and sets `keepsFormBar` from
`TestHooks.flag("-UITestKeepFormBar")` with a log line, as F24's and F25's
controls do.

Why this and not the other ways:

- **Public API.** `inputAccessoryView` is `UIResponder`'s, documented as
  overridable. WebKit's first responder is the private `WKContentView`
  inside the web view, not the `WKWebView`. But since iOS 13 the content
  view asks its web view (`-[WKContentView inputAccessoryView]` returns
  `[_webView inputAccessoryView]`), and `WKWebView`'s own implementation
  returns the form bar. A subclass that returns nil removes the bar, with
  no class names, no runtime swaps and no SPI.
- **Not the content-view class swap** (find the `WKContent*` subview,
  `objc_allocateClassPair` a subclass that answers nil, `object_setClass`;
  Capacitor's `hideFormAccessoryBar`). It names a private class, and it
  breaks silently if WebKit renames it or adds a second content view
  (as it does for PDF). **Fallback only**: if L1 shows the bar survives
  the override on some iOS, switch to the swap in the same file, keeping
  the flag and the test.
- **Not `_WKInputDelegate` / `_WKFormInputSession.accessoryViewShouldNotShow`.**
  SPI, which review can reject.
- No public WKWebView setting for this exists as of the iOS 27 SDK
  (`WKWebViewConfiguration`, `WKPreferences`, `WKWebpagePreferences` checked).
- Not `inputAssistantItem`: that is the iPad shortcuts row and the
  prediction row's leading and trailing groups, not this bar.

Selects and date inputs: since iOS 16 an iPhone `<select>` opens a menu,
and date inputs open a popover. Neither needs the bar's ✓. The dashboard
has neither in its chat path.

### 4.2 Putting the keyboard away

No code. WebKit blurs the focused element when a tap lands outside it, on
content that isn't focusable. L1 asserts this on both probe pages: the
fake's body text, and the shell probe's plain rows inside an inner scroller.
The shell probe is the KiroCrew shape, and its rows have no click handlers,
the worst case for a synthetic click.

If that step ever fails, the fix is native and stays out of the page: set
`scrollView.keyboardDismissMode = .interactive`. A page-script `blur()` on
an outside `touchstart` would be the last resort, because it acts inside
the dashboard's own world.

**Invariants this must not break** (`../../app/AGENTS.md`): the split
tunnel, `allowFailover`, ATS, D1, R16. None is touched: this is the view's
class and nothing else. The content rule list, the page scripts and the
hand-off path are installed on the configuration, which is unchanged.

## 5. State and migration

Nothing persisted.

## 6. End-to-end tests

| Test | Suite | Asserts | Shown to fail by |
|---|---|---|---|
| `testFocusingAFieldShowsNoFormBar` | L1 | Control run (`-UITestKeepFormBar`, fake page): the bar's buttons are there between the page and the keys, so the instrument sees a bar when there is one. Then on the fake page and on the shell probe: tap the field, keyboard up; **none** of the bar's buttons (Previous / Next / Done) is between the page's bottom edge and the keys; and the page-to-keys gap is at least 30 pt smaller than the control's. Then a tap on the page outside the field puts the keyboard away. | The control half fails on every run if the instrument goes blind. The real half fails with `DashboardWebView`'s override reverted (§9). |
| `testTypingInThePageKeepsItOnScreen` and the typing half of `testNothingOfOursSitsOnThePageAndSettingsIsReachable` | L1 | Unchanged: the page still ends just above the keyboard's bars and is never padded twice. The 0–120 pt budget still holds with the bar gone. | as before (F13) |

### Device check

1. iPhone Duo, portrait: open a session, tap the composer. Nothing between the keyboard's prediction row and the page. Tap a message: the keyboard goes down.
2. iPhone Duo, landscape: the same. The composer stays visible above the keyboard.
3. iPhone: the same in portrait, and Settings' own text fields unchanged.
4. iPad with a hardware keyboard: tap the composer. Typing works, and the system's small bar at the bottom is as before. Detach the keyboard (or turn it off) and the on-screen keyboard shows its shortcuts row and no ‹ › ✓ bar.
5. While on the Duo with the keyboard up, look at the strip between the composer card and the "Conductor mode" row (§9.2). Is chat text still visible through it? (owner only)

## 7. Acceptance criteria

- L1 `testFocusingAFieldShowsNoFormBar` passes, its control half included.
- L1 passes in full (`scripts/test-offline.sh`), the count named in §9.
- `make test-policy` passes.
- The four device checks in §6.

## 8. Open questions and owner actions

- **Unblock the simulators:** `sudo xcodebuild -runFirstLaunch` (or open
  Xcode 27.2 once and let it install its components). Until then no
  simulator suite runs on this host (§9.1).
- Device checks §6.
- §9.2's strip. If it's still there after this change, it belongs upstream or
  to F13.

## 9. Log

### 9.1 Building, 2026-12-05

- `DashboardWebView` and the `-UITestKeepFormBar` control as in §4.1.
  `testFocusingAFieldShowsNoFormBar` as in §6. `build-for-testing`
  (Testing configuration) succeeds.
- `make test-policy`: every group passes except two timing checks in the
  loopback stall tests (`within the bound + 100 ms`, 0.418 s and 0.436 s
  against 0.4 s, twice). Those tests compile only
  `App/Network/LoopbackHealth.swift` and their own script, which this change
  doesn't touch. Pre-existing, or host load.
- **No simulator run yet.** Xcode 27.2 (installed 2026-10-29) needs
  CoreSimulator 1174.21, but the host still has 1171.7 (2026-09-20).
  `xcodebuild` reports "CoreSimulator is out of date… Simulator device
  support disabled", `simctl` hangs, and `xcodebuild -checkFirstLaunchStatus`
  exits 69. Every simulator suite is blocked until
  `sudo xcodebuild -runFirstLaunch` (owner action, §8).
- Owed once simulators work: (1) `testFocusingAFieldShowsNoFormBar` on one
  slot, with the measured gap and bar labels recorded here. If the control
  half finds no buttons, correct `formBarLabels` from its screenshot.
  (2) The fail demo: the override changed to `super.inputAccessoryView`, and
  the real half must fail. (3) L1 in full. (4) `scripts/l1-durations.txt`
  refreshed with the new test.

### 9.2 The strip under the composer

**Verdict: most likely ours (the embedding: the web view's frame, its
insets, or WebKit's scroll on focus), not KiroCrew's CSS. Not yet
measured.** Read from the pinned 0.7.1 bundle (`App-*.js`):

- The status row ("<mode> · <repo> · <branch> · 5% · ~49K/1M") is in 0.7.1.
  It sits inside `.input-area`, directly under the card, 4 px apart
  (`pt-1`). The mode name comes from the gateway at runtime.
- `.input-area` has no background, but it sits in flow at the bottom of the
  chat column, which is opaque (`bg-bg … overflow-hidden`). The message
  scroller is above it in flow, with no negative margin, absolute or sticky
  positioning, or scroll-padding. The only overlaps are above the card: a
  26 px fade over the list, and the queued and sub-agent rows (11 px).
- Nothing runs on composer focus that moves layout. No `visualViewport.height`,
  no keyboard-inset CSS. `innerHeight` only clamps the drag-to-resize height
  and places the attach popover.

So in the pinned CSS, nothing can show message text between the card and the
row. Something outside the page's layout must be offsetting what WebKit
paints: the web view resizing for the keyboard (F13) while WebKit also
applies its own keyboard scroll, or a frame where the two disagree. Next step,
not part of F29: a session-suite screenshot with the composer focused, on
the real bundle, before and after F29. Then compare `scrollView.contentOffset`
and the web view's frame with the page's `innerHeight` and `scrollY` at that
moment. Device check 5 (§6) asks whether the owner still sees it once the
bar is gone.

### 9.3 First simulator runs, 2026-12-06

After `sudo xcodebuild -runFirstLaunch`, on pool slot 1 (iPhone 17, iOS 27.0):

- **The public-API override removes the bar.** No fallback needed.
  `testFocusingAFieldShowsNoFormBar` passes (1 test, 0 failures, 36.3 s):

  | run | web view frame | keys top | gap | bar buttons |
  |---|---|---|---|---|
  | page, control (`-UITestKeepFormBar`) | 0, 106, 402×372 | 590 | 112 pt | Previous (21, 493), Next (75, 493), Done (341, 493), each 40×38 |
  | page | 0, 106, 402×440 | 590 | 44 pt | none |
  | shell | 0, 62, 402×484 | 590 | 44 pt | none |

  The bar costs 68 pt on the iPhone 17. What remains (44 pt) is the
  prediction row. The tap outside the field put the keyboard away in all
  three runs (§4.2 holds).
- **The instrument was fixed first.** The first run failed at the bar-button
  scan, not on the bar: walking `app.buttons.allElementsBoundByIndex` reaches
  the keyboard's keys, which XCUITest types as Button in the query and Key in
  the snapshot ("No matches found for Element at index 15"). The scan now
  queries only the bar's labels (`label IN formBarLabels`).
- **Fail demo.** With the override changed to `super.inputAccessoryView`, the
  real half fails:
  `OfflineHarnessTests.swift:1629: XCTAssertTrue failed - page: no form bar
  above the keyboard: FORM-BAR page: webViewFrame=(0.0, 106.0, 402.0, 372.0)
  keysTop=590.0 gap=112.0 barButtons=["Previous …", "Next …", "Done …"]`.
  Restored afterwards.
- **`make test-policy`**: every group passes except the loopback stall
  timing check, as in §9.1 (1 of 21, `within the bound + 100 ms`, 0.444 s on
  an idle host). That group stops make, so the nine groups after it were run
  by hand: all pass. One of them was broken by F29:
  `test-browser-view-model.sh` compiles `BrowserViewModel.swift` from a file
  list that lacked `DashboardWebView.swift`. It now has the file (40/40).
- `scripts/l1-durations.txt` has the new test (36.3 s, from the single run).
- **Not run: L1 in full, and §9.2's gap measurement.** The iOS 27.0 runtime
  dropped out of CoreSimulator between the single runs and the full suite.
  `simctl list runtimes` is empty and every device, the pool's included,
  reads "runtime profile not found". `simctl runtime list` still says the
  image is Ready, with two cryptex mounts of the same runtime. Restarting
  CoreSimulatorService didn't bring it back. Owed once it is back:
  `scripts/test-offline.sh --build`, and §9.2's session-suite screenshot.
