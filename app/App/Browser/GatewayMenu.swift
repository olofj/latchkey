// Copyright (c) 2026 Olof Johansson
// SPDX-License-Identifier: BSD-3-Clause

//
//  GatewayMenu.swift
//  Latchkey
//
//  F30: what can be done to one remembered gateway, as menu items: make it
//  the one a cold launch opens, move it, edit the whole list, forget it. The
//  same items serve every surface: a chip's long-press menu in the app bar,
//  a Settings row's, and F28's wide-screen chip menu when that is built.
//  The actions are the workspace's (`Workspace.makeDefaultGateway` and
//  friends); forgetting asks first (`gatewayForgetConfirmation`).
//

import SwiftUI

/// The edits a surface offers, bound to one workspace.
struct GatewayListActions {
    var makeDefault: (String) -> Void
    /// -1 earlier, +1 later.
    var move: (String, Int) -> Void
    /// Asks: the surface shows `gatewayForgetConfirmation` for it.
    var requestForget: (String) -> Void
    /// The whole list (Settings). nil where the surface is that list.
    var editList: (() -> Void)?
}

/// The items for one gateway, in F30 §2's order.
struct GatewayMenuItems: View {
    let origin: String
    let isDefault: Bool
    let canMoveEarlier: Bool
    let canMoveLater: Bool
    /// "Left"/"Right" in the row, "Up"/"Down" in a list or menu.
    let earlierWord: String
    let laterWord: String
    let actions: GatewayListActions

    var body: some View {
        if isDefault {
            Button {} label: { Label("Opens on Launch", systemImage: "checkmark") }
                .disabled(true)
                .accessibilityIdentifier("gateway-menu-default")
        } else {
            Button { actions.makeDefault(origin) } label: { Label("Open on Launch", systemImage: "house") }
                .accessibilityIdentifier("gateway-menu-default")
        }
        Button { actions.move(origin, -1) } label: {
            Label("Move \(earlierWord)", systemImage: earlierWord == "Left" ? "arrow.left" : "arrow.up")
        }
        .disabled(!canMoveEarlier)
        .accessibilityIdentifier("gateway-menu-earlier")
        Button { actions.move(origin, 1) } label: {
            Label("Move \(laterWord)", systemImage: laterWord == "Right" ? "arrow.right" : "arrow.down")
        }
        .disabled(!canMoveLater)
        .accessibilityIdentifier("gateway-menu-later")
        if let editList = actions.editList {
            Button(action: editList) { Label("Edit Gateways…", systemImage: "list.bullet") }
                .accessibilityIdentifier("gateway-menu-edit")
        }
        Divider()
        Button(role: .destructive) { actions.requestForget(origin) } label: {
            Label("Forget \u{201C}\(GatewayChipState.shortName(origin))\u{201D}…", systemImage: "trash")
        }
        .accessibilityIdentifier("gateway-menu-forget")
    }
}

extension View {
    /// F30 §2: "Forget "bh-vm"?", saying where the page goes when it is the
    /// gateway in use. `next` is `WorkspaceDefinition.gatewayAfterForgetting`.
    func gatewayForgetConfirmation(pending: Binding<String?>, current: String,
                                   next: @escaping (String) -> String,
                                   onForget: @escaping (String) -> Void) -> some View {
        let name = pending.wrappedValue.map(GatewayChipState.shortName) ?? ""
        return confirmationDialog("Forget \u{201C}\(name)\u{201D}?",
                                  isPresented: Binding(get: { pending.wrappedValue != nil },
                                                       set: { if !$0 { pending.wrappedValue = nil } }),
                                  titleVisibility: .visible,
                                  presenting: pending.wrappedValue) { origin in
            Button("Forget", role: .destructive) { onForget(origin) }
                .accessibilityIdentifier("gateway-forget-confirm")
            Button("Cancel", role: .cancel) {}
        } message: { origin in
            Text(gatewayForgetMessage(origin, current: current, next: next(origin)))
        }
    }
}

private func gatewayForgetMessage(_ origin: String, current: String, next: String) -> String {
    var text = "Latchkey will no longer list it."
    guard origin == current else { return text }
    text += next.isEmpty
        ? " It is in use: you will be asked to choose another gateway."
        : " It is in use: you will be switched to \(GatewayChipState.shortName(next)) first."
    return text
}
