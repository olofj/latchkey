// Copyright (c) 2026 Olof Johansson
// SPDX-License-Identifier: BSD-3-Clause

//
//  LayoutDiagnosticRow.swift
//  Latchkey
//
//  F28 stage 0: Settings → Diagnostics → Layout, one line the owner reads
//  off a device this Mac cannot attach to (the iPhone Duo, the iPad): idiom,
//  size classes, window size and scale, the window's safe-area insets, the
//  app bar's column width and the layout it gets, and the page's last
//  scroll extent. Read from the dashboard's window, not from Settings,
//  which is a sheet with a size of its own. Shown, never sent (D1).
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct LayoutDiagnosticRow: View {
    @State private var line = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Layout")
            Text(line)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("diagnostics-layout")
        .onAppear { line = Self.report().line }
    }

    static func report() -> LayoutReport {
        let metrics = AppLayoutMetrics.shared
        var report = LayoutReport(idiom: "unknown", horizontalClass: "?", verticalClass: "?",
                                  windowWidth: 0, windowHeight: 0, scale: 1,
                                  safeTop: 0, safeLeft: 0, safeBottom: 0, safeRight: 0,
                                  columnWidth: metrics.columnWidth, lastExtent: metrics.lastExtent)
#if canImport(UIKit)
        report.idiom = switch UIDevice.current.userInterfaceIdiom {
        case .phone: "phone"
        case .pad: "pad"
        case .mac: "mac"
        case .vision: "vision"
        default: "other"
        }
        // The window the dashboard is in: the first foreground scene's key
        // window, or its first, which is what a sheet is presented from.
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        if let window = scene?.keyWindow ?? scene?.windows.first {
            let traits = window.traitCollection
            report.horizontalClass = Self.name(traits.horizontalSizeClass)
            report.verticalClass = Self.name(traits.verticalSizeClass)
            report.windowWidth = window.bounds.width
            report.windowHeight = window.bounds.height
            report.scale = traits.displayScale
            let insets = window.safeAreaInsets
            report.safeTop = insets.top
            report.safeLeft = insets.left
            report.safeBottom = insets.bottom
            report.safeRight = insets.right
        }
#endif
        return report
    }

#if canImport(UIKit)
    private static func name(_ sizeClass: UIUserInterfaceSizeClass) -> String {
        switch sizeClass {
        case .compact: "compact"
        case .regular: "regular"
        default: "unspecified"
        }
    }
#endif
}
