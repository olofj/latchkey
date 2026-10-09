# F25 — Mute the dashboard's notification chirps

| | |
|---|---|
| **Status** | built 2026-10-09 (§7); device check owed (§6) |
| **Requested** | 2026-10-09, by Olof: "I noticed the app now plays the attention chirps/notification sounds. I don't think I want them on my phone all the time, and they interrupt background playing of music or podcasts. Can you add a mute icon next to settings at the top, perhaps? And make it muted by default. I think an explicit request to speak a section back to me is not expected to honor that mute setting; that's just for the chirps." |
| **Touches** | App/Browser (app bar, page scripts), L1 harness |

## 1. Why

Since the #10 fix (`2b8d436a4`) the page's audio session type is `playback`,
so web audio is no longer muted by the silent switch. That made read-aloud
work, and it also made the dashboard's notification chirps audible. Because
`playback` doesn't mix with other audio, each chirp interrupts music or a
podcast.

The chirps are the dashboard's own Web Audio oscillator tones
(`useNotificationSound-*.js`: `AudioContext` + `createOscillator`). They are
controlled per browser by `localStorage["mc-notification-sound"]`
(`{enabled, volume, perCategory}`, default `enabled: true`). The dashboard
re-reads that key when `window` receives `mc-notification-sound-changed`, or
when a `storage` event fires for it.

Read-aloud is a separate path: `new Audio(blobURL).play()` in `App-*.js`. It
doesn't read that key.

## 2. What the owner sees

- A speaker icon next to the settings gear in the app bar (F15's
  summoned bar). It is crossed out (muted) by default, including on first
  launch after this update.
- While muted, no chirps play. Music and podcasts keep playing through
  notifications.
- Tapping the icon unmutes. Chirps play again, at the dashboard's own
  volume and per-category choices. Tapping again mutes. The choice survives
  relaunches and applies to every gateway.
- Read-aloud ("Speak") always plays, muted or not.

Failing: if the dashboard renames the key or the event, the icon still
toggles but chirps play anyway. §5 makes this visible in a test against the
pinned bundle and in the Diagnostics log.

## 3. Non-goals

- No change to the desktop dashboard. The key is per-browser localStorage,
  so muting the phone doesn't mute the desktop.
- No per-category control in Latchkey; the dashboard's own Settings keep it.
- No change to read-aloud or to the `playback` session it needs. Making
  chirps mix with other audio (`ambient`) when unmuted is a possible
  follow-up, not part of this.

## 4. Design

- `App/Browser/ChirpMute.swift`: `@AppStorage("chirpsMuted")`, default
  `true`. It is the source of truth.
- App bar (`App/Browser/AppBar.swift`): a `speaker.slash` / `speaker.wave.2`
  button left of the gear. Accessibility label "Mute notification sounds" or
  "Unmute notification sounds". Identifier `appbar.mute`.
- Page script (`PageScriptSources.chirpMute`, main frame, document start,
  gateway origin only per F6):
  - read `localStorage["mc-notification-sound"]`, keep `volume` and
    `perCategory`, and set `enabled` to `!muted`
  - write it back and dispatch `mc-notification-sound-changed`
  - inject the muted state per load (as the user script's source, or through
    a small bridge), so it is applied before the dashboard's first read
- On toggle: `evaluateJavaScript` the same apply function in the live page,
  so no reload is needed.
- If the dashboard's own Settings sound toggle is used on the phone,
  Latchkey's state wins on the next load. Recorded as a known overlap in
  DECISIONS.
- Log line: `chirp-mute: muted|unmuted (applied|no-key)`.

## 5. Tests

- L1, fake dashboard page `chirps`: a stub of the sound module that reads
  the key and listens for the event, and reports `enabled`.
  1. Assert muted on first launch.
  2. Tap `appbar.mute`, assert unmuted live, without a reload.
  3. Relaunch and assert the state persisted.
  4. Assert a read-aloud play (F23's `speak` page) still plays while muted.
- Show it can fail: with the page script disabled, test 1 reads
  `enabled: true`.
- Check that the key and event names still exist in the pinned bundle,
  e.g. a host check that greps the 0.7.1 wheel's `useNotificationSound-*.js`
  for `mc-notification-sound` and `mc-notification-sound-changed`.

## 6. Device check

1. On the new build, music plays and a turn finishes: no chirp, no pause.
2. Tap unmute: the next notification chirps.
3. Muted, tap Speak on a reply: it is heard.

## 7. Built, 2026-10-09

As designed, with these specifics:

- **The module's file.** The pinned 0.7.1 wheel has no
  `useNotificationSound-*.js`; the sound module (the key, the event, the
  `Tt()` reader and the oscillator player) is in `MemoryTab-e91XvJr7.js`.
  The bundle check names that file. Its defaults are `{enabled: true,
  volume: 0.35, perCategory: {all: "chime"}}`, and it reads each field on
  its own, so a stored `{enabled}` alone is valid.
- **Per-load state.** `PageScriptSources.chirpMute(origin:muted:generation:)`
  bakes the origin and the state into the source, in the app's own world
  (`latchkey-chirp-mute`). It is added at an origin's first load, as F5's
  chip-row style is. User scripts cannot be removed, so a toggle adds a
  newer one for every origin the web view has loaded. At the next document
  start all of them run in order and the newest wins. The live page gets
  `PageScriptSources.chirpMuteApply` through `callAsyncJavaScript`.
- **Log line.** `chirp-mute: muted|unmuted (applied|no-key)`, logged from
  the newest script's post at each load and from each toggle. `no-key` is
  the normal first-load case: the dashboard writes the key only when its
  own Settings change it. A toggle also logs `off-gateway` when the main
  frame is not on the gateway, and `failed` when storage refuses the write.
- **Test hooks.** `-UITestResetChirpMute` forgets the stored choice (a fresh
  install); `-UITestNoChirpMute` installs no chirp script, the control.
- **Icons.** `speaker.slash` / `speaker.wave.2`, on the gear's material
  disc, at the gear's size.

Tests:

- L1 `testTheBarMutesTheChirpsAndReadAloudStillPlays` (`dashboard.py`'s
  `chirps` page, a stub of the module): §5 items 1-4, plus the module's
  first read being the muted one (`reads == 1`), no reload on the toggle
  (same `doc`), and the labels. 33.9 s. With `-UITestNoChirpMute` on the
  first launch it fails at item 1: `enabled: 1, reads: 1`.
- Host: `app/scripts/test-chirp-mute.js` (run by `test-page-scripts.sh`,
  34 checks) runs the exact scripts against a fake page, including a copy
  of the dashboard's `Tt()` reader. Fails when the apply drops the other
  fields (2 of 34).
- Bundle: `fake_gateway.py`'s `REQUIRED_STRINGS` names the module's
  `` `mc-notification-sound` ``, `` `mc-notification-sound-changed` ``,
  ``typeof t.enabled==`boolean` `` and `createOscillator`; `--check-bundle`
  (the session suite's preflight) fails when one is renamed. A
  `REQUIRED_STRINGS` file missing from the bundle is now reported, not
  skipped.

