// Copyright (c) 2026 Olof Johansson
// SPDX-License-Identifier: BSD-3-Clause

//
//  GatewaySwitcher.swift
//  Latchkey
//
//  F5 §7: Settings' gateway switcher. The page's own instance switcher shows
//  remotes in a plain-HTTP frame on the gateway's loopback, which no phone
//  can reach (F5 §5), so the app switches between what it can load: the
//  gateways this workspace has been switched to, and those a sweep finds.
//
//  A switch is `SettingsViewModel.choose`, the picker's path: the same gate,
//  then `Workspace.selectGateway`. The row's status is a forecast from one
//  sweep, never a gate: a gateway asleep a minute ago may answer now, and F4
//  reports the real load. A host the tailnet does not carry is the one row
//  that cannot be chosen: it would load direct, off the tailnet (M5 review).
//

import SwiftUI

/// What a known gateway's row says. Pure, so the rule is testable on the host.
enum GatewaySwitchStatus: Equatable {
    /// No proxy rule carries the host: choosing it would load it direct.
    case offTailnet
    /// No rule set yet, so nothing can be checked, and nothing is chosen.
    case tailnetNotReady
    case checking
    case answering
    case notAnswering
    /// Every probe failed as if the proxy were down (the picker's own line).
    case proxyUnhealthy
    /// No sweep has run while Settings was up.
    case unchecked

    var text: String {
        switch self {
        case .offTailnet: return "not on this tailnet"
        case .tailnetNotReady: return "the tailnet isn't connected yet"
        case .checking: return "checking…"
        case .answering: return "answering"
        case .notAnswering: return "not answering"
        case .proxyUnhealthy: return "The tailnet connection isn't passing traffic yet"
        case .unchecked: return ""
        }
    }

    var selectable: Bool { self != .offTailnet && self != .tailnetNotReady }

    /// `origin` is an https origin from the known list; `found` is what the
    /// sweep has found so far, as origins.
    static func of(_ origin: String, carried: (String) -> Bool, ready: Bool,
                   phase: GatewayDiscovery.Phase, found: Set<String>) -> Self {
        guard ready else { return .tailnetNotReady }
        guard let host = URL(string: origin)?.host(), carried(host) else { return .offTailnet }
        if found.contains(origin) { return .answering }
        switch phase {
        case .idle: return .unchecked
        case .probing: return .checking
        case .finished: return .notAnswering
        case .proxyUnhealthy: return .proxyUnhealthy
        }
    }
}

/// The rows at the top of Settings → Gateway.
struct GatewaySwitcherRows: View {
    @ObservedObject var viewModel: SettingsViewModel
    @ObservedObject var discovery: GatewayDiscovery
    @ObservedObject var model: TSNetModel
    /// The gateway in use: the workspace's, not the Settings field, which
    /// changes with every keystroke.
    @ObservedObject var homePage: HomePage
    /// Whether the picker is up over Settings: it runs its own sweep on the
    /// same discovery, and cancels it when it goes, so the rows' sweep is
    /// started again then.
    let pickerShown: Bool
    let onSwitch: (String) -> Void

    /// Whether these rows started the sweep in flight, so leaving Settings
    /// cancels only a sweep of its own.
    @State private var sweeping = false

    private var current: String { homePage.url }
    private var others: [String] { viewModel.knownGateways.filter { $0 != current } }
    /// F30: every remembered gateway in the owner's order, the one in use
    /// among them (at the end if it is somehow not remembered).
    private var listed: [String] {
        GatewayChipState.order(current: current, known: viewModel.knownGateways)
    }
    private var foundOrigins: Set<String> { Set(discovery.gateways.map(\.origin)) }
    private var foundNew: [GatewayDiscovery.Gateway] {
        discovery.gateways.filter { $0.origin != current && !viewModel.knownGateways.contains($0.origin) }
    }

    /// F30: the gateway whose Forget… was chosen, while the dialog asks.
    @State private var pendingForget: String?
    /// The row whose minus was tapped in Edit mode, showing its Delete.
    @State private var confirmingDelete: String?
    @Environment(\.editMode) private var editMode
    private var editing: Bool { editMode?.wrappedValue.isEditing == true }

    var body: some View {
        Group {
            ForEach(Array(listed.enumerated()), id: \.element) { index, origin in
                if editing {
                    editRow(origin)
                } else {
                    Group {
                        if origin == current {
                            currentRow(origin)
                        } else {
                            row(origin, status: status(origin), id: "gateway-switch-\(Self.shown(origin))")
                        }
                    }
                    .contextMenu {
                        GatewayMenuItems(origin: origin, isDefault: origin == viewModel.defaultGateway,
                                         canMoveEarlier: index > 0, canMoveLater: index < listed.count - 1,
                                         earlierWord: "Up", laterWord: "Down",
                                         actions: GatewayListActions(
                                            makeDefault: { viewModel.makeDefaultGateway($0) },
                                            move: { viewModel.moveGateway($0, by: $1) },
                                            requestForget: { pendingForget = $0 },
                                            editList: nil))
                    }
                    .swipeActions(edge: .trailing) {
                        // The one in use asks first: forgetting it switches the
                        // page. Any other goes at once, as F5's swipe always did.
                        Button("Forget", role: .destructive) {
                            if origin == current { pendingForget = origin } else { viewModel.forgetGateway(origin) }
                        }
                        .accessibilityIdentifier("gateway-forget-\(Self.shown(origin))")
                    }
                    .swipeActions(edge: .leading) {
                        if origin != viewModel.defaultGateway {
                            Button("Open on Launch") { viewModel.makeDefaultGateway(origin) }
                                .tint(.blue)
                                .accessibilityIdentifier("gateway-make-default-\(Self.shown(origin))")
                        }
                    }
                }
            }
            // Edit mode: drag to reorder, the row's own minus to forget (F30
            // §2). No .onDelete: the system minus is an image, not a button,
            // and a Button row folds it into itself, so its tap switched.
            .onMove { viewModel.moveGateways(from: $0, to: $1) }
            ForEach(foundNew) { gateway in
                row(gateway.origin, status: .answering, id: "gateway-found-\(gateway.displayName)")
            }
        }
        .gatewayForgetConfirmation(pending: $pendingForget, current: current,
                                   next: { viewModel.gatewayAfterForgetting($0) },
                                   onForget: { viewModel.forgetGateway($0) })
        .onAppear(perform: sweepIfUseful)
        .onDisappear {
            if sweeping { discovery.cancel() }
            sweeping = false
        }
        .onChange(of: editing) { confirmingDelete = nil }
        .onChange(of: pickerShown) { _, shown in
            if shown { sweeping = false } else { sweepIfUseful() }
        }
    }

    /// "Opens on launch", under the name of the default (F30 §2).
    private func defaultNote(_ origin: String) -> some View {
        Group {
            if origin == viewModel.defaultGateway {
                // Not .secondary: in a row's Button label that is the tint,
                // faded, and either is under 4.5:1 at caption size (F10).
                Text("Opens on launch")
                    .font(.caption)
                    .foregroundStyle(Color.primary)
                    .accessibilityIdentifier("gateway-default-note")
            }
        }
    }

    private func launchSuffix(_ origin: String) -> String {
        origin == viewModel.defaultGateway ? ", opens on launch" : ""
    }

    private func currentRow(_ origin: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.shown(origin))
                    .font(.body.monospaced())
                defaultNote(origin)
            }
            Spacer()
            Image(systemName: "checkmark")
                .foregroundStyle(.tint)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Current gateway" + launchSuffix(origin))
        .accessibilityValue(Self.shown(origin))
        .accessibilityIdentifier("gateway-current")
    }

    /// A row in Edit mode: no tap of its own, a minus that shows Delete,
    /// and Delete that forgets at once (Edit, minus and Delete are already
    /// three steps). The one in use is forgotten too: the page switches away.
    private func editRow(_ origin: String) -> some View {
        let isCurrent = origin == current
        return HStack(spacing: 8) {
            Button {
                withAnimation { confirmingDelete = confirmingDelete == origin ? nil : origin }
            } label: {
                Image(systemName: "minus.circle.fill")
                    .foregroundStyle(.white, .red)
                    .imageScale(.large)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            // Borderless, or the row's buttons all fire on any tap in it.
            .buttonStyle(.borderless)
            .accessibilityLabel("Delete \(Self.shown(origin))")
            .accessibilityIdentifier("gateway-delete-\(Self.shown(origin))")
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.shown(origin))
                    .font(.body.monospaced())
                    .accessibilityLabel(isCurrent ? "Current gateway" + launchSuffix(origin)
                                                  : Self.shown(origin) + launchSuffix(origin))
                    .accessibilityValue(isCurrent ? Self.shown(origin) : "")
                    .accessibilityIdentifier(isCurrent ? "gateway-current" : "gateway-switch-\(Self.shown(origin))")
                defaultNote(origin)
            }
            Spacer()
            if confirmingDelete == origin {
                Button("Delete", role: .destructive) {
                    confirmingDelete = nil
                    viewModel.forgetGateway(origin)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }
        }
    }

    private func row(_ origin: String, status: GatewaySwitchStatus, id: String) -> some View {
        Button {
            onSwitch(origin)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.shown(origin))
                    .font(.body.monospaced())
                if !status.text.isEmpty {
                    Text(status.text)
                        .font(.caption)
                        .foregroundStyle(status == .answering ? Color.green : Color.secondary)
                }
                defaultNote(origin)
            }
        }
        // On the Button itself: a wrapping accessibility element would lose
        // its not-enabled trait, and a disabled row would read as tappable.
        .accessibilityLabel(Self.shown(origin) + launchSuffix(origin))
        .accessibilityValue(status.text)
        .accessibilityIdentifier(id)
        .disabled(!status.selectable)
    }

    private func status(_ origin: String) -> GatewaySwitchStatus {
        GatewaySwitchStatus.of(origin,
                               carried: { model.proxyPolicy?.matchingRule(for: $0) != nil },
                               ready: model.proxyPolicy?.hasPeerData == true,
                               phase: discovery.phase, found: foundOrigins)
    }

    /// One sweep, and only when there is a row to label: with no other known
    /// gateway there is nothing to forecast, and Settings is opened far more
    /// often to do something else. The current gateway is probed first (R26).
    private func sweepIfUseful() {
        guard !pickerShown, !others.isEmpty, model.proxyConfiguration != nil,
              discovery.phase != .probing else { return }
        // Shown now, like the picker: R26's first-result budget holds here too.
        discovery.start(saved: GatewayEndpoint(origin: current), shownAt: .now)
        sweeping = true
    }

    /// `host`, or `host:port` (F1's rendering): the origin without its scheme.
    static func shown(_ origin: String) -> String {
        origin.replacingOccurrences(of: "https://", with: "")
    }
}
