// Copyright (c) 2026 Olof Johansson
// SPDX-License-Identifier: BSD-3-Clause

// Host-only tests for App/Browser/AppBarLayout.swift (F28 §6):
// testGatewayMenuMatchesTheChipTable, testBarLayoutFollowsColumnWidth, and
// the Diagnostics layout line.
//
// Run:  make test-policy     (or: scripts/test-gateway-menu.sh)

import Foundation

var failures = 0
var checks = 0

func expect(_ cond: Bool, _ what: String) {
    checks += 1
    if !cond { failures += 1; print("  FAIL: \(what)") }
}

func section(_ name: String) { print("\n== \(name)") }

typealias S = GatewayChipState

let chonk = "https://chonk.tail1234.ts.net"
let box = "https://box.tail1234.ts.net"
let bhvm = "https://bh-vm.tail1234.ts.net:8443"
let off = "https://gone.tail1234.ts.net"

func items(order: [String], current: String, load: S.Load = .committed, ready: Bool = true,
           notCarried: Set<String> = [], verdicts: [String: S.Verdict] = [:]) -> [GatewayMenuEntry] {
    GatewayMenuTable.items(order: order, current: current, load: load, ready: ready,
                           carried: { !notCarried.contains($0) }, verdicts: verdicts)
}

section("testGatewayMenuMatchesTheChipTable: order and names")
do {
    // The owner's order, not by name and not by recency (F30): chonk first.
    let order = [chonk, box, bhvm]
    let menu = items(order: order, current: box,
                     verdicts: [chonk: .answering, bhvm: .notAnswering])
    expect(menu.map(\.origin) == order,
           "the chips' order: got \(menu.map(\.origin)), want \(order)")
    expect(menu.map(\.title) == ["chonk", "box", "bh-vm:8443"],
           "titles are the chips' short names: \(menu.map(\.title))")
    expect(menu.map(\.isCurrent) == [false, true, false], "the check is on the one in use")
}

section("testGatewayMenuMatchesTheChipTable: every row of F22 §4's table")
do {
    let menu = items(order: [chonk, box, bhvm, off], current: chonk, load: .connecting,
                     notCarried: [off], verdicts: [box: .answering, bhvm: .notGateway, off: .answering])
    let c = menu[0], b = menu[1], v = menu[2], o = menu[3]
    expect(c.light == .warn && c.subtitle == "connecting" && !c.isEnabled,
           "in use, connecting: warn, 'connecting', not a switch (\(c))")
    expect(b.light == .ok && b.subtitle == "answering" && b.isEnabled, "answering: ok, enabled (\(b))")
    expect(v.light == .danger && v.subtitle == "not KiroCrew" && v.isEnabled,
           "not a gateway: danger, still enabled, as the chip (\(v))")
    expect(o.light == .muted && o.subtitle == "not on this tailnet" && !o.isEnabled,
           "not carried: disabled whatever the stale verdict says (\(o))")

    for load in [S.Load.committed, .connecting, .failed, .idle] {
        let row = items(order: [chonk], current: chonk, load: load)[0]
        let chip = S.current(load)
        expect(row.light == chip.light && row.subtitle == chip.word && row.isEnabled == chip.tappable,
               "in use, \(load): the menu says what the chip says")
    }
    for verdict in [S.Verdict.answering, .checking, .notGateway, .notAnswering] {
        let row = items(order: [chonk, box], current: chonk, verdicts: [box: verdict])[1]
        let chip = S.other(ready: true, carried: true, verdict: verdict)
        expect(row.light == chip.light && row.subtitle == chip.word && row.isEnabled == chip.tappable,
               "other, \(verdict): the menu says what the chip says")
    }

    let down = items(order: [chonk, box], current: chonk, ready: false, verdicts: [box: .answering])[1]
    expect(down.subtitle == "tailnet not connected" && !down.isEnabled && down.light == .muted,
           "tailnet not up: every other gateway disabled (\(down))")
}

section("testGatewayMenuMatchesTheChipTable: nothing is checking an unprobed gateway")
do {
    let unprobed = items(order: [chonk, box], current: chonk)[1]
    expect(unprobed.subtitle == "", "no verdict: no subtitle, not 'checking' (\(unprobed.subtitle))")
    expect(unprobed.isEnabled, "and it can still be chosen, as its chip can")
    let probing = items(order: [chonk, box], current: chonk, verdicts: [box: .checking])[1]
    expect(probing.subtitle == "checking", "a probe in flight does say so")
}

section("testGatewayMenuMatchesTheChipTable: ⌃⌘n only for positions 1–8")
do {
    let nine = (1...9).map { "https://g\($0).tail1234.ts.net" }
    let menu = items(order: nine, current: nine[8])
    expect(menu.prefix(8).map(\.shortcut) == (1...8).map { Optional($0) },
           "positions 1–8 get 1–8: \(menu.map(\.shortcut))")
    expect(menu[8].shortcut == nil, "the ninth (the one in use, not remembered) gets none")
    let two = items(order: [box, chonk], current: chonk)
    expect(two.map(\.shortcut) == [1, 2], "the shortcut is the position, not the name's")
    expect(items(order: [], current: "").isEmpty, "no gateway in use: no items")
}

section("testBarLayoutFollowsColumnWidth")
do {
    let cases: [(String, Double, AppBarLayout)] = [
        ("iPhone 17 portrait", 402, .row),
        ("iPhone 17 Pro Max portrait", 440, .row),
        ("just under the threshold", 599.5, .row),
        ("at the threshold", 600, .chip),
        ("iPhone Duo portrait (screenshot estimate, ~668 pt)", 668, .chip),
        ("iPhone 17 landscape column (874 less 2 × 62)", 750, .chip),
        ("iPad Pro 11-inch portrait", 834, .chip),
        ("iPad Pro 13-inch landscape", 1376, .chip),
        ("not laid out yet", 0, .row),
    ]
    for (name, width, want) in cases {
        let got = AppBarLayout.style(columnWidth: width)
        expect(got == want, "\(name), \(width) pt: \(got), want \(want)")
    }
}

section("the layout line (Settings → Diagnostics)")
do {
    var r = LayoutReport(idiom: "phone", horizontalClass: "compact", verticalClass: "regular",
                         windowWidth: 402, windowHeight: 874, scale: 3,
                         safeTop: 62, safeLeft: 0, safeBottom: 34, safeRight: 0,
                         columnWidth: 402, lastExtent: 1234.4)
    let want = "phone, w compact h regular, window 402×874 pt @3x, safe t62 l0 b34 r0, bar 402 pt → row, extent 1234 pt"
    expect(r.line == want, "phone line:\n    got  \(r.line)\n    want \(want)")
    r.columnWidth = nil
    r.lastExtent = nil
    r.scale = 2.61
    expect(r.line.hasSuffix("@2.61x, safe t62 l0 b34 r0, bar not laid out, extent none"),
           "unmeasured, and a fractional scale: \(r.line)")
    r.columnWidth = 834
    expect(r.line.contains("bar 834 pt → chip"), "a wide column names its layout: \(r.line)")
}

print("\n\(checks - failures)/\(checks) checks passed")
exit(failures == 0 ? 0 : 1)
