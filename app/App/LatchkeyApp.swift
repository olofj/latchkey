// Copyright (c) Tailscale Inc & contributors
// SPDX-License-Identifier: BSD-3-Clause

//
//  LatchkeyApp.swift
//  Latchkey
//
//  Created by Jonathan Nobels on 2025-12-16.
//

import SwiftUI
import AppIntents
import TailscaleKit

@main
struct LatchkeyApp: App {
    /// A test harness owns the window instead of the dashboard (R15: test
    /// builds only; always false elsewhere).
    private static var harnessMode: Bool {
        TestHooks.flag("-TimingHarness") || TestHooks.flag("-UITestProxyBounceHarness")
    }

    @Environment(\.scenePhase) private var scenePhase

    @State private var workspaceManager: WorkspaceManager?

    init() {
        // Nothing this app fetches with URLSession belongs on disk: LocalAPI
        // responses carry the node's state and, while it waits for a login,
        // the login link (R29 review found them in Cache.db). TailscaleKit's
        // LocalAPI sessions are ephemeral now; this keeps any session that
        // falls back to the shared cache in memory too. WebKit has its own.
        URLCache.shared = URLCache(memoryCapacity: 4 << 20, diskCapacity: 0)

        // Only construct the (heavy) WorkspaceManager — which initializes the
        // process logger and starts tsnet nodes — in normal mode. Harness modes
        // bypass it and own their node lifecycle.
#if LATCHKEY_TEST_HOOKS && canImport(UIKit)
        // F16 §6.4: from before any node or relay starts.
        if TestHooks.flag("-UITestMainThreadMonitor") { MainThreadStallMonitor.shared.start() }
#endif
        // F25: before any web view reads the chirp mute.
        ChirpMute.resetForTestingIfAsked()
        if !Self.harnessMode {
            _workspaceManager = State(initialValue: WorkspaceManager())
            // F3: the inbox is swept, and any waiting share read, at launch.
            _ = ShareDelivery.shared
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
#if LATCHKEY_TEST_HOOKS
                if TestHooks.flag("-TimingHarness") {
                    TimingHarnessView()
                } else if TestHooks.flag("-UITestProxyBounceHarness") {
                    ProxyBounceTestHarnessView()
                } else if let workspaceManager {
                    DashboardRootView(workspaceManager: workspaceManager)
                } else {
                    ProgressView()
                }
#else
                if let workspaceManager {
                    DashboardRootView(workspaceManager: workspaceManager)
                } else {
                    ProgressView()
                }
#endif
            }
#if LATCHKEY_TEST_HOOKS && canImport(UIKit)
            // The UI tests' "nothing is sliding" (`PresentationProbe`). It
            // reads the window, so where it sits does not matter.
            .background(alignment: .topLeading) {
                PresentationProbe().frame(width: 1, height: 1).opacity(0.01)
                    .allowsHitTesting(false).ignoresSafeArea()
            }
            .background(alignment: .topTrailing) {
                if TestHooks.flag("-UITestMainThreadMonitor") {
                    MainThreadStallProbe().frame(width: 2, height: 1).opacity(0.01)
                        .allowsHitTesting(false).ignoresSafeArea()
                }
            }
#endif
            // F3 §4.2: `latchkey://share?…`. Captured into the inbox, never
            // sent from here; the picker comes up once the page is signed in.
            .onOpenURL { url in
                guard !Self.harnessMode else { return }
                ShareDelivery.shared.receive(url: url)
            }
        }
        // F28: the iPad menu bar's Gateways menu, Settings… and View items,
        // acting on the focused window.
        .commands { GatewayCommands() }
        .onChange(of: scenePhase) { _, newPhase in
            // Don't fan scenePhase to WorkspaceManager in harness mode (there
            // is none); the harness manages its own node lifecycles.
            guard !Self.harnessMode else { return }
            guard let workspaceManager else { return }
            switch newPhase {
            case .background:
                workspaceManager.willEnterBackground()
                ShareDelivery.shared.sceneLeftForeground()
            case .inactive:
                // Do NOT tear down the node on .inactive. That scenePhase
                // fires for Control Center, the app-switcher peek, an incoming
                // call, a notification banner, etc. — the app is still in the
                // foreground. Tearing the tsnet node down and recreating it on
                // the return to .active is expensive AND dangerous mid-login:
                // it recreated the node (new auth URL) while an
                // ASWebAuthenticationSession sheet was still open on the OLD
                // url → the OAuth completed on the control plane but the new
                // node wasn't watching that callback → silent login failure
                // (the stale-URL bug). Only a real .background disconnects;
                // .active reconnects (a no-op via the startInFlight guard if
                // we never went to background).
                break
            case .active:
                workspaceManager.willEnterForeground()
                ShareDelivery.shared.sceneBecameActive()
            @unknown default:
                break
            }
        }
    }
}
