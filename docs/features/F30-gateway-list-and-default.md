# F30 — Edit the gateway chips, and choose the one that opens on launch

| | |
|---|---|
| **Status** | **built in code** 2026-12-06: store, launch, chip menu, Settings Edit; host tests pass and were each shown to fail. **L1 tests written and compiled, not yet run**: no simulator runtime is usable from the agent's host context (§9) |
| **Requested** | 2026-12-06, by Olof: "I'd like to be able to edit the list of connections/chips at the top of the screen (the one we own) by the way. When I added the last server (bh-vm), it seems to have taken over the default role from chonk and was the one that loaded on most launches, even when I still preferred to keep chonk the default." |
| **Revision** | none. Amends F22 §2 ("sorted by name and never reordered": now the owner's order, still never reordered by a switch) and F5 §7 (the remembered list is no longer most-recent-first). Closes issue [#14](https://github.com/olofj/latchkey/issues/14) |
| **Touches** | `App/Workspace/WorkspaceStore.swift`, `App/Workspace/Workspace.swift`, `App/Workspace/WorkspaceManager.swift`, new `App/Browser/GatewayMenu.swift`, `App/Browser/GatewayRow.swift`, `App/Browser/GatewayChipState.swift`, `App/Browser/DashboardRootView.swift`, `App/Settings/GatewaySwitcher.swift`, `App/Settings/SettingsView.swift`, `App/Settings/SettingsViewModel.swift`; host tests `scripts/test-workspace-store.swift`, `scripts/test-gateway-row.swift`; L1 `UITests/OfflineHarnessTests.swift`; `UITests/DiscoveryTests.swift` (one assertion inverted) |
| **Testers** | Long-press a gateway chip: Open on Launch, Move Left/Right, Forget. The gateway that opens on launch no longer follows the last one used |

## 1. Why

**There is no default gateway today. A cold launch opens whichever gateway
was switched to last.** bh-vm "took over" because adding it was a switch.

- At launch, `Workspace.init` builds the page's home from
  `definition.homePageURL` (`app/App/Workspace/Workspace.swift:112`), and the
  tab manager loads exactly that (`app/App/Browser/TabManager.swift:77`).
- `homePageURL` is the gateway *in use*, rewritten on every switch:
  `Workspace.selectGateway` (`Workspace.swift:181-190`) calls `setHomePage`
  (`:211-217`), whose observer persists it (`:121-130`).
- Every switch goes through `selectGateway`: a chip tap
  (`app/App/Browser/DashboardRootView.swift:383-388`), a Settings row
  (`app/App/Settings/SettingsViewModel.swift:167`), the + / Find gateways
  picker (`DashboardRootView.swift:280-285`, and `:265` on first run), and
  the share sheet's gateway choice (`app/App/Share/ShareDelivery.swift:949`,
  from `ShareDestinationView.swift:38,67`).
- `WorkspaceDefinition` has no default field (`app/App/Workspace/WorkspaceStore.swift:59-89`).
  The remembered list (`knownGateways`) is kept most-recent-first
  (`WorkspaceStore.swift:200-204`), and the chips are sorted by name
  (`app/App/Browser/GatewayChipState.swift:79-84`), but neither is read at
  launch. Discovery order plays no part.

So adding bh-vm through + switched to it, and from then on any cold launch
after a look at bh-vm (iOS evicting the app in the background counts) opened
bh-vm. The fix is a default the owner sets, which nothing else changes.

Issue #14 is the other half: the chips cannot be edited at all. The only
removal is Settings → Gateway → swipe → Forget
(`app/App/Settings/GatewaySwitcher.swift:108-110`), and the gateway in use
has no swipe (`:93-104`), so a gateway just added and switched to cannot be
removed.

## 2. What the owner sees

Working:

- **Long-press a chip** in the app bar. A menu:
  - **Open on Launch** (or **Opens on Launch** ✓, disabled, on the chip that
    already does);
  - **Move Left**, **Move Right** (each disabled at its end of the row);
  - **Edit Gateways…**, which opens Settings (the list below);
  - a divider, then **Forget "bh-vm"…** (destructive).
  The chip in use has the same menu; a tap on it still does nothing.
- **Forget "bh-vm"…** asks first: *Forget "bh-vm"?* with *Latchkey will no
  longer list it.* For the gateway in use it adds *You will be switched to
  chonk first.* (or *…and asked to choose another gateway*, when it is the
  last). Forget / Cancel. The chip leaves the row at once, no relaunch.
- **Forgetting the gateway in use** switches first: to the default; if the
  default is the one being forgotten, to the first chip left; with none left,
  to the gateway picker.
- **Forgetting the default** makes the first chip left the default.
- **A cold launch opens the default.** Switching (chip, Settings, picker,
  share sheet) changes the gateway in use, never the default. Adding a
  gateway puts its chip at the end of the row and does not make it the
  default, except the very first gateway, which has to be.
- **Chips stay in the owner's order.** A switch moves nothing (issue #7
  still holds). Today's order (by name) is kept on upgrade.
- **Settings → Gateway** lists the remembered gateways in chip order. The
  one in use has its checkmark as today; the default has a second line,
  *Opens on launch*. Every row, the one in use included, has the same
  long-press menu (Move Up / Move Down there), a trailing swipe **Forget**
  and a leading swipe **Open on Launch**. The section header has **Edit**:
  drag handles to reorder, and the red minus to forget (no second
  confirmation: Edit → minus → Delete is already three steps).

Failing:

- **The default does not answer at launch** (chonk asleep, its serve
  down): the launch still opens it and F4 shows the real failure, with
  *Choose another gateway*; the chips are one scroll-up away. Nothing
  switches by itself, and the setting is untouched, so the next launch
  tries chonk again. Why not fall back automatically: (1) a sleeping
  machine is the common case and it often answers a few seconds later;
  (2) the share sheet posts into the gateway in use, and silently landing
  on a different crew is worse than a visible failure; (3) a fallback
  needs a probe of every other gateway before anything is shown, which is
  F22 §3's excluded cost.
- **The default is not on this tailnet** (the node moved tailnets): as
  today for any gateway the tailnet does not carry — the page's
  availability check says so, and the chips offer the rest.
- **The default was forgotten**: the first chip left is the default (above);
  no gateway is ever "default" without being in the list.
- **The list is full (8)** and a ninth is added: the last chip that is
  neither the default nor the new one is dropped, and the log says which.

## 3. Non-goals

- **Not F28.** No wide-screen single chip, no iPad menu bar. The menu items
  and their actions are built so F28's chip menu can use them unchanged
  (§4.3), including the reserved Forget slot.
- **No default marker on the chip.** Considered: a small glyph or dot. Not
  drawn because (a) the row is already the scarcest width in the app —
  eight chips scroll on an iPhone, and a glyph adds ~14 pt to one of them;
  (b) issue #7 established that a chip's width must not change except by
  the owner's own action, and an overlay that takes no width is a mark
  nobody can read without being told; (c) straight after a launch the
  default *is* the chip in use, so the mark would mostly repeat the solid
  fill. The menu says it (*Opens on Launch* ✓) and Settings says it in
  words. §8 asks Olof to confirm.
- **No auto-fallback** at launch (§2, Failing).
- **No restoring the last gateway on an eviction relaunch.** iOS killing
  the app in the background makes the next open a cold launch, which opens
  the default. That is what was asked for; §8 notes it.
- No per-workspace or per-device defaults beyond the existing workspace.

## 4. Design

**Invariants this must not break** (see `../../app/AGENTS.md`):
- the split tunnel decides what goes through the proxy; only tailnet hosts
  do — the chip's tap and the forget-switch both go through the existing
  rule check before `selectGateway`;
- `allowFailover` stays false;
- ATS stays on with no exceptions; HTTPS only — the list stays https origins;
- D1: no app or node logs leave the device;
- a vendored-tree change is its own commit (R16) — none here.

### 4.1 Store (`WorkspaceStore.swift`, pure, host-tested)

Two new optional keys on `WorkspaceDefinition`, added to `CodingKeys` and to
the tolerant `init(from:)` (absent is normal, a wrong type is a noted
repair):

- `gateways: [String]?` — the remembered gateways **in the owner's order**.
- `defaultGateway: String?` — the origin a cold launch opens.

`knownGateways` (F5, most-recent-first) is read only to migrate, then
written as nil.

Functions on `WorkspaceDefinition`:

- `knownGatewayOrigins` — `gateways`, or before migration the migrated
  order of the legacy list; https origins, each once, at most 8. Every
  existing caller (Settings, chips, the share mirror) keeps working.
- `defaultGatewayOrigin: String?` — `defaultGateway` if it is in the list.
- `launchGateway: String` — `defaultGatewayOrigin ?? homePageURL`.
- `migrateGatewayList() -> Bool` — if `gateways` is nil: the legacy list
  plus the gateway in use, **sorted by name** (today's chip order), becomes
  `gateways`; `defaultGateway`, if nil, becomes the gateway in use
  (`homePageURL`, today's launch behaviour), else the first; legacy list
  cleared. Idempotent; true when it changed something.
- `rememberGateway(_:)` — a known origin: no change (a switch reorders
  nothing). A new one: appended; the first ever also becomes the default;
  past 8, the last entry that is neither the default nor the new one is
  dropped.
- `forgetGateway(_:)` — removed; if it was the default, the first left
  becomes it (nil when none).
- `setDefaultGateway(_:)` — remembers it if needed, then sets it.
- `moveGateway(_:by:)` — ±1 within bounds; `moveGateways(from:to:)` — the
  semantics of SwiftUI's `move(fromOffsets:toOffset:)`, for Edit mode.
- `gatewayAfterForgetting(_:current:) -> String` — where the page goes
  when the gateway in use is forgotten: the default if it is not the one
  forgotten, else the first left, else `""` (the picker).

### 4.2 Workspace and launch

- `WorkspaceManager.init`: after the test hooks, every definition gets
  `migrateGatewayList()`; the existing up-front `persist()` writes it.
  Test hooks: `-UITestKnownGateways` now sets the legacy list and clears
  `gateways` and `defaultGateway`, so a test's list migrates exactly as an
  upgrade does (by name, default = the home page). `-UITestResetHomePage`
  also clears `defaultGateway`, so those tests still reach the picker.
- `Workspace.init`: `HomePage(url: persistable(definition.launchGateway))`,
  and a log line `Launch: opening <default> (the default; last in use
  <homePageURL>)` when the two differ.
- `Workspace` actions, the one set every surface calls (§4.3):
  `makeDefaultGateway(_:)`, `moveGateway(_:by:)`, `moveGateways(from:to:)`,
  `forgetGateway(_:)`. Forgetting the gateway in use computes
  `gatewayAfterForgetting` first, forgets, then switches there through the
  same path as `selectGateway` (a reset session, the home tab reopened), or
  to `""` (the picker). Each logs (`Gateway default: …`, `Gateway order: …`,
  `Gateway forgotten: … (in use; switching to …)`).
- `selectGateway` is unchanged in shape; `rememberGateway` no longer
  reorders.

### 4.3 The menu (`App/Browser/GatewayMenu.swift`, new)

- `struct GatewayListActions` — closures `makeDefault`, `move(origin, by)`,
  `forget` (asks: sets the pending origin), `editList` (optional). Built in
  one place per surface from the workspace.
- `struct GatewayMenuItems: View` — given `origin`, `isDefault`,
  `canMoveEarlier`, `canMoveLater`, the axis words (`Move Left/Right` in the
  row, `Move Up/Down` in Settings and F28's menu), and the actions: the
  items of §2 in that order. Identifiers `gateway-menu-default`,
  `gateway-menu-earlier`, `gateway-menu-later`, `gateway-menu-edit`,
  `gateway-menu-forget`. F28's chip menu puts this view after its gateway
  list.
- `View.gatewayForgetConfirmation(pending:current:next:onForget:)` — the
  confirmation dialog of §2, worded from `gatewayAfterForgetting`. The
  destructive button is `gateway-forget-confirm`.

### 4.4 Row and Settings

- `GatewayChipState.order(current:known:)` — the known order as given, the
  gateway in use appended if (unusually) absent; `[]` with none in use.
- `GatewayRow` takes `defaultOrigin` and `actions`; each chip gets
  `.contextMenu { GatewayMenuItems }` applied **outside** `.disabled`, so the
  chip in use (disabled as a button) still has its menu. The row carries the
  confirmation.
- `DashboardContent.gatewayRow` builds the actions from the workspace;
  *Edit Gateways…* is `onSettings`.
- `GatewaySwitcherRows`: one `ForEach` over the known list in order (the
  current row keeps `gateway-current`, the others `gateway-switch-<host>`),
  with `.onMove`, `.onDelete`, the context menu, the swipes of §2 (Forget:
  `gateway-forget-<host>`, Open on Launch: `gateway-make-default-<host>`) and
  the *Opens on launch* line (`gateway-default-note`, the row's label gains
  ", opens on launch"). Found-but-unused rows stay after it, unchanged.
  The section header gets an `EditButton` (`gateway-edit`).
- `SettingsViewModel` publishes `defaultGateway` from the definition and
  forwards the four actions.

## 5. State and migration

Persisted in `workspaces.json`, per workspace: `gateways` (ordered https
origins, ≤ 8) and `defaultGateway` (an origin in that list). On the first
launch of this build, a definition without `gateways` is migrated once
(§4.1): the chips keep today's order (by name) and the default is the
gateway in use at that moment — what that launch would have opened anyway.
So **for Olof, if bh-vm was last in use, bh-vm is the default after the
upgrade; one long-press → Open on Launch on chonk fixes it for good.**
An older build reading the new file ignores the two keys, finds no
`knownGateways`, and seeds its list from the gateway in use (F5's
upgrade path), losing nothing else.

## 6. End-to-end tests

L1 (`scripts/test-offline.sh`), fixture peers `dash` and `gw`. `gw` is
mapped by the stub proxy but nothing serves it in L1, so its load fails;
the evidence is the proxy journal's CONNECT, which is what a page load
dials first.

| Test | Suite | Asserts | Shown to fail by |
|---|---|---|---|
| `testTheChipMenuMakesTheDefaultThatALaunchOpens` | L1 | Known `dash, gw`, dash in use. Long-press the gw chip: the menu has Open on Launch; tap it. Relaunch the same workspace with dash still the gateway last in use: the journal's first tailnet CONNECT is `gw:443`, none to `dash` before the bar is summoned, and the gw chip is "in use" | Before the change: no menu item. With `launchGateway` returning `homePageURL`: the relaunch dials dash |
| `testTheChipMenuMovesAndForgetsTheGatewayInUse` | L1 | Known `dash, gw`; long-press dash → Move Right: gw's chip is left of dash's. Long-press dash (in use, the default) → Forget "dash"…: the dialog says it switches to gw; Forget: dash's chip is gone without a relaunch, the journal has a CONNECT to `gw:443`, gw is in use | Before the change: no menu. With the forget not switching away: dash stays in use |
| `testSettingsMarksTheDefaultAndEditForgetsTheGatewayInUse` | L1 | Settings lists dash then gw, dash's row says it opens on launch; Edit → delete on the current row: dash's row is gone, gw is current, and the row in the bar matches | With `.onDelete` not switching away: dash stays current |
| `testTheSwitcherListsTheCurrentGatewayAndSwitchesToAnother` (amended) | Discovery | After switching dash → gw, a relaunch opens **dash** (the default), and gw is remembered | Inverted from F5's "the relaunch opens gw", which is the bug |

Host, in `make test-policy`:

- `scripts/test-workspace-store.sh`, section F30: migration (by name,
  default = the gateway in use, legacy cleared, idempotent; an old JSON
  document decodes and migrates); a new gateway appends and **the default
  survives adding and switching to it** (chonk/bh-vm); a switch reorders
  nothing; forget the default → the first left; forget the last → none;
  moves at the ends are no-ops; `moveGateways` matches SwiftUI's
  semantics; the cap keeps the default; `launchGateway` is the default, not
  the gateway last in use; save → load keeps order and default;
  `gatewayAfterForgetting` in each case. F5's "most recent first" rows are
  rewritten to the new order.
- `scripts/test-gateway-row.sh`: `order` keeps the given order.

Each host row was shown to fail by breaking the function it pins (§9).

**Device check**

1. Long-press the chonk chip; choose Open on Launch. Switch to bh-vm, then
   force-quit Latchkey and open it again: chonk opens.
2. Long-press a chip; Move Left / Move Right reorder the row, and the order
   survives a relaunch.
3. Add a gateway with + and switch to it: its chip appears at the end, and
   the next launch still opens chonk.
4. Long-press the chip in use; Forget "…"…: the dialog says where you go;
   after Forget the chip is gone and the page is on the gateway it named.
5. Settings → Gateway: chonk's row says *Opens on launch*; Edit lets you
   drag rows and delete one, including the one in use.
6. With chonk asleep or its serve stopped, launch: chonk's failure page
   shows, with Choose another gateway; chonk is still the default after
   switching away and relaunching once it is back. (owner only)

## 7. Acceptance criteria

1. A cold launch opens the default, whatever was used last — L1 test 1 (the
   proxy journal), and the `Launch: opening …` log line.
2. Adding or switching never changes the default — host test (chonk/bh-vm).
3. Each chip, including the one in use, can be reordered, made the default,
   and forgotten from its long-press menu, and the row updates without a
   relaunch — L1 tests 1–2.
4. Settings shows the default and edits the same list — L1 test 3.
5. Upgrade keeps the chip order and opens what the old build would have —
   host test (migration).
6. Issue #14's check: a manually added gateway, in use or not, can be
   removed with a visible action — L1 test 2, device check 4.

## 8. Open questions and owner actions

1. **No marker on the default chip** (§3). If Olof wants one, the cheapest
   is a 4 pt dot under the chip's name, outside its 26 pt body and inside
   its 44 pt target, which takes no width.
2. **Eviction relaunch opens the default** (§3). If being sent back to
   chonk after iOS killed the app in the background feels wrong, the
   alternative is restoring the gateway in use when the app was last
   *suspended* within, say, an hour, and the default otherwise.
3. **After upgrading, check which chip opens on launch** (§5) and set chonk
   once if it is not.

## 9. Log

2026-12-06: spec (`824316e81`), then built the same day.

**Built as specced**, with these details settled while building:

- The row's host is a small `GatewayRowHost` view observing the workspace:
  `DashboardContent` does not watch `Workspace.definition`, so a reorder or
  a new default would not have redrawn the chips.
- Test hooks: `-UITestHomePage X` now also makes X the default (the test's
  page is what the launch opens, as before F30); `-UITestResetHomePage`
  clears the list and the default (the picker, as before);
  `-UITestKnownGateways` clears both and lets them migrate, as an upgrade
  does. The L1 launch helper gained `pinHomePage:` so a relaunch can open
  what a real launch would.
- Past the cap, the entry dropped is the last that is neither the default
  nor the new one.

**Host tests** (`make test-policy`): workspace store 43 documents plus the
F30 section, all passing; gateway row 45/45. Each was shown to fail by a
mutation of the code it pins, run and reverted:

| Mutation | Rows that failed |
|---|---|
| `launchGateway` returns `homePageURL` (the old behaviour) | 3, incl. "a launch opens chonk, not bh-vm" |
| `rememberGateway` moves a gateway to the front (F5's recency) | 19 |
| `forgetGateway` leaves a stale default | 3 |
| Edit's `moveGateways` inserts at the raw destination | 1 |
| migration keeps recency instead of name order | 2 |
| migration's default is the first chip, not the one in use | 1 |
| `gatewayAfterForgetting` ignores the default | 1 |
| the cap may drop the default | 1 |
| `GatewayChipState.order` sorts by name | 3 |

Three of these first survived: the test inputs were already in name order,
the default coincided with the first chip, and no drag landed mid-list.
The rows were tightened until each mutant was caught.

`make test-policy` as a whole: every F30 row passes; F16's
`test-loopback-stalls.sh` failed its 100 ms timing slack twice (0.40–0.44
s) on a host at load 5–8 while another worker ran. It compiles only
`App/Network/LoopbackHealth.swift`, which F30 does not touch.

**L1 and Discovery: compiled, not run.** `xcodebuild build-for-testing`
(Testing configuration) succeeds with the three new L1 tests and the
amended Discovery test. No simulator could boot: CoreSimulator is now
1174.21 (F29's blocker is gone), but from this agent's process context it
logs "Unable to discover any Simulator runtimes": the iOS 27.0 runtime
image is mounted and Ready, yet its cryptex mount answers "Permission
denied", and every device reads "runtime profile not found". Owed, on a
host where `xcrun simctl list runtimes` lists iOS:

1. `scripts/test-offline.sh --build`, all of L1, quoting the count; then
   the three F30 tests' fail-demos: with `launchGateway` returning
   `homePageURL` (test 1), `Workspace.forgetGateway` not switching away
   (tests 2–3), and on the tree before F30 (no menu, test 1–2).
2. `scripts/test-discovery.sh`: the amended switcher test.
3. Refresh `scripts/l1-durations.txt` for the three new tests.
