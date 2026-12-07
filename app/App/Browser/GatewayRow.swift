// Copyright (c) 2026 Olof Johansson
// SPDX-License-Identifier: BSD-3-Clause

//
//  GatewayRow.swift
//  Latchkey
//
//  F22: the app bar's row of gateways. One chip per remembered gateway, by
//  name, each with the dashboard's instance-bar light; one tap
//  on another switches to it directly. The dashboard's own instance bar
//  cannot do this from a phone: its remotes are plain-HTTP frames on the
//  gateway's loopback (F5 §5). These are gateways the app itself opens.
//
//  It lives in the bar, so it is there only when the bar is (F15): nothing
//  of it is on the page, and it adds no height. The bar puts a + after it
//  (`FindGatewaysButton`), so it shows with one gateway too, as the way to
//  a second (F22 §8 item 9).
//

import SwiftUI

struct GatewayRow: View {
    /// In the owner's order (`GatewayChipState.order`); never empty.
    let origins: [String]
    let current: String
    /// F30: the gateway a cold launch opens, for the menu's check.
    let defaultOrigin: String?
    /// F30: each chip's long-press menu.
    let actions: GatewayListActions
    /// F30: where the page goes if `origin` is forgotten (the dialog says so).
    let nextAfterForgetting: (String) -> String
    let onForget: (String) -> Void
    /// The page in use: its load is the in-use chip's light.
    @ObservedObject var page: BrowserViewModel
    /// The node: whether it has a rule set yet, and which hosts it carries.
    @ObservedObject var tsnet: TSNetModel
    @ObservedObject var health: GatewayHealth
    let onSwitch: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(Array(origins.enumerated()), id: \.element) { index, origin in
                    GatewayChip(origin: origin, inUse: origin == current, state: state(origin)) {
                        onSwitch(origin)
                    }
                    // Outside the chip's `.disabled`: the chip in use is a
                    // disabled button and still has its menu (F30 §4.4).
                    .contextMenu {
                        GatewayMenuItems(origin: origin, isDefault: origin == defaultOrigin,
                                         canMoveEarlier: index > 0, canMoveLater: index < origins.count - 1,
                                         earlierWord: "Left", laterWord: "Right",
                                         actions: GatewayListActions(
                                            makeDefault: actions.makeDefault, move: actions.move,
                                            requestForget: { pendingForget = $0 },
                                            editList: actions.editList))
                    }
                }
            }
            .padding(.horizontal, 2)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        // Chips running on past the row's end fade out rather than end in a cut.
        .mask {
            HStack(spacing: 0) {
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: 16)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("gateway-row")
        .gatewayHealthProbing(others: others, ready: ready, health: health)
        .gatewayForgetConfirmation(pending: $pendingForget, current: current,
                                   next: nextAfterForgetting, onForget: onForget)
    }

    /// The gateway whose Forget… was chosen, while the dialog asks.
    @State private var pendingForget: String?

    private var others: [String] { origins.filter { $0 != current } }

    private var ready: Bool { Self.ready(tsnet, page: page.pageState) }

    /// Whether to probe the others: the node can (a rule set with peer
    /// data), and the page in use has committed or failed. Its own load
    /// goes first: a launch dials the gateway it opens before any other
    /// (F30 §2), and a probe does not compete with it on the proxy.
    static func ready(_ tsnet: TSNetModel, page: PageState) -> Bool {
        let load = Self.load(page)
        return tsnet.proxyConfiguration != nil && tsnet.proxyPolicy?.hasPeerData == true
            && (load == .committed || load == .failed)
    }

    private func state(_ origin: String) -> GatewayChipState {
        if origin == current { return .current(Self.load(page.pageState)) }
        let host = URL(string: origin)?.host() ?? ""
        let policy = tsnet.proxyPolicy
        return .other(ready: policy?.hasPeerData == true,
                      carried: !host.isEmpty && policy?.matchingRule(for: host) != nil,
                      verdict: health.verdicts[origin])
    }

    static func load(_ state: PageState) -> GatewayChipState.Load {
        switch state {
        case .idle: return .idle
        case .holding, .connecting: return .connecting
        case .committed: return .committed
        case .failed: return .failed
        }
    }
}

/// The row's +: a dashed circle a chip's height, for "there could be more".
/// The bar puts it in a slot of its own beside the gear, not in the scroll:
/// always in reach, and where it was whatever the chips do (issue #7).
struct FindGatewaysButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
                .background(.thinMaterial, in: Circle())
                .overlay {
                    Circle().strokeBorder(Color.secondary.opacity(0.6),
                                          style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                }
                .frame(width: 34, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Find gateways")
        .accessibilityIdentifier("gateway-add")
    }
}

/// One chip: the dashboard's `e8`, in SwiftUI. A bordered 26 pt capsule-ish
/// button, 12 pt text and a light; the one in use filled solid.
///
/// Its width is the name's and nothing else (issue #7): no state, load or
/// switch may resize a chip and shift the ones after it. So the state is a
/// symbol in a fixed slot, its shape as well as its colour, and the word is
/// the accessibility value; and the name reserves its bold width always.
private struct GatewayChip: View {
    let origin: String
    let inUse: Bool
    let state: GatewayChipState
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: GatewayChipLook.symbol(state.light))
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(inUse ? Color.white : GatewayChipLook.color(state.light))
                    .frame(width: 12, height: 12)
                let name = GatewayChipState.shortName(origin)
                ZStack(alignment: .leading) {
                    Text(name).font(.system(size: 12, weight: .bold)).hidden()
                    Text(name).font(.system(size: 12, weight: inUse ? .bold : .regular))
                }
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 140, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(inUse ? Color.white : Color.primary)
            .padding(.horizontal, 8)
            .frame(height: 26)
            // Solid accent under white text: the one in use reads at a glance
            // over any page colour, light or dark. Every chip keeps an outline.
            .background {
                if inUse {
                    RoundedRectangle(cornerRadius: 6).fill(GatewayChipLook.inUseFill)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(inUse ? GatewayChipLook.inUseFill : Color.secondary.opacity(0.35),
                                  lineWidth: inUse ? 1.5 : 1)
            }
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 6))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        // Not `.plain`: it dims a disabled button, and the chip in use is
        // one. Its white text then sat on the accent washed out to #78C0F8
        // over a light page, and L1's contrast audit failed it.
        .buttonStyle(ChipButtonStyle())
        // The chip in use is not a switch, and a gateway off the tailnet may
        // not be chosen at all; the dimmed look (below, for the latter only)
        // is the not-enabled trait.
        .disabled(!state.tappable)
        .opacity(!state.tappable && !inUse ? 0.6 : 1)
        .accessibilityLabel(GatewayChipState.shown(origin) + (inUse ? ", in use" : ""))
        .accessibilityValue(state.word)
        .accessibilityIdentifier("gateway-chip-\(GatewayChipState.shown(origin))")
    }

    /// `.plain` without its disabled dimming: the chip decides its own look.
    private struct ChipButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.opacity(configuration.isPressed ? 0.7 : 1)
        }
    }
}

/// The chips' shared look, for the row's chips and the wide bar's chip
/// (F28): the light's colour and shape, and the in-use fill.
enum GatewayChipLook {
    /// The accent a fifth of the way to black: white 12 pt text on the
    /// system blue itself (#0088FF) is 3.6:1, under the 4.5:1 that small text
    /// needs, and the audit says so. This is about 5:1, light and dark. The
    /// accent is the system blue (the asset sets no colour), named as such:
    /// `Color.accentColor` does not survive `mix` and renders grey.
    static let inUseFill = Color.blue.mix(with: .black, by: 0.2)

    /// KiroCrew's `--ok`, `--warn`, `--danger` and `--muted`, as the system's
    /// own green, orange, red and grey, which adapt to light and dark.
    static func color(_ light: GatewayChipState.Light) -> Color {
        switch light {
        case .ok: return .green
        case .warn: return .orange
        case .danger: return .red
        case .muted: return .gray
        }
    }

    /// The light's shape, so colour is never the only signal (F22 §2).
    static func symbol(_ light: GatewayChipState.Light) -> String {
        switch light {
        case .ok: return "checkmark.circle.fill"
        case .warn: return "ellipsis.circle.fill"
        case .danger: return "exclamationmark.circle.fill"
        case .muted: return "minus.circle.fill"
        }
    }
}

extension View {
    /// Probes the other gateways only while the view is on screen, and again
    /// every `freshFor` while it stays (F22 §4), for the row and the wide
    /// bar's chip alike (F28). Started again when the tailnet becomes ready:
    /// the bar is often up before the node is, and a refresh then can probe
    /// nothing. Opening a menu probes nothing (F28 §3).
    func gatewayHealthProbing(others: [String], ready: Bool, health: GatewayHealth) -> some View {
        task(id: GatewayProbing(origins: others, ready: ready)) {
            while !Task.isCancelled {
                health.refresh(others)
                try? await Task.sleep(for: GatewayHealth.freshFor)
            }
        }
        .onDisappear { health.stop() }
    }
}

private struct GatewayProbing: Equatable {
    let origins: [String]
    let ready: Bool
}
