# F28 — On wide screens, the gateway selector is one chip with a menu

| | |
|---|---|
| **Status** | **spec**, research done 2026-11-16, widened to wide screens and the iPhone Duo 2026-12-05; no code. §8 has four questions for Olof. The simulator prototype was not run (§9) |
| **Requested** | 2026-11-16, by Olof, testing on an iPad on iPadOS 26 in full screen: the top line is the system's ("20:18 Mon Nov 16 Latchkey … wifi battery"); below it Latchkey's app bar takes a full row (`box`, `chonk`, the dashed +, the gear); then KiroCrew's own header. "On iPad, can the gateway list, + and gear move up there, to save the row? iPhone stays as is." 2026-12-05, by Olof, on his new iPhone Duo (a wide iPhone), with two screenshots: our chip row (`bh-vm`, `box`, `chonk`, +, gear) sits directly above KiroCrew's remote row (`Local`, `box`, `bh-vm`), the same names meaning different things; in landscape, height is scarce |
| **Revision** | none. Narrow iPhones (portrait on every iPhone shipped before the Duo) are unchanged. Wide screens trade the chip row for one chip and its menu, which holds every control the row had (§3) |
| **Touches** | `App/LatchkeyApp.swift` (scene `.commands`), new `App/Browser/GatewayCommands.swift` (the menu table, the menu bar), new `App/Browser/GatewayChipMenu.swift` (the wide bar's chip), `App/Browser/AppBar.swift` (the wide/narrow switch; the window-control row, stage 3), `App/Browser/GatewayRow.swift` (probing shared with the chip), `App/Browser/DashboardRootView.swift` (focused scene value; the hidden ⌘, / ⌘R buttons), `App/Settings/` (a Diagnostics layout line, stage 0), L1 on an iPad and in landscape, a host test |
| **Testers** | iPad: a Gateways menu in the menu bar (swipe down from the top). iPad and iPhone Duo: one gateway chip at the top instead of a row; tap it for gateways, Settings, mute and reload |
| **Related** | F15 (the app bar), F22 (the gateway row), F25 (mute), F20 (iPad target, Duo noted as likely similar), issue #14 (a manually added gateway cannot be removed from the row) |

## 1. Why

**iPad.** On an iPad in full screen the top of the screen is three rows: the
system's status line, Latchkey's app bar (F15, F22, F25: [Dashboard] [chips]
[Sign in] [+] [mute] [gear], 44 pt), then the dashboard's header. On a
1024–1376 pt wide screen the app bar is mostly empty, and the row it takes is
page height.

**iPhone Duo.** Olof's two screenshots (1103 × 1568 px portrait, 1568 × 1103
px landscape; their scale to points is not known, so the numbers below are
pixels and fractions):

- *Portrait.* Status area 0–132 px; our bar 132–232 (chips `bh-vm`, `box`,
  `chonk`, then + and gear at the far right); KiroCrew's header 232–300
  (`Local`, `box`, `bh-vm`, a chevron, the sidebar toggle, the session title,
  the bell, `…`); KiroCrew's tab strip 300–370. Two rows of gateway-looking
  pills sit on top of each other. Ours are Latchkey gateways (which dashboard
  this app shows). KiroCrew's are its remotes (which machine a session runs
  on). Both lists share `box` and `bh-vm`. That is confusing, and the pair
  costs about 170 px, 11% of the screen (Olof estimates ~110 pt).
- *Landscape.* The system's status column moves to the **right** edge (about
  130 px wide: clock, wifi). The top safe area is near zero, so our bar starts
  at the top. Our bar (0–100 px), KiroCrew's header (100–165) and its tab strip
  (165–238) together take about 22% of the height before any content. Our row
  alone is about 9%.
- Our bar is on screen in both shots. Either Olof had summoned it, or it never
  retracts here, the same question as the iPad's (below). The F25 speaker is
  missing, so this build predates `826587731`.

A wide screen has room for more chips but no need for them. One chip naming
the gateway in use, with everything else one tap away in its menu, ends the
look-alike row. It frees the bar's width, and it gives a slimmer or retracted
bar somewhere to go.

**The system's top line is not ours (iPad).** The original ask was to put our
controls into it. What iPadOS 26 allows was researched against the iOS 27.2
SDK on this Mac (Xcode 27.2, 27B52), WWDC25 session 208 ("Elevate the design
of your iPad app") and Apple's iPadOS 26 deprecation note (TN3192):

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
| Our chips in KiroCrew's header row | **Not ours to control**, and now checked against our layout (below). That row is the page's | F15 §3; `AppBar.swift`, `DashboardRootView.swift` |

So in **full screen** no API puts our controls into the system's row. The menu
bar is the one system surface that can carry the gateways, + and Settings. In
**windowed mode and Stage Manager** our row *can* share the row with the
window controls, and that does save a row.

**Sharing KiroCrew's header line: why not.** Today `AppBarColumn`
(`App/Browser/AppBar.swift`) is a `VStack(spacing: 0)`: the bar, then the
`NavigationStack` holding the web view. The page starts at the bar's bottom.
Nothing of ours is drawn over the page (the "No overlays (F15)" comment in
`DashboardContent`), and L1's
`testNothingOfOursSitsOnThePageAndSettingsIsReachable` fails on any hittable
control of ours whose frame meets the web view's. To share KiroCrew's header
line, our chip would have to sit over the web view's top strip, in a gap of
KiroCrew's header. That gap is not fixed. In the portrait shot the only empty
stretch is between the session title and the bell, and its width depends on
the title's length, on whether KiroCrew shows its remote pills (a CSS width
breakpoint), and on KiroCrew's version. Finding the gap at run time means
reading the page's markup, which F15 §3 rules out (the F9/F15 coupling). Moving
the page down by an inset instead (pushing its header right with
`contentInset` or CSS) relies on the page honouring an inset, and F9 measured
this gateway ignoring one. **Verdict: not possible without breaking F15.** The
chip gets its own row (§4, stage 2).

**A question to answer first, on both devices.** F15's bar is *absent* at
rest: a scroll up summons it, and it is shown at rest only on a page that
cannot scroll (F15 §9, revised). Olof's iPad description and both Duo
screenshots have it on screen. Either he had summoned it, or at these widths
the dashboard reports no scroll extent, and the bar never leaves. That would
be a bug in F15's extent report at wide widths. Fixing it gives the row back
at rest, most of the time, with no new surface. In Duo landscape that is the
9% Olof is missing. Stage 0 (§4) measures which it is.

## 2. What the owner sees

Working, **wide** (iPad, the Duo, and any width at or above the threshold in
§4 stage 2):

- **One chip** at the leading end of the app bar: the state light, the short
  name of the gateway in use, a chevron. "● chonk ▾". Sign-in, when signed
  out, stays beside it as its own button (F15 pins the bar for it, and a
  sign-in must not hide in a menu). Nothing else is in the bar.
- **Tapping the chip** opens its menu:
  - one item per remembered gateway, in chip order (F22 §8 item 6), with its
    light, its short name, the state word as a subtitle ("answering", "not
    answering", "not on this tailnet") and a check on the one in use. Choosing
    one switches, as a tap on its chip does today;
  - **Find Gateways…**, which opens the same sheet as the +;
  - a divider, then **Reload**, **Mute Dashboard Sounds** (F25's toggle,
    checked when muted) and **Settings…**;
  - issue #14's **Forget**, when #14 is specced (§3).
- The bar's other rules are F15's: away at rest, summoned by a scroll up,
  pinned for sign-in and trouble, always there for VoiceOver and Switch
  Control.

Working, **narrow** (portrait on every iPhone before the Duo): nothing visible
changes. The full chip row, +, mute and gear stay.

Working, **iPad only**:

- **Menu bar.** A swipe down from the top (or the pointer at the top edge, or
  holding ⌘ on a keyboard) shows a **Gateways** menu after the system's menus.
  It has the chip menu's gateway items and Find Gateways…, with ⌘1…⌘8 on the
  gateways (F22 remembers at most 8) and ⇧⌘G on Find Gateways…. **Settings…**
  (⌘,) sits in the app menu, where every Mac and iPad app has it. The View
  menu gets **Reload** (⌘R) and **Mute Dashboard Sounds**.
- **Windowed or Stage Manager** (stage 3). The bar sits in the row with the
  window's controls: the controls on the left, then the chip. No separate band
  sits above our bar. The page starts directly below the one row.
- **Full screen.** The status line stays as it is.

On every device, ⌘, and ⌘R on a hardware keyboard keep working, as now.

Failing:

- A gateway not on this tailnet is in the menu, disabled, with the subtitle
  "not on this tailnet". It is the chip's rule (F22 §2).
- The tailnet not up: every other gateway item is disabled, "tailnet not
  connected". The chip's light says the same as the in-use chip does today.
- No gateway in use (first run, the picker): there is no chip, because the
  picker is on screen. The menu bar's Gateways menu shows only Find Gateways…,
  disabled, because the picker on screen already is that sheet.
- Settings… and Find Gateways… are disabled while a sheet is up. They must
  never present a second sheet over the token sheet (F4 §4.7).
- If the window-control row cannot be measured (stage 3's
  `containerCornerInsets` reports zero), the bar stays where it is today: a
  row below the safe area. Losing the saving must not cover the controls.

## 3. Non-goals

- **No controls in the status line, and no drawing over it.** There is no
  API for it, and faking one (an overlay at y = 0) would sit under the
  system's own text and gestures. The same holds for the Duo's landscape
  status column on the right.
- **Nothing in the page, nothing over the page.** No reading or changing
  KiroCrew's header, and no chip laid over it (§1). F15's no-overlay rule and
  its L1 test stand.
- **No change on narrow iPhones.** The chip row stays where it fits and where
  KiroCrew shows no remote row of its own to collide with.
- **The app bar is not removed on iPad.** The menu bar is hidden until
  revealed, and Apple says not to make it the only path. VoiceOver and Switch
  Control users keep the bar (F15 §4b). Removing it at rest in full screen is
  part of §8 question 3, not a default.
- **No navigation bar.** The dashboard stays `.toolbar(.hidden, for:
  .navigationBar)` (§4, alternative N).
- **Issue #14 is not solved here.** The chip's menu is the natural home for
  "Forget “chonk”…" (destructive, last in the menu), and it reaches the
  gateway in use, which Settings' swipe cannot (#14). What forgetting the
  gateway in use does to the page (switch to the next one? the picker?), and
  the confirmation, are #14's to decide. This spec only keeps the place free.
  The narrow row's chips could get the same item as a context menu. That is
  #14's choice too.
- **No probe for the menu.** The menu shows the chip's last verdicts. The
  chip probes on the row's schedule while it is on screen (§4). Opening a menu
  is not a reason to reach eight hosts, and SwiftUI gives no reliable "menu
  opened" signal anyway.
- No multi-window work. `WindowGroup` already allows more than one window on
  iPad. The commands act on the focused window (§4), and that is all.

## 4. Design

Staged. Stage 1 ships alone and is useful by itself. Stage 2 needs stage 1's
table and stage 0's threshold. Stage 3 waits on stage 0's windowed numbers.

### Stage 0 — measure (no product code, but for one diagnostic line)

Olof's devices cannot be attached to this Mac, and there is **no Duo
simulator** here. `/Library/Developer/CoreSimulator/Profiles/DeviceTypes` has
iPad mini (A17 Pro), iPhone 17, 17e, 17 Pro, 17 Pro Max, 18 Pro and 18 Pro
Max, checked 2026-12-05. So stage 0 adds one line to Settings → Diagnostics
(the only diagnostic channel on a device, AGENTS.md): **Layout: idiom,
horizontal/vertical size class, window size in pt, screen scale, safe-area
insets (all four edges), app-bar column width, last
`AppBarRetraction.extent`**, refreshed when Settings opens. Olof reads it off
in each case below. On a simulator the same values come from
`-UITestReportSafeArea` (F9 §0.2), extended with the size classes.

| Device, case | Record |
|---|---|
| **Duo, portrait** | the layout line; the screenshot's pixels to points; whether the bar is on screen untouched after a minute on the dashboard (F15 at rest) |
| **Duo, landscape** | the same; which edge carries the status column (the screenshot says right; the insets confirm it and say whether it flips with the other landscape); top inset |
| **Duo, both** | whether a swipe down from the top shows a menu bar (it should not on `.phone`; if the Duo reports `.pad` or gets one, stage 1 applies to it) |
| iPad, full screen, "Full Screen Apps" multitasking | the layout line; whether window controls show |
| iPad, full screen, "Windowed Apps" multitasking | the same; `containerCornerInsets` |
| iPad, windowed (resized), Stage Manager | the same; whether the system adds a band above our content (session 208's compatibility inset) or lays the controls over it; the column width at the narrowest window |
| iPad, at rest on the real dashboard | whether the app bar is on screen untouched, and the page's last extent report |
| **KiroCrew's breakpoint**, M4 harness (0.7.1), simulators at several widths | the narrowest column width at which KiroCrew's header shows its remote pills. A screenshot per width, not read from its CSS at run time |

**How to tell what the Duo reports.** Size classes are the obvious trigger and
the wrong one to assume. Today iPhones are compact width in portrait. In
landscape the Pro Max is regular width and the others compact. An iPad is
regular except in narrow split views. A new wide phone could report regular
width in portrait, or compact in both orientations (if Apple keeps phone
classes for phone apps). The layout line answers it. If the Duo reports
`.pad` as its idiom, F20's iPad work applies to it whole, and stage 1's menu
bar too.

The at-rest rows are the F15 question in §1. If the bar is there at rest
because the extent reads zero at these widths, that is a separate bug, fixed
under F15 with its own test. It is not part of this spec, but it is the
biggest saving in Duo landscape.

### Stage 1 — the menu table and the iPad menu bar

**`GatewayCommands.swift` (new, `App/Browser`).**

- `struct GatewayMenuItem: Equatable { origin, title, subtitle, light,
  isCurrent, isEnabled, shortcut: Int? }`, and `enum GatewayMenu { static func
  items(current:known:ready:carried:verdicts:) -> [GatewayMenuItem] }`. These
  are pure. The order is `GatewayChipState.order`, the title is
  `GatewayChipState.shortName`, and the subtitle, light and enabled state come
  from `GatewayChipState.other` / `.current`. This is the same table as F22
  §4, so a chip, its menu-bar item and its chip-menu item can never disagree.
  `shortcut` is the 1-based position, for positions 1…8 only.
- `final class GatewayCommandTarget` (`@Observable`, main actor). It is what
  one window publishes: `items`, `select(origin)`, `findGateways()`,
  `openSettings()`, `reload()`, `canPresent: Bool`. Stage 2's chip menu calls
  the same object, so the two menus share every action.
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

**Verdicts.** `GatewayHealth` probes only while the chip row (or, from stage
2, the chip) is on screen (F22 §4), and §3 forbids a probe for the menu. So a
menu-bar menu opened with the bar away shows the verdicts as of the bar's last
appearance. Items with no verdict show no subtitle rather than "checking".
Nothing is checking them.

### Stage 2 — wide: one chip and its menu (iPad and Duo)

**The trigger is the measured width of the app-bar column, not the size class
or the idiom.**

- `enum AppBarLayout { case row, chip; static func style(columnWidth:
  Double) -> AppBarLayout }`, pure: `.chip` when `columnWidth >=
  wideThreshold`. `wideThreshold` is set from stage 0's KiroCrew breakpoint
  row (the width at which its own remote pills appear, rounded down), with
  **600 pt provisional**. The collision Olof saw happens exactly when
  KiroCrew shows its remotes, and that is a width breakpoint in its CSS. It
  is not a size class.
- Why not size class: it is coarse (one bit per axis), it differs between
  iPhone models in landscape, and the Duo's values are unknown until stage 0.
  It also flips at a place that has nothing to do with whether the chips
  collide or fit. Why not idiom: the Duo is most likely `.phone`. Width works
  on every device, a simulator of the same width reproduces it, and a host
  test can pin it.
- The consequence to accept: **every iPhone in landscape** is probably wide
  by this rule (an iPhone 17 landscape column is over 700 pt). That is the
  same place height is scarcest and KiroCrew most likely shows its remotes, so
  it is intended, but it is a change on iPhone. §8 question 3 lets Olof keep
  iPhone landscape as is (`style` would then also take the idiom, and the Duo
  would need its own answer).
- Width changes only on rotation and window resize, never on scroll, so there
  is no hysteresis. The switch is not animated, under F15's Reduce Motion rule
  and because the page resizes anyway.

**`AppBarColumn` / `AppBar`.** The column reads its width with a
`GeometryReader` in its background (not around the page, which must not be
re-laid out by the reader) and passes `AppBarLayout` to `AppBar`. In `.chip`,
the `HStack` is: `ReturnToDashboardAffordance`, `GatewayChipMenu`, a spacer,
`compactSignIn` when signed out. The `FindGatewaysButton`, `ChirpMuteButton`
and gear are not in it. The bar's height and F15's retraction are unchanged
(44 pt). A slimmer bar is §8 question 3's option (b). With no gateway in use
(`gatewayRow == nil`) the bar is today's either way.

**`GatewayChipMenu.swift` (new).**

- A SwiftUI `Menu` whose label is the in-use chip's look (`GatewayChip.color`
  / `.symbol` for the light, the short name, `chevron.down`), 26 pt tall in a
  44 pt hit area, the same metrics as `GatewayChip`.
- Its content is `GatewayMenu.items` from stage 1 (a `Toggle` per item with
  title and subtitle, disabled as in the menu bar), then "Find Gateways…",
  `Divider()`, "Reload", "Mute Dashboard Sounds" (the same `ChirpMute` toggle
  as stage 1), "Settings…". Every action calls the window's
  `GatewayCommandTarget`. Shortcut labels are not shown. On a touch screen
  they are noise, and the menu bar shows them.
- Two-line items in a SwiftUI `Menu` (title plus a secondary `Text`) render as
  a title and subtitle on iOS. The light as a leading symbol image in the
  item's label is to be confirmed in stage 0's simulator run. If it does not
  render, the subtitle carries the state alone.
- Probing: `GatewayRow`'s `.task(id: Probing…)` loop and its `.onDisappear {
  health.stop() }` move into a shared modifier, `gatewayHealthProbing(others:
  ready:health:)`, used by both the row and the chip. So the menu's subtitles
  are as fresh as the row's lights would be, and nothing probes when the menu
  opens.
- Accessibility: identifier `gateway-chip-menu`; label "Gateway, chonk,
  answering"; hint "Shows gateways, Settings, reload and mute". The items
  keep the row's identifiers (`gateway-chip-<host>`), so F22's tests can find
  them in either layout.

**Settings stays reachable without the menu bar** (F15): from the chip menu,
two taps. The trouble pin (F1 §4a: a refused origin, the gear the only way
out) keeps the bar on screen, and the chip is on it. F15's L1 test gets a
wide variant that opens Settings through the chip.

**Issue #14.** The menu's last item, after a divider, is where "Forget
“chonk”…" goes (destructive role). It is not built here (§3).

### Stage 3 — iPad windowed: the bar in the window-control row

Designed in outline. Stage 0's numbers decide the details.

In `AppBarColumn`, on `.pad` only, read `containerCornerInsets` from the
same `GeometryReader`. When `topLeading` is non-zero, the window has controls
at its top leading corner:

- the bar extends up through the top safe-area inset
  (`.ignoresSafeArea(.container, edges: .top)` on the bar alone, not the
  page), so its row *is* the controls' row;
- its leading content takes `.containerCornerOffset(.leading, sizeToFit:
  true)`, so the Dashboard button and the chip (or the first chip, in a window
  narrow enough for the row) start after the controls;
- the bar's height becomes max(44, the controls' height), and the page starts
  at its bottom, as F15 §4a requires (the bar displaces; it never overlays).

F15's retraction is unchanged. Retracted, the bar's controls are removed (F15
§9), so the window controls sit over the page's top-left corner, as the
system places them for any app without a toolbar. That is the system's
chrome, not ours, and F15 forbids only ours. If stage 0 finds the system adds
a band instead, the retracted bar would leave that band empty, so in windowed
mode **the bar stays pinned**. It costs no height, because the band is there
anyway. (This was a question to Olof on 2026-11-16. It is now the default,
since it costs nothing, and he can overrule it.)

When `topLeading` is zero (full screen, or any iPhone including the Duo),
nothing changes.

**Invariants this must not break** (see `../../app/AGENTS.md`):
- the split tunnel decides what goes through the proxy; only tailnet hosts
  do: the menus' `select` re-checks the rule, as the chip does;
- `allowFailover` stays false;
- ATS stays on with no exceptions; HTTPS only;
- D1: no app or node logs leave the device. The stage 0 layout line is shown,
  not sent;
- a vendored-tree change is its own commit (R16). None here.
- F15: nothing of ours is drawn over the page; Settings is always reachable
  without the menu bar; VoiceOver keeps the bar.
- F4 §4.7: one picker presentation, applied after the sheet has gone.

### Alternatives, and why they lost

- **S. Our controls in the status line** (iPad top, Duo landscape right
  column). Impossible: no API (§1).
- **K. Our chip in KiroCrew's header line.** Only as an overlay on the page,
  in a gap whose width the page decides. F15 forbids it, and L1 fails it (§1).
- **H. Hide the status line and move the bar up into its 24 pt.** It saves
  24 pt, not a row; the bar is 44 pt and still a row of its own. It takes the
  clock and battery in exchange. Not recommended. One modifier, iPad and full
  screen only, if Olof ever wants it.
- **Z. Size class as the trigger.** See stage 2: coarse, model-dependent, and
  unknown on the Duo.
- **R. A leading side rail in landscape** (a 52 pt column holding the chip
  and nothing else, the page beside it). It costs width, which landscape has,
  instead of height, which it lacks. It is a second bar shape for F15's
  retraction, which is vertical-scroll-driven and has no sideways meaning, so
  it would be pinned. Kept as §8 question 3 (c), worth one screenshot in stage
  0 before anyone builds it.
- **N. A real navigation bar with toolbar items** (the chip `topBarLeading`).
  In windowed mode it gets the inline window controls for free, as stage 3
  does. In full screen it is still a row below the status line, so it saves
  nothing there. It also brings Liquid Glass bar styling and its own show/hide,
  which fights F15's displacement and hysteresis, and it would make the iPad
  bar a different component from the iPhone's. Stage 3 gets N's one benefit
  and keeps one bar.
- **M. The menu bar only, no app bar on iPad.** It saves the row always, but
  the menu bar is hidden until revealed, and the one-tap switch becomes
  swipe-down, tap, tap. Not the default; it is §8 question 3 (d).
- **T. `topBarPinnedTrailing`, reserved regions, bar layout regions.** iOS 27
  and 27.1 APIs. Olof's iPad is on 26 and the deployment target is 26.0. They
  can be revisited once the minimum moves.

## 5. State and migration

Nothing new is persisted. The menus read F22's remembered list and F25's
`chirpsMuted`, both already stored. Removing the hidden shortcut buttons
changes no stored value. The layout is derived from width on every layout
pass, never stored.

## 6. End-to-end tests

L1 grows an **iPad layout subset**, run as F20 §6 describes:
`SIM_NAME="iPad Pro 11-inch (M5)" ONLY_TESTS=… scripts/test-offline.sh`.
That simulator is outside the iPhone shard pool, so it takes one slot of host
memory and is never a `Latchkey Shard N`. The landscape tests run on the
iPhone shards and rotate with `XCUIDevice.shared.orientation`. The discovery
tests run on the discovery harness as F22's do. Keyboard shortcuts are the
instrument for the menu bar: L1 already drives ⌘R with `typeKey`
(`testBlankPopupThatNeverNavigatesLeavesPageAlone`). There is no Duo
simulator (stage 0). Once stage 0 gives the Duo's point size, the nearest
simulator in width stands in for it, because the rule is width-only.

| Test | Suite | Asserts | Shown to fail by |
|---|---|---|---|
| `testGatewayMenuMatchesTheChipTable` | host, `scripts/test-gateway-menu.sh` in `make test-policy` | `GatewayMenu.items` for every row of F22 §4's table: order, title, subtitle, light, enabled, check, ⌘n only for positions 1–8 | Sorting by recency: the order check names both lists |
| `testBarLayoutFollowsColumnWidth` | host, same script | `AppBarLayout.style` is `.row` below `wideThreshold`, `.chip` at and above it; the iPhone 17 portrait width is `.row` | Setting the threshold above the iPad's width: the iPad row says `.row` |
| `testWideBarIsOneChipWithAMenu` | L1, iPad | `gateway-chip-menu` present, `gateway-row` and the + absent; tapping it shows every remembered gateway, Find Gateways…, Reload, Mute Dashboard Sounds, Settings…; Settings… opens Settings; the web view's `minY` equals the bar's bottom | Forcing `.row`: `gateway-chip-menu` never appears |
| `testRotationSwitchesBarLayout` | L1, iPhone shard | portrait: `gateway-row` present; landscape (if stage 0 keeps iPhone landscape wide, §8 q3): `gateway-chip-menu` instead, and back on rotating back; no control of ours meets the web view in either | Reading the width once at launch: landscape still shows the row |
| `testChipMenuMuteMatchesTheBar` | L1, iPad | Mute Dashboard Sounds in the chip menu mutes the chirps and read-aloud still plays, F25's `1199cc33e` assertions through the menu | Toggling a local copy instead of `ChirpMute`: the page still chirps |
| `testChipMenuSwitchesGateway` | Discovery, iPad | Home `dash`, known `dash, gw, plain`. Choosing `gw` in the chip menu makes `gw`'s log show `GET /` and the chip name `gw` | Wiring the item to nothing: no `GET /` on gw within 15 s |
| `testCommandNumberSwitchesGateway` | Discovery, iPad | ⌘2 (gw's position) makes `gw`'s log show `GET /` and the chip names `gw`. ⌘3 on `plain` still switches (red still switches, F22 §8 item 4) | Stage 1 not built: no `GET /` on gw within 15 s |
| `testCommandCommaOpensSettingsOnBothIdioms` | L1, iPhone and iPad | ⌘, opens Settings from the dashboard with the app bar retracted; ⌘R reloads (the fake's request count rises) | Removing the hidden buttons without adding the commands: Settings never appears |
| `testFindGatewaysShortcutOpensThePicker` | Discovery, iPad | ⇧⌘G, and Find Gateways… in the chip menu, open `gateway-picker`; while it is up, ⇧⌘G and ⌘, present nothing more (one sheet) | Dropping the `canPresent` check: a second sheet, or a console error about a presentation in flight |
| `testWindowControlsShareTheBarRow` | L1, iPad, **stage 3**, only if stage 0 finds a way to put the simulator in a window from a test | With controls present, the web view's `minY` equals the bar's bottom, and the bar's top is the window's top; the chip's `minX` is past `containerCornerInsets.topLeading.width` | Removing `.containerCornerOffset`: the chip's frame intersects the controls' corner |
| F15's `testNothingOfOursSitsOnThePageAndSettingsIsReachable`, F22's tests | iPhone portrait, unmodified; plus a wide variant on iPad reaching Settings through the chip | narrow iPhone unchanged; nothing over the page in either layout | Any narrow layout change fails F15's `minY = safeTop + 44` |

The menu bar itself (the swipe down, the menu's look) is not asserted. Whether
XCUITest can reveal it on iPadOS is unknown: a drag from y = 0 is worth one
try in stage 1, and the attempt goes in §9 either way. The shortcuts exercise
the same `Commands` code.

### Device check

1. Duo, portrait: one chip "● <gateway> ▾" above KiroCrew's header, no row of
   chips. Tap it: your gateways with a check on the one in use, then Find
   Gateways…, Reload, Mute Dashboard Sounds, Settings…. Each works.
2. Duo, landscape: the same chip; the status column on the right is untouched
   and nothing of ours is under it. Untouched for a minute, the bar goes away
   (or §9 records why not).
3. iPad, full screen: the same chip. Swipe down from the top edge: a Gateways
   menu lists your gateways with a check on the one in use; choosing another
   switches to it.
4. With a keyboard, hold ⌘: the overlay lists ⌘1… for the gateways, ⇧⌘G,
   ⌘, and ⌘R. Each does what it says.
5. Mute Dashboard Sounds, from the chip menu and the View menu, agree with
   each other both ways.
6. A narrow iPhone in portrait: the app bar looks and behaves exactly as
   before.
7. Resize the iPad app into a window (stage 3): the chip sits in the same row
   as the window's controls, and the page starts just below that row. (owner
   only)

## 7. Acceptance criteria

1. Every remembered gateway is in both menus, in chip order, with the chip's
   enabled state and light: the host test.
2. At or above `wideThreshold` the bar is one chip and its menu, and the menu
   reaches every control the row had (switch, Find, Reload, Mute, Settings):
   L1 on iPad, and in landscape on an iPhone shard if iPhone landscape is wide.
3. Below it the bar is unchanged: F15 and F22 tests pass unmodified on iPhone
   portrait.
4. Choosing a gateway in the chip menu, or ⌘n, switches to it, proved by that
   gateway's own log: the discovery tests.
5. ⌘, and ⌘R work on iPhone and iPad after the hidden buttons are removed:
   L1 on both.
6. Nothing of ours meets the web view in either layout: F15's test and its
   wide variant.
7. Stage 0's table is filled in §9, from the simulator, from Olof's iPad and
   from his Duo, and `wideThreshold` is set from it.
8. Stage 3: in a window, the web view's top equals the bar's bottom, and
   nothing of ours intersects the window controls' corner: L1 if a test can
   window the app, else Olof's device check 7 with a screenshot.

## 8. Open questions

**For Olof** (four; the rest have defaults above):

1. **Which modes do you use?** On the iPad: "Full Screen Apps" or "Windowed
   Apps" multitasking (Settings → Multitasking), and do you use Stage Manager?
   On the Duo: Display Zoom (Standard or Larger), and do you use it in
   landscape as much as portrait? The answers pick the simulator setups and
   which stage matters first.
2. **At rest, is our bar on screen?** Both Duo screenshots, and your iPad
   description, show it. Leave the dashboard untouched for a minute (on the
   iPad, and on the Duo in each orientation): does the bar stay? If it does,
   that is an F15 bug at wide widths, and fixing it gives most of the landscape
   height back before any of this ships.
3. **Which wide design?** (a) one chip in our own 44 pt row, everything else
   in its menu (recommended); (b) the same with the row slimmed to 36 pt
   (saves 8 pt, but below the 44 pt touch guideline); (c) in landscape, a
   leading side rail instead of a row (costs about 52 pt of width, no height);
   (d) on iPad full screen, no bar at all except for sign-in, trouble and
   VoiceOver: menu bar and keyboard only. Also: the rule is width, so every
   iPhone in landscape gets the chip too. Keep that, or keep the row on the
   older iPhones?
4. **Names and shortcuts:** the chip "● chonk ▾"; the menu items "Find
   Gateways…", "Reload", "Mute Dashboard Sounds", "Settings…", and later
   "Forget “chonk”…" (#14); the iPad's "Gateways" menu with ⇧⌘G for Find
   Gateways… and ⌘1–⌘8 for the gateways. ⌘N was avoided: on iPad it means a
   new window.

**Owner actions:** stage 0's device rows: the Settings → Diagnostics layout
line on the Duo (portrait and landscape) and the iPad (full screen and
windowed), and the at-rest check (question 2).

## 9. Log

### 2026-12-05 — widened to wide screens and the iPhone Duo

Olof's Duo screenshots (portrait and landscape, measured in pixels in §1)
showed our gateway row stacked on KiroCrew's remote row, with the same names,
and about 22% of the landscape height in chrome. The spec moves from "iPad
menu bar" to "wide screens get one gateway chip with a menu". The iPad menu
bar (now stage 1, extended to build the shared menu table) and the windowed
row (now stage 3) are kept. The new stage 2 is the chip, triggered by
measured column width. Sharing KiroCrew's header line was checked against
`AppBarColumn` and F15's no-overlay test and rejected (§1). The 2026-11-16
questions were folded: the windowed-band pin is now a default, hiding the
status line is alternative H, the full-screen bar question is part of
question 3. Issue #14's Forget is given a place in the menu and left to #14.
There is no Duo simulator on this Mac (device types checked). The features
index (`README.md`) row still describes the iPad-only scope and needs the new
title.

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
