// Copyright (c) 2026 Olof Johansson
// SPDX-License-Identifier: BSD-3-Clause

//
//  AppBarLayout.swift
//  Latchkey
//
//  F28: the pure half of the wide-screen bar. Which layout a column width
//  gets, what the gateway menus list, and the Settings → Diagnostics layout
//  line. Foundation only, so `scripts/test-gateway-menu.sh` pins it on the
//  host.
//

import Foundation

/// The app bar's two shapes (F28 §4 stage 2). Narrow: F22's chip row, the +,
/// the mute and the gear. Wide: one chip naming the gateway in use, and
/// everything else in its menu.
nonisolated enum AppBarLayout: String, Equatable, Sendable {
    case row, chip

    /// Provisional (F28 §4): KiroCrew shows its own remote pills, the row
    /// ours collides with, from well below this, and every iPhone before the
    /// Duo is narrower in portrait (the Pro Max column is 440 pt). Stage 0's
    /// KiroCrew breakpoint row and the Duo's layout line may move it.
    static let wideThreshold: Double = 600

    /// The trigger is the measured column width, never the idiom or the size
    /// class (F28 §4: the Duo's are unknown, and the collision is a width).
    static func style(columnWidth: Double) -> AppBarLayout {
        columnWidth >= wideThreshold ? .chip : .row
    }
}

/// One gateway in the chip's menu and the iPad's Gateways menu: the same
/// table for both, and the chip row's own state, so the three never disagree.
nonisolated struct GatewayMenuEntry: Equatable, Sendable {
    let origin: String
    /// The chip's text (`GatewayChipState.shortName`).
    let title: String
    /// The state word, "" when there is none to show. A gateway nothing has
    /// probed yet shows none: no one is checking it (F28 §4 stage 1).
    let subtitle: String
    let light: GatewayChipState.Light
    let isCurrent: Bool
    /// Whether choosing it switches: the chip's `tappable`.
    let isEnabled: Bool
    /// The digit of its ⌃⌘ shortcut, 1…8 by position; nil past the eighth.
    let shortcut: Int?
}

nonisolated enum GatewayMenuTable {
    /// F22 remembers at most eight; one shortcut each.
    static let maxShortcuts = 8

    /// `order` is `GatewayChipState.order`. `load` is the page's, for the
    /// gateway in use; `carried` says whether the tailnet routes an origin's
    /// host; `verdicts` are `GatewayHealth`'s last.
    static func items(order: [String], current: String, load: GatewayChipState.Load,
                      ready: Bool, carried: (String) -> Bool,
                      verdicts: [String: GatewayChipState.Verdict]) -> [GatewayMenuEntry] {
        order.enumerated().map { index, origin in
            let isCurrent = origin == current
            let verdict = verdicts[origin]
            let state: GatewayChipState = isCurrent
                ? .current(load)
                : .other(ready: ready, carried: carried(origin), verdict: verdict)
            // The chip says "checking" for an unprobed gateway because the
            // row is about to probe it. A menu opened with the bar away has
            // nothing probing, so it says nothing rather than something false.
            let unprobed = !isCurrent && ready && carried(origin) && verdict == nil
            return GatewayMenuEntry(origin: origin,
                                    title: GatewayChipState.shortName(origin),
                                    subtitle: unprobed ? "" : state.word,
                                    light: state.light,
                                    isCurrent: isCurrent,
                                    isEnabled: state.tappable,
                                    shortcut: index < maxShortcuts ? index + 1 : nil)
        }
    }
}

/// Settings → Diagnostics → Layout (F28 stage 0): what the owner reads off a
/// device this Mac cannot attach to, the Duo above all.
nonisolated struct LayoutReport: Equatable, Sendable {
    var idiom: String
    var horizontalClass: String
    var verticalClass: String
    var windowWidth: Double
    var windowHeight: Double
    var scale: Double
    var safeTop: Double
    var safeLeft: Double
    var safeBottom: Double
    var safeRight: Double
    /// The app bar's column, as last laid out; nil before the dashboard was.
    var columnWidth: Double?
    /// The page's last scroll-extent report (F15); nil before one.
    var lastExtent: Double?

    /// One line, the same shape everywhere, so a screenshot of it is enough:
    /// `phone, w compact h regular, window 402×874 pt @3x, safe t62 l0 b34
    /// r0, bar 402 pt → row, extent 1234 pt`.
    var line: String {
        func n(_ v: Double) -> String { String(Int(v.rounded())) }
        func scaleText(_ v: Double) -> String {
            v == v.rounded() ? "@\(Int(v))x" : String(format: "@%.2fx", v)
        }
        var parts = [idiom,
                     "w \(horizontalClass) h \(verticalClass)",
                     "window \(n(windowWidth))×\(n(windowHeight)) pt \(scaleText(scale))",
                     "safe t\(n(safeTop)) l\(n(safeLeft)) b\(n(safeBottom)) r\(n(safeRight))"]
        if let columnWidth {
            parts.append("bar \(n(columnWidth)) pt → \(AppBarLayout.style(columnWidth: columnWidth).rawValue)")
        } else {
            parts.append("bar not laid out")
        }
        parts.append(lastExtent.map { "extent \(n($0)) pt" } ?? "extent none")
        return parts.joined(separator: ", ")
    }
}
