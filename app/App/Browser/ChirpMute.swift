// Copyright (c) 2026 Olof Johansson
// SPDX-License-Identifier: BSD-3-Clause

//
//  ChirpMute.swift
//  Latchkey
//
//  F25: the app bar's speaker button mutes the dashboard's notification
//  chirps, and they are muted until the owner says otherwise.
//
//  Since issue #10 the page's audio session is `playback`, which the silent
//  switch does not mute and which does not mix: every chirp is heard, and
//  pauses music or a podcast. The chirps are the dashboard's own oscillator
//  tones, switched by its per-browser `localStorage["mc-notification-sound"]`
//  setting; read-aloud does not read that setting, so it plays either way.
//
//  `chirpsMuted` in UserDefaults is the source of truth, one value for every
//  gateway. `BrowserViewModel` applies it to the page: a document-start
//  script per gateway origin before the dashboard reads the setting, and the
//  same function in the live page on a toggle (`PageScriptSources.chirpMute`).
//  The dashboard's own Settings toggle still works on the phone, until the
//  next load, when this one wins.
//

import SwiftUI
import WebKit

enum ChirpMute {
    /// The UserDefaults key. Absent means muted.
    nonisolated static let key = "chirpsMuted"

    /// Posted on the main thread after the button changes the value.
    nonisolated static let changed = Notification.Name("net.lixom.latchkey.chirpMuteChanged")

    /// The app's own world for the chirp scripts and their handler: the page
    /// can neither see nor call them.
    static let world = WKContentWorld.world(name: "latchkey-chirp-mute")

    /// The stored choice, muted when nothing is stored (F25 §2: muted on the
    /// first launch after the update too).
    nonisolated static var muted: Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }

    /// `-UITestResetChirpMute`: forget the choice, as a fresh install would.
    static func resetForTestingIfAsked() {
        if TestHooks.flag("-UITestResetChirpMute") {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}

/// The speaker beside the gear. Styled as the gear is: full opacity on a
/// material disc, 44 pt to hit.
struct ChirpMuteButton: View {
    @AppStorage(ChirpMute.key) private var muted = true

    var body: some View {
        Button {
            muted.toggle()
            NotificationCenter.default.post(name: ChirpMute.changed, object: nil)
        } label: {
            Image(systemName: muted ? "speaker.slash" : "speaker.wave.2")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 18, height: 18)
                .padding(7)
                .background(.thinMaterial, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("appbar.mute")
        .accessibilityLabel(muted ? "Unmute notification sounds" : "Mute notification sounds")
    }
}
