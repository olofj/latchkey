// Copyright (c) 2026 Olof Johansson
// SPDX-License-Identifier: BSD-3-Clause

//
//  GatewayCommands.swift
//  Latchkey
//
//  F28: what one window can do with its gateways, published for the menu
//  bar (iPad) and read by the wide bar's chip menu, so both menus share
//  every action. The table is `GatewayMenuTable` (pure, host-tested).
//
//  Shortcuts: ⌃⌘1…⌃⌘8 for the gateways, not ⌘1…⌘8. KiroCrew binds ⌘1–⌘6 to
//  its own remote crews and ⌃1–⌃9 to its chats on an iPad (it reads the
//  iPad as a Mac), and iPadOS Zoom takes ⌥⌘8. F28 §8, answer 4.
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// One window's gateways and the actions on them. A value, rebuilt as its
/// inputs change; the closures reach the window's workspace and page.
struct GatewayCommandTarget {
    var items: [GatewayMenuEntry]
    var current: String
    /// F30: the gateway a cold launch opens.
    var defaultOrigin: String?
    /// False while a sheet is up: Settings… and Find Gateways… must never
    /// present a second sheet (F4 §4.7). Read live, when the item is chosen:
    /// a value from the last render can be a moment stale.
    var canPresent: () -> Bool
    var select: (String) -> Void
    var findGateways: () -> Void
    var openSettings: () -> Void
    var reload: () -> Void
    /// F30's edits, for the gateway in use in the chip's menu.
    var listActions: GatewayListActions
    var nextAfterForgetting: (String) -> String
    var forget: (String) -> Void
}

extension FocusedValues {
    @Entry var gatewayCommands: GatewayCommandTarget?
}

/// The shortcut for the n-th gateway: ⌃⌘n.
enum GatewayShortcut {
    static let modifiers: EventModifiers = [.command, .control]

    static func key(_ n: Int) -> KeyEquivalent { KeyEquivalent(Character("\(n)")) }
}

/// Where ⌘, and ⌘R are registered: in the menu bar's commands on iPad, on
/// the hidden buttons on iPhone.
enum CommandShortcuts {
    static var inMenuBar: Bool {
#if canImport(UIKit)
        UIDevice.current.userInterfaceIdiom == .pad
#else
        true
#endif
    }

    static func ifMenuBar(_ shortcut: KeyboardShortcut) -> KeyboardShortcut? {
        inMenuBar ? shortcut : nil
    }
}

/// The iPad menu bar: a Gateways menu, Settings… in the app menu, Reload and
/// Mute in View. With no focused window every item is there, disabled:
/// hiding menu items is not recommended (WWDC25 208).
///
/// ⌘, and ⌘R are here on iPad only. On an iPhone these commands carry no
/// shortcut (L1, F28 §9), so the hidden buttons in `DashboardContent` keep
/// them there, as before F28: one registration per shortcut either way.
struct GatewayCommands: Commands {
    @FocusedValue(\.gatewayCommands) private var target

    var body: some Commands {
        CommandMenu("Gateways") {
            if let target {
                ForEach(target.items, id: \.origin) { item in
                    GatewayMenuToggle(item: item, select: target.select)
                        .keyboardShortcut(item.shortcut.map {
                            KeyboardShortcut(GatewayShortcut.key($0), modifiers: GatewayShortcut.modifiers)
                        })
                }
                Divider()
            }
            // Enabled whenever there is a window, and inert while a sheet
            // is up (`canPresent`), so a key is never passed on to the
            // system for want of a handler (F28 §9).
            Button("Find Gateways…") { target?.findGateways() }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(target == nil)
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { target?.openSettings() }
                .keyboardShortcut(CommandShortcuts.ifMenuBar(KeyboardShortcut(",", modifiers: .command)))
                .disabled(target == nil)
        }
        CommandGroup(after: .toolbar) {
            Button("Reload") { target?.reload() }
                .keyboardShortcut(CommandShortcuts.ifMenuBar(KeyboardShortcut("r", modifiers: .command)))
                .disabled(target == nil)
            ChirpMuteToggle()
                .disabled(target == nil)
        }
    }
}

/// One gateway as a menu item: its name and state word, a check on the one
/// in use; choosing another switches to it. Disabled where its chip is.
struct GatewayMenuToggle: View {
    let item: GatewayMenuEntry
    let select: (String) -> Void

    var body: some View {
        Toggle(isOn: Binding(get: { item.isCurrent },
                             set: { on in if on, !item.isCurrent { select(item.origin) } })) {
            Text(item.title)
            if !item.subtitle.isEmpty { Text(item.subtitle) }
        }
        .disabled(!item.isEnabled || item.isCurrent)
        .accessibilityIdentifier("gateway-chip-\(GatewayChipState.shown(item.origin))")
    }
}

/// F25's mute as a menu toggle: the same stored value and the same
/// notification as the bar's speaker, so the page's live path is reused.
struct ChirpMuteToggle: View {
    @AppStorage(ChirpMute.key) private var muted = true

    var body: some View {
        Toggle("Mute Dashboard Sounds", isOn: Binding(get: { muted }, set: { value in
            muted = value
            NotificationCenter.default.post(name: ChirpMute.changed, object: nil)
        }))
        .accessibilityIdentifier("gateway-menu-mute")
    }
}
