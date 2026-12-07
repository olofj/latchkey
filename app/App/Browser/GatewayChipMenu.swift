// Copyright (c) 2026 Olof Johansson
// SPDX-License-Identifier: BSD-3-Clause

//
//  GatewayChipMenu.swift
//  Latchkey
//
//  F28: the wide bar's one chip, "● chonk ▾". A tap opens its menu: every
//  remembered gateway (a check on the one in use), Find Gateways…, Reload,
//  Mute Dashboard Sounds, Settings…, then F30's edits for the gateway in use.
//  Every action is the window's `GatewayCommandTarget`, the menu bar's too.
//

import SwiftUI

struct GatewayChipMenu: View {
    let target: GatewayCommandTarget

    /// The gateway whose Forget… was chosen, while the dialog asks.
    @State private var pendingForget: String?

    var body: some View {
        Menu {
            Section {
                ForEach(target.items, id: \.origin) { item in
                    GatewayMenuToggle(item: item, select: target.select)
                }
                Button { target.findGateways() } label: {
                    Label("Find Gateways…", systemImage: "plus.magnifyingglass")
                }
                .disabled(!target.canPresent())
                .accessibilityIdentifier("gateway-menu-find")
            }
            Section {
                Button { target.reload() } label: { Label("Reload", systemImage: "arrow.clockwise") }
                    .accessibilityIdentifier("gateway-menu-reload")
                ChirpMuteToggle()
                Button { target.openSettings() } label: { Label("Settings…", systemImage: "gearshape") }
                    .disabled(!target.canPresent())
                    .accessibilityIdentifier("gateway-menu-settings")
            }
            // F30 §4.3: its items, for the gateway the chip names. Edit
            // Gateways… is Settings, which the section above has too.
            if let index = target.items.firstIndex(where: \.isCurrent) {
                Section(target.items[index].title) {
                    GatewayMenuItems(origin: target.current,
                                     isDefault: target.current == target.defaultOrigin,
                                     canMoveEarlier: index > 0,
                                     canMoveLater: index < target.items.count - 1,
                                     earlierWord: "Up", laterWord: "Down",
                                     actions: GatewayListActions(
                                        makeDefault: target.listActions.makeDefault,
                                        move: target.listActions.move,
                                        requestForget: { pendingForget = $0 },
                                        editList: nil))
                }
            }
        } label: {
            label
        }
        .menuOrder(.fixed)
        .accessibilityIdentifier("gateway-chip-menu")
        .accessibilityLabel(accessibilityText)
        .accessibilityHint("Shows gateways, Settings, reload and mute")
        .gatewayForgetConfirmation(pending: $pendingForget, current: target.current,
                                   next: target.nextAfterForgetting, onForget: target.forget)
    }

    private var currentItem: GatewayMenuEntry? { target.items.first(where: \.isCurrent) }

    private var accessibilityText: String {
        guard let item = currentItem else { return "Gateway" }
        return item.subtitle.isEmpty ? "Gateway, \(item.title)" : "Gateway, \(item.title), \(item.subtitle)"
    }

    /// The in-use chip's look (F22), with a chevron: 26 pt in a 44 pt target.
    private var label: some View {
        HStack(spacing: 5) {
            let light = currentItem?.light ?? .muted
            Image(systemName: GatewayChipLook.symbol(light))
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Color.white)
                .frame(width: 12, height: 12)
            Text(currentItem?.title ?? GatewayChipState.shortName(target.current))
                .font(.system(size: 12, weight: .bold))
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 200, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
            Image(systemName: "chevron.down")
                .font(.system(size: 9, weight: .bold))
        }
        .foregroundStyle(Color.white)
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background { RoundedRectangle(cornerRadius: 6).fill(GatewayChipLook.inUseFill) }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}
