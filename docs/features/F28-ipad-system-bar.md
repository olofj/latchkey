# F28 — On iPad, the gateways and Settings live in the system's top bar

| | |
|---|---|
| **Status** | **spec**, research done 2026-11-16; no code. §8 has four decisions for Olof. The simulator prototype was not run (§9) |
| **Requested** | 2026-11-16, by Olof, testing on an iPad on iPadOS 26 in full screen: the top line is the system's ("20:18 Mon Nov 16 Latchkey … wifi battery"); below it Latchkey's app bar takes a full row (`box`, `chonk`, the dashed +, the gear); then KiroCrew's own header. "On iPad, can the gateway list, + and gear move up there, to save the row? iPhone stays as is." |
| **Revision** | none: iPhone is unchanged, and the iPad keeps every control it has today (§3) |
| **Touches** | `App/LatchkeyApp.swift` (scene `.commands`), new `App/Browser/GatewayCommands.swift`, `App/Browser/DashboardRootView.swift` (focused scene value; the hidden ⌘, / ⌘R buttons), `App/Browser/AppBar.swift` (window-control row, stage 2), L1 on an iPad, a host test |
| **Testers** | iPad: a Gateways menu in the menu bar (swipe down from the top) |

## 1. Why

On an iPad in full screen the top of the screen is three rows: the system's
status line, Latchkey's app bar (F15, F22, F25: [Dashboard] [chips] [Sign in]
[+] [mute] [gear], 44 pt), then the dashboard's header. On a 1024–1376 pt wide
screen the app bar is mostly empty, and the row it takes is page height.

The ask is to put our controls into the system's line. **That line is not
ours.** What iPadOS 26 allows instead was researched against the iOS 27.2 SDK
on this Mac (Xcode 27.2, 27B52), WWDC25 session 208 ("Elevate the design of
your iPad app") and Apple's iPadOS 26 deprecation note (TN3192):

| Mechanism | What iPadOS 26 allows | Evidence |
|---|---|---|
| Our controls in the status line (full screen) | **No.** The status bar is the system's. An app can hide it or set its style. It cannot add content to it. `UIStatusBarManager` is read-only | UIKit headers; no API exists |
| Hiding the status line | `.toolbarVisibility(.hidden, for: .statusBar)` (SwiftUI) / `prefersStatusBarHidden`. It frees about 24 pt, not a 44 pt row, and it takes the clock and battery away. Not measured on an iPadOS 26 device | SwiftUI `.statusBarHidden` is deprecated in favour of `toolbarVisibility(_, for: .statusBar)` |
| The iPad menu bar | **Yes.** "Every app on iPad is getting its own menu bar", revealed by a swipe down from the top edge or by moving the pointer there. It lists the app menu, the system menus, then the app's own menus. Built from SwiftUI `.commands` (`CommandMenu`, `CommandGroup`) or UIKit `UIMenuBuilder` / `UIMainMenuSystem` (iOS 26). Keyboard shortcuts come with it, and the ⌘-hold overlay lists them. It is hidden until revealed, so it is a second path, not the only path | WWDC25 208; `UIMainMenuSystem.h`; SwiftUI `commands` on iOS 14+ |
| Windowed mode and Stage Manager: title-bar items | No title-bar API on iOS. `TitleBarWindowStyle`, `windowToolbarStyle`, `.windowToolbar` and `WindowToolbarFullScreenVisibility.visible` are all `iOS, unavailable`. The window controls sit **inline at the leading edge of the app's navigation bar**, and the bar's items shift right to make room. An app with no navigation bar gets the controls over its content. Apps not updated for 26 get a "permanent safe area directly above your toolbar". Content clears the controls with SwiftUI `.containerCornerOffset(_:sizeToFit:)` / `GeometryProxy.containerCornerInsets`, or UIKit `UIView.LayoutRegion` with corner adaptation (all iOS 26) | WWDC25 208; SwiftUI/SwiftUICore swiftinterface; `UIViewLayoutRegion.h` |
| Navigation-bar toolbar placements | `topBarLeading`, `topBarTrailing`, `principal`, `title`/`subtitle`/`largeTitle` (26), `topBarPinnedTrailing` (iOS **27**). In windowed mode this row *is* the window-control row. In full screen it is a row below the status line, the same cost as our bar | SwiftUI swiftinterface |
| Window-control style | `UIWindowScene.WindowingControlStyle` `.automatic` / `.unified` / `.minimal` via `preferredWindowingControlStyle(for:)` (26). It chooses how the controls look, not what goes beside them | `UISceneWindowingControlStyle.h` |
| Reserved regions, bar layout regions | `UIViewReservedRegion` and `LayoutRegion.forBar(on:)` are iOS **27.1** and later. They are out of reach for an iPadOS 26 device | `UIViewReservedRegion.h`, `UIViewLayoutRegion.h` |
| Scene accessories | `UISceneAccessory` (27) is for external displays and camera capture. Unrelated | `UISceneAccessory.h` |
| `UIRequiresFullScreen` | Deprecated in iPadOS 26 and to be ignored in a future release. Latchkey does not set it, so it is resizable like any app | TN3192 |
| Our chips in KiroCrew's header row | **Not ours to control.** That row is the page's. Putting our controls in it means reading and changing its markup, which F15 §3 rules out: it is the coupling F9 and F15 learned from. Nothing here does it | F15 §3 |

So in **full screen** no API puts our controls into the system's row. The menu
bar is the one system surface that can carry the gateways, + and Settings. In
**windowed mode and Stage Manager** our row *can* share the row with the
window controls, and that does save a row.

**An iPad-specific question to answer first.** F15's bar is *absent* at rest:
a scroll up summons it, and it is shown at rest only on a page that cannot
scroll (F15 §9, revised). Olof's description has it on screen. Either he had
summoned it, or on this iPad the dashboard reports no scroll extent, and the
bar never leaves. That would be a bug in F15's extent report at tablet width,
and fixing it gives the row back in full screen most of the time, with no new
surface. Stage 0 (§4) measures which it is.

## 2. What the owner sees

Working, on iPad:

- **Menu bar.** A swipe down from the top (or the pointer at the top edge, or
  holding ⌘ on a keyboard) shows a **Gateways** menu after the system's menus:
  - one item per remembered gateway, sorted as the chips are (F22 §8 item 6),
    with its short name and a check on the one in use;
  - the state word as a subtitle ("answering", "not answering", "not on this
    tailnet"), from the last probe the chip row made;
  - ⌘1…⌘8 on the items, in that order (F22 remembers at most 8);
  - a divider, then **Find Gateways…** (⇧⌘G, §8 item 3), which opens the same
    sheet as the +.

  Choosing an item switches as one tap on its chip does. **Settings…** (⌘,)
  sits in the app menu, where every Mac and iPad app has it. The View menu
  gets **Reload** (⌘R) and **Mute Dashboard Sounds** (F25's toggle, checked
  when muted).
- **Windowed or Stage Manager** (stage 2). The app bar sits in the row with
  the window's controls: the controls on the left, then our chips, the + and
  the gear. No separate band sits above our bar. The page starts directly
  below the one row.
- **Full screen.** The status line stays as it is. The app bar keeps F15's
  rule: away at rest, summoned by a scroll up. §8 item 1 is whether the iPad
  goes further.

On iPhone nothing visible changes. ⌘, and ⌘R on a hardware keyboard keep
working, as now.

Failing:

- A gateway not on this tailnet is in the menu, disabled, with the subtitle
  "not on this tailnet". It is the chip's rule (F22 §2).
- The tailnet not up: every other item is disabled, "tailnet not connected".
- No gateway in use (first run, the picker): the Gateways menu shows only Find
  Gateways…, disabled, because the picker on screen already is that sheet.
  Settings… is disabled while a sheet is up. It must never present a second
  sheet over the token sheet (F4 §4.7).
- If the window-control row cannot be measured (stage 2's
  `containerCornerInsets` reports zero), the bar stays where it is today: a
  row below the safe area. Losing the saving must not cover the controls.

## 3. Non-goals

- **No controls in the status line, and no drawing over it.** There is no
  API for it, and faking one (an overlay at y = 0) would sit under the
  system's own text and gestures.
- **No change on iPhone.** No menu bar exists there. The scene's commands are
  registered on both idioms, but on iPhone they only carry the two keyboard
  shortcuts it already has.
- **The app bar is not removed on iPad.** The menu bar is hidden until
  revealed, and Apple says not to make it the only path. VoiceOver and Switch
  Control users keep the bar (F15 §4b). Removing it at rest in full screen is
  §8 item 1, not a default.
- **No navigation bar.** The dashboard stays `.toolbar(.hidden, for:
  .navigationBar)` (§5, alternative N).
- **Nothing in the page.** No reading or changing KiroCrew's header.
- **No probe for the menu.** The menu shows the chip row's last verdicts. It
  probes nothing when it opens. Opening a menu is not a reason to reach eight
  hosts, and SwiftUI gives no reliable "menu opened" signal anyway.
- No multi-window work. `WindowGroup` already allows more than one window on
  iPad. The commands act on the focused window (§4), and that is all.

## 4. Design

Staged. Stage 1 ships alone and is useful by itself. Stage 2 waits on stage
0's numbers.

### Stage 0 — measure (no product code)

On an iPad simulator (iPadOS 27 runtime) and on Olof's iPad (iPadOS 26), with
`-UITestReportSafeArea` (F9 §0.2), record each case below. Write the results
in §9 before stage 2 is designed in detail:

| Case | Record |
|---|---|
| Full screen, "Full Screen Apps" multitasking | window safe-area top; whether window controls show |
| Full screen, "Windowed Apps" multitasking | the same; `containerCornerInsets` |
| Windowed (resized), Stage Manager | the same; whether the system adds a band above our content (session 208's compatibility inset) or lays the controls over it |
| At rest on the real dashboard | whether the app bar is on screen untouched, and the page's last extent report (`AppBarRetraction.extent`) |

The last row is the F15 question in §1. If the bar is there at rest because
the extent reads zero at iPad width, that is a separate bug, fixed under F15
with its own test. It is not part of this spec.

### Stage 1 — the menu bar and its shortcuts

**`GatewayCommands.swift` (new, `App/Browser`).**

- `struct GatewayMenuItem: Equatable { origin, title, subtitle, isCurrent,
  isEnabled, shortcut: Int? }`, and `enum GatewayMenu { static func items(
  current:known:ready:carried:verdicts:) -> [GatewayMenuItem] }`. These are
  pure. The order is `GatewayChipState.order`, the title is
  `GatewayChipState.shortName`, and the subtitle and enabled state come from
  `GatewayChipState.other` / `.current`. This is the same table as F22 §4, so
  a chip and its menu item can never disagree. `shortcut` is the 1-based
  position, for positions 1…8 only.
- `final class GatewayCommandTarget` (`@Observable`, main actor). It is what
  one window publishes: `items`, `select(origin)`, `findGateways()`,
  `openSettings()`, `reload()`, `canPresent: Bool`.
- `extension FocusedValues { @Entry var gatewayCommands:
  GatewayCommandTarget? }`.
- `struct GatewayCommands: Commands`. It reads `@FocusedValue(\.gatewayCommands)`
  and declares:
  - `CommandMenu("Gateways")`: per item, a `Toggle` bound to `isCurrent` with
    a two-line label (title, subtitle), `.disabled(!isEnabled || isCurrent)`,
    and `.keyboardShortcut(KeyEquivalent(Character("\(n)")))` with the default
    ⌘. Then a `Divider()` and "Find Gateways…" with ⇧⌘G.
  - `CommandGroup(replacing: .appSettings)`: "Settings…", ⌘,.
  - `CommandGroup(after: .toolbar)` (the View menu): "Reload", ⌘R; then
    "Mute Dashboard Sounds" as a `Toggle` on `ChirpMute.muted`. It posts
    `ChirpMute.changed` exactly as `ChirpMuteButton` does, so F25's live path
    is reused, not copied.

  With no focused target, every item is disabled. The menu does not vanish:
  "hiding menu items is not recommended" (session 208).

**`LatchkeyApp`.** `WindowGroup { … }.commands { GatewayCommands() }`.

**`DashboardContent`.** It builds a `GatewayCommandTarget` from the same
inputs as `gatewayRow` (F22 §4) and publishes it with
`.focusedSceneValue(\.gatewayCommands, target)`:
- `select` is the chip's tap path, including the re-check of the rule;
- `findGateways` sets `showingGatewayPicker`;
- `openSettings` is `onSettings`.

The two hidden `Button`s that carry ⌘, and ⌘R today (the `.background` group
at the end of `DashboardContent`) are **removed**. The commands carry those
shortcuts now, on both idioms. Keeping both would register the same shortcut
twice.

**Verdicts.** `GatewayHealth` probes only while the chip row is on screen
(F22 §4), and §3 forbids a probe for the menu. So a menu opened with the bar
away shows the verdicts as of the bar's last appearance. Items with no
verdict show no subtitle rather than "checking". Nothing is checking them.

### Stage 2 — windowed: the bar in the window-control row

Designed in outline. Stage 0's numbers decide the details.

In `AppBarColumn`, on `.pad` only, read `containerCornerInsets` from a
`GeometryReader` on the column. When `topLeading` is non-zero, the window has
controls at its top leading corner:

- the bar extends up through the top safe-area inset
  (`.ignoresSafeArea(.container, edges: .top)` on the bar alone, not the
  page), so its row *is* the controls' row;
- its leading content takes `.containerCornerOffset(.leading, sizeToFit:
  true)`, so the Dashboard button and the first chip start after the
  controls;
- the bar's height becomes max(44, the controls' height), and the page starts
  at its bottom, as F15 §4a requires (the bar displaces; it never overlays).

F15's retraction is unchanged. Retracted, the bar's controls are removed (F15
§9), so the window controls sit over the page's top-left corner, as the
system places them for any app without a toolbar. That is the system's
chrome, not ours, and F15 forbids only ours. Stage 0 records whether the
system instead adds a band. If it does, the retracted bar leaves that band
empty, and this stage pins the bar shown in windowed mode instead (§8 item 2).

When `topLeading` is zero (full screen, or iPhone), nothing changes.

**Invariants this must not break** (see `../../app/AGENTS.md`):
- the split tunnel decides what goes through the proxy; only tailnet hosts
  do: the menu's `select` re-checks the rule, as the chip does;
- `allowFailover` stays false;
- ATS stays on with no exceptions; HTTPS only;
- D1: no app or node logs leave the device;
- a vendored-tree change is its own commit (R16). None here.
- F15: nothing of ours is drawn over the page; Settings is always reachable
  without the menu bar; VoiceOver keeps the bar.
- F4 §4.7: one picker presentation, applied after the sheet has gone.

### Alternatives, and why they lost

- **S. Our controls in the status line.** Impossible: no API (§1).
- **H. Hide the status line and move the bar up into its 24 pt.** It saves
  24 pt, not a row; the bar is 44 pt and still a row of its own. It takes the
  clock and battery from Olof in exchange. Kept as §8 item 4 in case he wants
  it anyway, at little cost: one modifier, iPad and full screen only.
- **N. A real navigation bar with toolbar items** (chips `topBarLeading`, +
  and gear `topBarTrailing`). In windowed mode it gets the inline window
  controls for free, as stage 2 does. In full screen it is still a row below
  the status line, so it saves nothing there, and Olof asked about full
  screen. It also brings Liquid Glass bar styling and its own show/hide,
  which fights F15's displacement and hysteresis, and it would make the iPad
  bar a different component from the iPhone's. Stage 2 gets N's one benefit
  and keeps one bar.
- **K. Our chips inside KiroCrew's header.** Not ours (F15 §3).
- **M. The menu bar only, no app bar on iPad.** It saves the row always, but
  the menu bar is hidden until revealed, the health lights become subtitles,
  and the one-tap switch becomes swipe-down, tap, tap. Not the default; it is
  §8 item 1.
- **T. `topBarPinnedTrailing`, reserved regions, bar layout regions.** iOS 27
  and 27.1 APIs. Olof's iPad is on 26 and the deployment target is 26.0. They
  can be revisited once the minimum moves.

## 5. State and migration

Nothing new is persisted. The menu reads F22's remembered list and F25's
`chirpsMuted`, both already stored. Removing the hidden shortcut buttons
changes no stored value.

## 6. End-to-end tests

L1 grows an **iPad layout subset**, run as F20 §6 describes:
`SIM_NAME="iPad Pro 11-inch (M5)" ONLY_TESTS=… scripts/test-offline.sh`.
That simulator is outside the iPhone shard pool, so it takes one slot of host
memory and is never a `Latchkey Shard N`. The discovery tests run on the
discovery harness as F22's do. Keyboard shortcuts are the instrument: L1
already drives ⌘R with `typeKey` (`testBlankPopupThatNeverNavigatesLeavesPageAlone`).

| Test | Suite | Asserts | Shown to fail by |
|---|---|---|---|
| `testGatewayMenuMatchesTheChipTable` | host, `scripts/test-gateway-menu.sh` in `make test-policy` | `GatewayMenu.items` for every row of F22 §4's table: order, title, subtitle, enabled, check, ⌘n only for positions 1–8 | Sorting by recency: the order check names both lists |
| `testCommandNumberSwitchesGateway` | Discovery, iPad | Home `dash`, known `dash, gw, plain`. ⌘2 (gw's position) makes `gw`'s log show `GET /` and the row names `gw` as in use. ⌘3 on `plain` still switches (red still switches, F22 §8 item 4) | Stage 1 not built: no `GET /` on gw within 15 s |
| `testCommandCommaOpensSettingsOnBothIdioms` | L1, iPhone and iPad | ⌘, opens Settings from the dashboard with the app bar retracted; ⌘R reloads (the fake's request count rises) | Removing the hidden buttons without adding the commands: Settings never appears |
| `testFindGatewaysShortcutOpensThePicker` | Discovery, iPad | ⇧⌘G opens `gateway-picker`; while it is up, ⇧⌘G and ⌘, present nothing more (one sheet) | Dropping the `canPresent` check: a second sheet, or a console error about a presentation in flight |
| `testWindowControlsShareTheBarRow` | L1, iPad, **stage 2**, only if stage 0 finds a way to put the simulator in a window from a test | With controls present, the web view's `minY` equals the bar's bottom, and the bar's top is the window's top; the first chip's `minX` is past `containerCornerInsets.topLeading.width` | Removing `.containerCornerOffset`: the first chip's frame intersects the controls' corner |
| F15's and F22's existing L1 and discovery tests | iPhone, unmodified | iPhone unchanged | Any iPhone layout change fails F15's `minY = safeTop + 44` |

The menu bar itself (the swipe down, the menu's look) is not asserted. Whether
XCUITest can reveal it on iPadOS is unknown: a drag from y = 0 is worth one
try in stage 1, and the attempt goes in §9 either way. The shortcuts exercise
the same `Commands` code.

### Device check

1. On iPad, swipe down from the top edge: a Gateways menu lists your gateways
   with a check on the one in use; choosing another switches to it.
2. With a keyboard, hold ⌘: the overlay lists ⌘1… for the gateways, ⇧⌘G,
   ⌘, and ⌘R. Each does what it says.
3. View → Mute Dashboard Sounds matches the speaker icon in the bar, both
   ways.
4. iPhone: the app bar looks and behaves exactly as before.
5. Resize the app into a window (stage 2): the chips sit in the same row as
   the window's controls, and the page starts just below that row. (owner only)
6. Full screen, untouched for a minute on the dashboard: is the app bar on
   screen? (Stage 0's question.) (owner only)

## 7. Acceptance criteria

1. Every remembered gateway is in the Gateways menu, in chip order, with the
   chip's enabled state: the host test.
2. ⌘n switches to the n-th gateway, proved by that gateway's own log: the
   discovery test.
3. ⌘, and ⌘R work on iPhone and iPad after the hidden buttons are removed:
   L1 on both.
4. iPhone layout unchanged: F15 and F22 tests pass unmodified.
5. Stage 0's table is filled in §9, from the simulator and from Olof's iPad.
6. Stage 2: in a window, the web view's top equals the bar's bottom, and
   nothing of ours intersects the window controls' corner: L1 if a test can
   window the app, else Olof's device check 5 with a screenshot.

## 8. Open questions and owner actions

**For Olof:**

1. **Full screen: is the menu bar enough to let the bar go?** Today's rule
   (F15) already keeps the bar away at rest and summons it by a scroll up.
   The options are:
   - (a) keep that (recommended);
   - (b) on iPad, never summon it by scrolling: menu bar and keyboard only,
     with the bar coming in only for sign-in, trouble, VoiceOver or Switch
     Control (alternative M).

   Option (b) gives the row back for good and costs the one-tap switch and
   the lights.
2. **Windowed mode, bar retracted:** if stage 0 finds the system adds a band
   above our content for its controls, the band is empty while our bar is
   away. Should the bar then stay pinned in windowed mode? It costs no extra
   height, because the band is there anyway.
3. **Names and shortcuts:** "Gateways" for the menu, ⇧⌘G for Find
   Gateways…, ⌘1–⌘8 for the gateways. ⌘N was avoided: on iPad it means a new
   window.
4. **Hide the status line on iPad in full screen?** It saves 24 pt and
   loses the clock and battery (alternative H). Not recommended. Yours to
   want.

**Owner actions:** stage 0's two device rows (full screen at rest; windowed).
Which iPad and which multitasking mode ("Full Screen Apps" or "Windowed
Apps") you use, so the simulator can match it.

## 9. Log

### 2026-11-16 — research; prototype not run

Opened from Olof's iPad report. The research (§1) used the iOS 27.2 SDK
headers and SwiftUI interfaces on this Mac, WWDC25 session 208, and TN3192.
Apple's HIG menu-bar page did not render for the fetcher, so the menu-bar
guidance cited is session 208's.

The throwaway prototype (a single-file SwiftUI app built with `swiftc` for
the iPad simulator) was meant to screenshot four variants: today's bar,
toolbar items in a navigation bar, a hidden status line, and the window-control
corner. It was **not run**. `xcrun simctl list` did not return within 150 s,
in or out of the sandbox, and restarting CoreSimulator under other workers'
runs was not safe. So nothing in §1 marked "not measured" has a screenshot
yet. Stage 0 is where it gets one.
