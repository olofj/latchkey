// Copyright (c) 2026 Olof Johansson
// SPDX-License-Identifier: BSD-3-Clause

//
//  PageScriptSources.swift
//  Latchkey
//
//  JavaScript the app injects into the dashboard, as source text only.
//
//  Kept apart from the `WKUserScript` construction (PageScripts.swift) and
//  free of WebKit, so `scripts/test-page-scripts.sh` can compile this file on
//  the host, print a script, and run it under Node against a fake `location`
//  and `history`. The test exercises the exact text the app injects.
//

import Foundation

enum PageScriptSources {
    /// Removes `token` from the address at document start (revision R2).
    ///
    /// A sign-in link is `https://<gateway>/?token=…`. By the time any script
    /// on that page runs, the token has already done its job: KiroCrew's auth
    /// middleware serves the page and sets the session and refresh cookies on
    /// that same response (`dashboard/token_auth.py:2891-3037` in 0.6.0).
    /// Leaving it in the address keeps a credential that is re-redeemable for
    /// 300 s in the back-forward list and in anything that reads the URL.
    ///
    /// Why document start, before the page's own scripts:
    ///  - React Router snapshots the location when it initialises. Rewriting
    ///    the URL after that leaves the router believing the query still holds
    ///    the token, and its next `setSearchParams` would write it back.
    ///  - It turns every sign-in load into the ordinary cookie-authenticated
    ///    load the app makes on every cold start, which is the most exercised
    ///    path the dashboard has.
    ///
    /// Cost, accepted: KiroCrew 0.6.0 reads `?token=` for one optional
    /// feature — a token carrying a `prompt` claim prefills the chat
    /// (`App-*.js`, the effect that calls its `YA()` decoder). Sign-in links
    /// minted by `kirocrew token` or the phone-access QR carry no prompt, so
    /// nothing is lost for them.
    ///
    /// Other parameters and the fragment are preserved; only `token` goes.
    /// `history.state` is passed through so the router's own state survives.
    static let stripSignInToken = #"""
    (function () {
      try {
        var params = new URLSearchParams(window.location.search);
        if (!params.has('token')) { return; }
        params.delete('token');
        var rest = params.toString();
        var clean = window.location.pathname + (rest ? '?' + rest : '') + window.location.hash;
        window.history.replaceState(window.history.state, '', clean);
      } catch (e) {
        // Never break the page over this. The token then stays in the
        // address, which is exactly the pre-R2 behaviour.
      }
    })();
    """#

    /// Makes the dashboard's read-aloud audible with the silent switch on
    /// (issue #10).
    ///
    /// KiroCrew plays synthesized speech through Web Audio (`decodeAudioData`
    /// and an `AudioBufferSourceNode`). Left to itself, WebKit gives a page
    /// that plays only Web Audio the ambient audio-session category, which
    /// the ring/silent switch mutes. WebKit recomputes the category on every
    /// media state change, so a category the app sets on `AVAudioSession`
    /// does not survive it. The page's own `navigator.audioSession.type`
    /// (the Audio Session API) is the override WebKit honours, so this sets
    /// it to `playback`.
    ///
    /// Voice input (F23) must keep the category WebKit picks for capture,
    /// play-and-record. So an audio `getUserMedia` call puts the type back
    /// to `auto` first, and `playback` returns once every audio track it
    /// handed out has stopped or ended. Video-only calls pass straight
    /// through. Any failure leaves the page as WebKit would have it.
    ///
    /// Cost, accepted: `playback` is not mixable, so speech pauses music
    /// from another app, as a podcast would, instead of ducking it.
    static let audioSessionPlayback = #"""
    (function () {
      try {
        var session = navigator.audioSession;
        if (!session) { return; }
        session.type = 'playback';
        var md = navigator.mediaDevices;
        if (!md || typeof md.getUserMedia !== 'function') { return; }
        var gum = md.getUserMedia.bind(md);
        var live = new Set();
        var asking = 0;
        function settle() {
          if (asking === 0 && live.size === 0) { session.type = 'playback'; }
        }
        function watch(track) {
          live.add(track);
          var stop = track.stop;
          function done() {
            if (live.delete(track)) { settle(); }
          }
          track.stop = function () {
            var r = stop.apply(track, arguments);
            done();
            return r;
          };
          track.addEventListener('ended', done);
        }
        md.getUserMedia = function (constraints) {
          if (!constraints || !constraints.audio) { return gum(constraints); }
          asking++;
          session.type = 'auto';
          return gum(constraints).then(function (stream) {
            asking--;
            stream.getAudioTracks().forEach(watch);
            settle();
            return stream;
          }, function (e) {
            asking--;
            settle();
            throw e;
          });
        };
      } catch (e) {
        // Never break the page over this: read-aloud is then muted by the
        // silent switch, which is the pre-#10 behaviour.
      }
    })();
    """#

    /// The id of the `<style>` element `sessionBridge` adds.
    static let bannerStyleID = "latchkey-session-banner-hidden"

    /// The session bridge (M4.2, R21, R22). Runs in the app's own content
    /// world, main frame only, at document start — so it is re-injected on
    /// every navigation, including the `location.assign('/')` KiroCrew does
    /// when a refresh chain is revoked, after which `mc-auth-required` fires.
    ///
    /// Three jobs:
    ///  1. Forward KiroCrew's `mc-auth-required` / `mc-auth-cleared` window
    ///     events to native. DOM events reach listeners in every content
    ///     world; the message handler exists only in the app's world, so the
    ///     page (or anything it loads from a CDN) cannot post to it.
    ///  2. Hide the page's own `#mc-session-expired` banner with CSS ONLY
    ///     (R22): the native sheet replaces it. Never remove the element or
    ///     click its ✕ — a startup gate reads it, and ✕ clears the client's
    ///     latches. `display:none` also keeps its input from autofocusing and
    ///     popping the keyboard.
    ///  3. Say `ready`. If native does not hear it, it removes the style again
    ///     (`revealSessionBanner`), so a broken bridge leaves the page's own
    ///     banner as the way to sign in. With no message handler at all the
    ///     style is never added in the first place.
    static let sessionBridge = #"""
    (function () {
      var handlers = window.webkit && window.webkit.messageHandlers;
      var handler = handlers && handlers.kiroSession;
      if (!handler) { return; }
      function post(event) {
        try { handler.postMessage({ event: event }); } catch (e) {}
      }
      try {
        var style = document.createElement('style');
        style.id = 'latchkey-session-banner-hidden';
        style.textContent = '#mc-session-expired{display:none!important}';
        (document.head || document.documentElement).appendChild(style);
      } catch (e) {}
      window.addEventListener('mc-auth-required', function () { post('auth-required'); });
      window.addEventListener('mc-auth-cleared', function () { post('auth-cleared'); });
      post('ready');
    })();
    """#

    /// Undoes `sessionBridge`'s banner hiding: the handshake's fallback (R22).
    static let revealSessionBanner = #"""
    (function () {
      var s = document.getElementById('latchkey-session-banner-hidden');
      if (s) { s.remove(); }
    })();
    """#

    /// The body of the async function the app runs in its own content world
    /// to ask the gateway something AS THE PAGE: M4's `/api/auth/me` check,
    /// and R32's `POST /api/auth/logout`. Arguments `path`, `method` and
    /// `timeoutMs` (0: none). Returns the HTTP status.
    ///
    /// Why the page and not URLSession: the request must carry the page's
    /// cookies (HttpOnly; the refresh cookie is scoped to /api/auth) and its
    /// Origin, which the gateway's CSRF check compares. `same-origin`
    /// credentials is the contract -- `omit` would make the logout a no-op
    /// that still answers 200. The header only marks the app's own requests,
    /// so the test gateway can tell them from the page's identical calls;
    /// servers ignore it. The abort is what keeps a check or a sign-out from
    /// hanging on a gateway that is down, or on a connection that is open
    /// and answers nothing; every caller in the app passes a timeout
    /// (`SessionManager.checkTimeout`, `DashboardSignOut.requestTimeout`).
    /// 0 still means none, for the contract's sake, but nothing sends it.
    /// `credentials` is `'same-origin'` unless the caller passes `'omit'`,
    /// which only F1's origin check does: a POST that must reach the CSRF
    /// barrier and touch no session.
    static let sessionFetch = #"""
    const controller = new AbortController();
    const timer = timeoutMs > 0 ? setTimeout(function () { controller.abort(); }, timeoutMs) : null;
    try {
      const mode = (typeof credentials === 'string' && credentials === 'omit') ? 'omit' : 'same-origin';
      const r = await fetch(path, {method: method, credentials: mode, cache: 'no-store',
                                   headers: {'X-Latchkey-Check': '1'}, signal: controller.signal});
      return r.status;
    } finally {
      if (timer !== null) { clearTimeout(timer); }
    }
    """#

    /// The JSON-answering sibling of `sessionFetch`, for a share (F3 §4.5):
    /// the slot list, the folders and the post. Arguments `path`, `method`,
    /// `body` (a JSON string, or null), `shareId` and `timeoutMs`. Returns
    /// `{status, body, auth}` -- the status, the response text and whether
    /// `X-Auth-Required` came back -- or `{status: 0}` when the request got
    /// no answer (network, abort). As the page, for the reasons
    /// `sessionFetch` gives; the header names the item, so the test gateway
    /// can tell a share's requests from the page's.
    static let shareFetch = #"""
    const controller = new AbortController();
    const timer = timeoutMs > 0 ? setTimeout(function () { controller.abort(); }, timeoutMs) : null;
    try {
      const headers = {'X-Latchkey-Share': shareId};
      if (body !== null && body !== undefined) { headers['Content-Type'] = 'application/json'; }
      const r = await fetch(path, {method: method, credentials: 'same-origin', cache: 'no-store',
                                   headers: headers, body: body === null ? undefined : body,
                                   signal: controller.signal});
      const text = await r.text();
      return {status: r.status, body: text, auth: r.headers.get('X-Auth-Required') !== null};
    } catch (e) {
      return {status: 0, body: '', auth: false};
    } finally {
      if (timer !== null) { clearTimeout(timer); }
    }
    """#

    /// Stages one chunk of a shared document in the app's content world
    /// (F3 §4.6). `callAsyncJavaScript` passes strings, not bytes, so the
    /// file arrives as base64 of at most `ShareDelivery.chunkBytes` raw bytes
    /// per call. Arguments `id`, `index` and `chunk`. The parts live on the
    /// app world's `window`, which the page cannot see. Returns the number of
    /// parts staged; a chunk out of order clears the item and returns -1, so
    /// a retry can never append to a half-staged file.
    static let shareStageChunk = #"""
    const store = window.__latchkeyShare || (window.__latchkeyShare = {});
    if (index === 0) { store[id] = []; }
    const parts = store[id];
    if (!parts || parts.length !== index) { delete store[id]; return -1; }
    const bin = atob(chunk);
    const bytes = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) { bytes[i] = bin.charCodeAt(i); }
    parts.push(new Blob([bytes]));
    return parts.length;
    """#

    /// Uploads the staged parts as the page (F3 §4.6): one `file` part named
    /// `filename`, to `/api/upload/file`, the dashboard composer's route.
    /// Arguments `id`, `filename`, `parts` (the count the app staged) and
    /// `timeoutMs`. Returns what `shareFetch` returns; a staged count that is
    /// not `parts` is refused here, before anything is sent. The staged
    /// parts are dropped whatever happens.
    static let shareUpload = #"""
    const store = window.__latchkeyShare || {};
    const staged = store[id];
    const controller = new AbortController();
    const timer = timeoutMs > 0 ? setTimeout(function () { controller.abort(); }, timeoutMs) : null;
    try {
      if (!staged || staged.length !== parts) { return {status: -1, body: '', auth: false}; }
      const form = new FormData();
      form.append('file', new Blob(staged), filename);
      const r = await fetch('/api/upload/file', {method: 'POST', credentials: 'same-origin', body: form,
                                                 headers: {'X-Latchkey-Share': id}, signal: controller.signal});
      const text = await r.text();
      return {status: r.status, body: text, auth: r.headers.get('X-Auth-Required') !== null};
    } catch (e) {
      return {status: 0, body: '', auth: false};
    } finally {
      delete store[id];
      if (timer !== null) { clearTimeout(timer); }
    }
    """#

    /// The name `blockedMarker` posts to, in the app's own content world.
    static let blockedMarkerHandler = "kiroBlocked"
    /// The id of the `<style>` element `blockedMarker` adds.
    static let blockedMarkerStyleID = "latchkey-blocked-marker"
    /// What VoiceOver reads for a blocked image, and what the L1 test finds.
    static let blockedMarkerLabel = "Image not loaded. Tap to open in Safari."

    /// Marks images the content rule list blocked, and counts (F6 §4a).
    ///
    /// A rule list blocks silently: the page never learns why, and the app
    /// never sees the request. Injecting a marker element beside the image
    /// fights React, which reconciles it away on the next render, so this
    /// sets two attributes on the image React already owns: if React
    /// re-renders it, the load fails again and they are set again.
    ///
    ///  - A capture-phase `error` listener on `document` (`error` does not
    ///    bubble). An `img` whose http(s) source is off this document's
    ///    origin gets `data-latchkey-blocked="<absolute url>"` and an
    ///    `aria-label`. Off-origin `script`/`link` failures are counted as
    ///    blocked; same-origin `img`/`script`/`link` failures are counted as
    ///    the gateway's own — a wrong allow rule shows up as those, not as a
    ///    mystery blank page. Counts go to native 1 s after the last one, as
    ///    `{event: "counts", blocked, gatewayFailed}` increments: numbers,
    ///    never URLs.
    ///  - A `<style>` on `<html>` at document start (before `<head>` exists)
    ///    draws the marker: a 44 pt dashed box. `min-*` is what makes an
    ///    `alt=""` image visible at all; WebKit renders a failed one at 0×0.
    ///    No URL in it, so it depends on neither `img-src` nor the list.
    ///  - A capture-phase `click` listener. Trusted clicks only, so the
    ///    page's own `el.click()` cannot send anything out; a tap on a marked
    ///    image posts `{event: "open", url}` and does not reach the page's own
    ///    handler (a lightbox).
    ///  - After `load` and on a 2 s debounce after each new resource entry,
    ///    the origins of off-origin resources the page has loaded, as
    ///    increments `{event: "hosts", hosts: {origin: n}}`. A diagnostic of
    ///    which allowlisted CDNs were contacted (§4.1a), never evidence that a
    ///    block happened.
    ///
    /// Every frame (the one exception PageScripts' header asks to be
    /// justified): agent images render inside same-origin widget frames too.
    /// Runs in the app's own content world, so the page cannot post to it.
    /// If a future bundle swallows `error` events, the marker stops appearing
    /// and the blocking itself carries on.
    static let blockedMarker = #"""
    (function () {
      var handlers = window.webkit && window.webkit.messageHandlers;
      var handler = handlers && handlers.kiroBlocked;
      var ATTR = 'data-latchkey-blocked';
      var LABEL = 'Image not loaded. Tap to open in Safari.';
      function post(m) { try { if (handler) { handler.postMessage(m); } } catch (e) {} }

      function absolute(u) {
        try {
          var x = new URL(u, document.baseURI);
          return (x.protocol === 'http:' || x.protocol === 'https:') ? x : null;
        } catch (e) { return null; }
      }

      try {
        var style = document.createElement('style');
        style.id = 'latchkey-blocked-marker';
        style.textContent = 'img[' + ATTR + '] { display: inline-block; min-width: 44px; min-height: 44px; ' +
          'box-sizing: border-box; border: 1px dashed currentColor; border-radius: 6px; ' +
          'background-color: rgba(127,127,127,.15); cursor: pointer; }';
        document.documentElement.appendChild(style);
      } catch (e) {}

      // Only images this script marked, with the URL it saw, count: a page
      // (or sanitized agent HTML, which keeps data-* attributes) can set
      // the attribute on anything, but cannot reach this world's map.
      var marked = new WeakMap();
      var blocked = 0, gatewayFailed = 0, countsTimer = null;
      function flushCounts() {
        countsTimer = null;
        if (!blocked && !gatewayFailed) { return; }
        post({event: 'counts', blocked: blocked, gatewayFailed: gatewayFailed});
        blocked = 0; gatewayFailed = 0;
      }
      function scheduleCounts() {
        if (countsTimer !== null) { clearTimeout(countsTimer); }
        countsTimer = setTimeout(flushCounts, 1000);
      }

      document.addEventListener('error', function (e) {
        var el = e.target;
        if (!el || !el.tagName) { return; }
        var tag = String(el.tagName).toLowerCase(), raw = null;
        if (tag === 'img') { raw = el.currentSrc || el.src; }
        else if (tag === 'script') { raw = el.src; }
        else if (tag === 'link') { raw = el.href; }
        if (!raw) { return; }
        var url = absolute(raw);
        if (!url) { return; }
        if (url.origin === location.origin) { gatewayFailed += 1; scheduleCounts(); return; }
        blocked += 1;
        if (tag === 'img') {
          marked.set(el, url.href);
          el.setAttribute(ATTR, url.href);
          el.setAttribute('aria-label', LABEL);
        }
        scheduleCounts();
      }, true);

      document.addEventListener('click', function (e) {
        if (!e.isTrusted) { return; }
        var t = e.target;
        var el = t && t.closest ? t.closest('img[' + ATTR + ']') : null;
        if (!el || !marked.has(el)) { return; }
        e.preventDefault();
        e.stopPropagation();
        post({event: 'open', url: marked.get(el)});
      }, true);

      var hosts = {}, hostsTimer = null;
      function flushHosts() {
        hostsTimer = null;
        var any = false;
        for (var k in hosts) { if (Object.prototype.hasOwnProperty.call(hosts, k)) { any = true; break; } }
        if (!any) { return; }
        post({event: 'hosts', hosts: hosts});
        hosts = {};
      }
      function note(entries) {
        for (var i = 0; i < entries.length; i++) {
          var url = absolute(entries[i].name);
          if (!url || url.origin === location.origin) { continue; }
          hosts[url.origin] = (hosts[url.origin] || 0) + 1;
        }
        if (hostsTimer !== null) { clearTimeout(hostsTimer); }
        hostsTimer = setTimeout(flushHosts, 2000);
      }
      try {
        new PerformanceObserver(function (list) { note(list.getEntries()); })
          .observe({type: 'resource', buffered: true});
      } catch (e) {}
      window.addEventListener('load', function () {
        if (hostsTimer !== null) { clearTimeout(hostsTimer); flushHosts(); }
      });
    })();
    """#

    /// The name `pageBackground` posts to. Registered in the app's own
    /// content world only, like the session bridge's.
    static let pageBackgroundHandler = "latchkeyPageBackground"

    /// Reports the page's canvas colour (F9 §0.1 step 2): the strip above the
    /// web view is tinted with it, so page and strip read as one surface.
    ///
    /// Why not `WKWebView.themeColor`: KiroCrew 0.7.0 declares a fixed
    /// `theme-color` of `#0d0f12` and switches between twenty-odd dark AND
    /// light themes at runtime by `data-theme`, so the meta tag would paint a
    /// near-black bar above a light page. Why not `underPageBackgroundColor`:
    /// `RawWebView` overrides it to stop the pre-paint flash, and the getter
    /// then returns the override, not the page.
    ///
    /// The canvas takes `<html>`'s background, else `<body>`'s (CSS
    /// Backgrounds §2.11.2), which is what this reads. It posts the computed
    /// value — `rgb(…)`/`rgba(…)`, or `''` when the page paints nothing — on
    /// load, on attribute changes to `<html>`/`<body>` (a theme switch), on
    /// stylesheet insertion and load, on a colour-scheme change and after a
    /// background transition ends, coalesced to one read per frame and only
    /// on change. During a background transition it reports the colour the
    /// fade is heading for. And, for the first three seconds of a document,
    /// on every frame (F21): a canvas that painted for a frame is what F21
    /// is about, and not every change raises an event this could hear.
    static let pageBackground = #"""
    (function () {
      var handlers = window.webkit && window.webkit.messageHandlers;
      var handler = handlers && handlers.latchkeyPageBackground;
      if (!handler) { return; }
      var last = null, pending = false;
      function clear(c) { return !c || c === 'transparent' || /^rgba\(.*,\s*0\)$/.test(c); }
      // A background-color transition in flight (the bundle fades between
      // themes over 250 ms): its current value is nobody's colour, so what
      // is read is where it is going -- the last keyframe. That is also the
      // only look a fade that is retargeted before it ends ever gets: the
      // shell's dark default, arriving with its stylesheet, fades in and is
      // turned round by the page's own theme before it has finished (F21).
      // `undefined`: nothing in flight; `null`: in flight, target unreadable,
      // so nothing is posted until transitionend's read.
      function target(el) {
        try {
          var all = el.getAnimations();
          for (var i = 0; i < all.length; i++) {
            var a = all[i];
            if (a.transitionProperty !== 'background-color'
                || a.playState === 'finished' || a.playState === 'idle') { continue; }
            var k = a.effect && a.effect.getKeyframes ? a.effect.getKeyframes() : [];
            var v = k.length ? (k[k.length - 1].backgroundColor || k[k.length - 1]['background-color']) : '';
            return v ? String(v) : null;
          }
        } catch (e) {}
        return undefined;
      }
      // `''` for a canvas that paints nothing, `null` for "not yet known".
      function colour(el) {
        if (!el) { return ''; }
        var t = target(el);
        if (t === null) { return null; }
        var c = t !== undefined ? t : getComputedStyle(el).backgroundColor;
        return clear(c) ? '' : c;
      }
      function read() {
        pending = false;
        var c = '';
        try {
          c = colour(document.documentElement);
          if (c === '') { c = colour(document.body); }
          if (c === null) { return; }
        } catch (e) { c = ''; }
        if (c === last) { return; }
        last = c;
        try { handler.postMessage(c); } catch (e) {}
      }
      function schedule() {
        if (pending) { return; }
        pending = true;
        requestAnimationFrame(read);
      }
      var observer = new MutationObserver(function () {
        if (document.head) { observer.observe(document.head, {childList: true}); }
        if (document.body) { observer.observe(document.body, {attributes: true}); }
        schedule();
      });
      observer.observe(document.documentElement, {attributes: true, childList: true});
      document.addEventListener('DOMContentLoaded', schedule);
      window.addEventListener('load', schedule);
      document.addEventListener('transitionend', schedule, true);
      // A stylesheet finishing its load (resource loads do not bubble, a
      // capture listener still sees them): the shell's CSS arriving.
      document.addEventListener('load', schedule, true);
      try { matchMedia('(prefers-color-scheme: dark)').addEventListener('change', schedule); } catch (e) {}
      var until = Date.now() + 3000;
      function pump() { read(); if (Date.now() < until) { requestAnimationFrame(pump); } }
      requestAnimationFrame(pump);
      schedule();
    })();
    """#

    /// The name `activationReporter` posts to, in the app's own content world.
    static let activationHandler = "latchkeyActivation"

    /// Tells the app the owner clicked (F17 §4.2): the one signal a page
    /// cannot forge. `isTrusted` is false for `el.click()` and
    /// `dispatchEvent`, and the handler exists only in the app's world, so
    /// neither can post to it. `click` alone: a tap, a keyboard activation
    /// and a form's implicit submit all produce one; scrolling and typing do
    /// not. On `window`, capturing, and installed at document start, so it
    /// runs before any listener the page adds and a page's
    /// `stopPropagation` cannot hide a click from it.
    static let activationReporter = #"""
    (function () {
      var h = window.webkit && window.webkit.messageHandlers
        && window.webkit.messageHandlers.latchkeyActivation;
      if (!h) { return; }
      window.addEventListener('click', function (e) {
        if (e.isTrusted) { try { h.postMessage(1); } catch (err) {} }
      }, true);
    })();
    """#

    /// The body of the async function an edge swipe runs (F24): opens the
    /// dashboard's left (sessions) or right (activity) drawer. Argument
    /// `side`, `'left'` or `'right'`. Returns `opened`, `already-open`,
    /// `blocked` or `no-control`; never throws.
    ///
    /// The dashboard's own drawer swipe ignores a touch that starts within
    /// 24 px of either edge while the drawer is closed (Safari's back
    /// gesture lives there), so this does not fight it: it covers exactly
    /// the strip the page leaves alone. Its root carries
    /// `data-owns-swipe="left right"`, on the chat page only, and it refuses
    /// while a dialog is up; so does this.
    ///
    /// Right: the `toggle-activity-panel` window event, the dashboard's own
    /// API, which on a phone opens the activity drawer. It toggles, so an
    /// open drawer (its "Close panel" button showing) is left alone. Left:
    /// there is no event, so the "Toggle sessions" button is clicked;
    /// `sessions-backdrop` is shown while that drawer is open. Both labels
    /// are English (KiroCrew localises them): another locale gets
    /// `no-control` on the left, and a right swipe on an open drawer closes
    /// it. The click is untrusted, so F17 does not count it as a tap.
    static let edgeSwipeOpenPane = #"""
    var root = document.querySelector('[data-owns-swipe~="' + side + '"]');
    if (!root) { return 'no-control'; }
    function shown(el) { return !!el && el.getClientRects().length > 0; }
    var dialogs = document.querySelectorAll('[role="dialog"],[role="alertdialog"]');
    for (var i = 0; i < dialogs.length; i++) {
      if (shown(dialogs[i])) { return 'blocked'; }
    }
    var sessions = document.querySelector('[data-testid="sessions-backdrop"]');
    if (side === 'left') {
      if (sessions) { return 'already-open'; }
      var toggles = document.querySelectorAll('button[aria-label="Toggle sessions"]');
      for (var j = 0; j < toggles.length; j++) {
        if (shown(toggles[j])) { toggles[j].click(); return 'opened'; }
      }
      return 'no-control';
    }
    if (sessions) { return 'blocked'; }
    var close = document.querySelectorAll('button[aria-label="Close panel"]');
    for (var k = 0; k < close.length; k++) {
      if (shown(close[k])) { return 'already-open'; }
    }
    window.dispatchEvent(new Event('toggle-activity-panel'));
    return 'opened';
    """#

    /// The name `appBarObserver` posts to, in the app's own content world.
    static let appBarHandler = "latchkeyAppBar"

    /// Reports the finger's travel to the app bar (F15 §4a).
    ///
    /// Why a page script and not the web view's `UIScrollView`: KiroCrew
    /// 0.7.0's shell is `h-dvh` with `overflow-hidden` and inner scrollers,
    /// so the document never scrolls and the scroll view never moves. Only an
    /// element inside the page does, and WebKit reports that only to the page.
    ///
    /// It observes and never takes part. Every listener is `passive` (it
    /// cannot call `preventDefault`, so it cannot stop a scroll) and on
    /// `window` in the capture phase, which sees a scroll of ANY element
    /// without reading the page's markup (F15 §3). It lives in the app's
    /// content world, invisible to the page.
    ///
    /// Posts `{p: 's'|'m'|'e', dx, dy, r}`: a touch-down, a move coalesced to
    /// one per frame, a lift. dx/dy are screen points. `r` is the largest
    /// vertical scroll range of anything that scrolled during the touch — 0
    /// when nothing did, which is how a page too short to scroll is told
    /// apart from one that scrolls. A change of viewport size (the bar itself
    /// retracting) re-bases the finger instead of counting as travel.
    ///
    /// And `{p: 'x', r}`, the page's extent: the largest vertical scroll range
    /// of the document or of any element whose `overflow-y` lets it scroll
    /// (form controls aside), in screen points, touch or no touch. The bar is
    /// hidden by default, and a page with no range must keep it (F15 §4b), so
    /// the app has to know before the owner touches anything. Measured at most
    /// every 500 ms, after the document loads, resizes, mutates or scrolls, and
    /// posted when it changes and always at `load`. It reads layout, never
    /// the page's markup or text.
    static let appBarObserver = #"""
    (function () {
      var handlers = window.webkit && window.webkit.messageHandlers;
      var handler = handlers && handlers.latchkeyAppBar;
      if (!handler) { return; }
      var opts = {capture: true, passive: true};
      var active = false, pending = false, x = 0, y = 0, w = 0, h = 0, dx = 0, dy = 0, range = 0;
      var extent = -1, due = 0;
      function scale() { return window.visualViewport ? window.visualViewport.scale : 1; }
      function post(m) { try { handler.postMessage(m); } catch (e) {} }
      function send(p) {
        post({p: p, dx: dx, dy: dy, r: range});
        dx = 0; dy = 0;
      }
      function flush() { pending = false; if (active && (dx || dy)) { send('m'); } }
      function base(t) { x = t.clientX; y = t.clientY; w = window.innerWidth; h = window.innerHeight; }
      function end() {
        if (!active) { return; }
        if (dx || dy) { send('m'); }
        active = false;
        send('e');
      }
      function overflowY(el) {
        return (el && typeof getComputedStyle === 'function') ? getComputedStyle(el).overflowY : 'visible';
      }
      function measure(always) {
        due = 0;
        var r = 0;
        try {
          var se = document.scrollingElement;
          if (se) {
            var clip = /^(hidden|clip)$/;
            var d = se.scrollHeight - se.clientHeight;
            if (d > 0 && !clip.test(overflowY(document.documentElement)) && !clip.test(overflowY(document.body))) { r = d; }
          }
          var all = document.querySelectorAll ? document.querySelectorAll('*') : [];
          for (var i = 0; i < all.length; i++) {
            var el = all[i], e = el.scrollHeight - el.clientHeight;
            if (e > r && el !== se && !/^(INPUT|TEXTAREA|SELECT)$/.test(el.tagName)
                && /^(auto|scroll|overlay)$/.test(overflowY(el))) { r = e; }
          }
        } catch (err) { return; }
        r = Math.round(r * scale());
        if (always || r !== extent) { extent = r; post({p: 'x', r: r}); }
      }
      function soon() { if (!due && typeof setTimeout === 'function') { due = setTimeout(measure, 500); } }
      window.addEventListener('touchstart', function (e) {
        if (e.touches.length !== 1) { end(); return; }
        active = true; dx = 0; dy = 0; range = 0;
        base(e.touches[0]);
        send('s');
      }, opts);
      window.addEventListener('touchmove', function (e) {
        if (!active) { return; }
        if (e.touches.length !== 1) { end(); return; }
        var t = e.touches[0];
        if (window.innerWidth !== w || window.innerHeight !== h) { base(t); return; }
        var k = scale();
        dx += (t.clientX - x) * k; dy += (t.clientY - y) * k;
        x = t.clientX; y = t.clientY;
        if (!pending) { pending = true; requestAnimationFrame(flush); }
      }, opts);
      window.addEventListener('touchend', end, opts);
      window.addEventListener('touchcancel', end, opts);
      window.addEventListener('scroll', function (e) {
        soon();
        if (!active) { return; }
        var el = (e.target === document || e.target === window) ? document.scrollingElement : e.target;
        if (!el || typeof el.scrollHeight !== 'number') { return; }
        var r = (el.scrollHeight - el.clientHeight) * scale();
        if (r > range) { range = r; }
      }, opts);
      window.addEventListener('DOMContentLoaded', soon, opts);
      window.addEventListener('resize', soon, opts);
      window.addEventListener('load', function () { measure(true); }, opts);
      if (typeof MutationObserver === 'function') {
        new MutationObserver(soon).observe(document, {childList: true, subtree: true, attributes: true, characterData: true});
      }
    })();
    """#

    /// The id of the `<style>` element `chipRowStyle` adds.
    nonisolated static let chipRowStyleID = "latchkey-chip-row"

    /// The rule `chipRowStyle` adds (F5 §6). In the bundle's own phone band
    /// the header's left cell is about 180 px, its degrade rungs (152 and
    /// 128 px) never fire, and the instance bar's `shrink-0` chips overflow
    /// their shrunken wrapper: they overlap the list-failed chip, or pinned
    /// remotes are clipped to a sliver. This makes the bar a strip that
    /// scrolls and stops its one wrapper shrinking below its content.
    ///
    /// Three facts must hold for it to match: `.tb-left`, its direct child
    /// `.instance-tab-bar-inline` (a marker class no stylesheet uses) and
    /// `role="group"`. A bundle that changes any of them makes it a no-op,
    /// which is today's page, and the session suite's overlap test fails.
    /// No `display`, `position` or size, so a reused class does little harm.
    nonisolated static let chipRowCSS = "@media (width <= 767px) { "
        + ".tb-left > .instance-tab-bar-inline[role=\"group\"] { "
        + "overflow-x: auto; overscroll-behavior-x: contain; scrollbar-width: none; } "
        + ".tb-left > .instance-tab-bar-inline[role=\"group\"] > div { flex-shrink: 0; } }"

    /// Adds `chipRowCSS` once per document, and only on `origin`, the
    /// gateway's (F5 §6). Runs in the app's own world, main frame only, at
    /// document start: the `<style>` is DOM and applies in every world.
    /// The origin is baked in, as R3's `allowedOrigin` is set from the same
    /// value; redundant with R3 and kept, since it costs one compare.
    ///
    /// `nil` for anything that is not a plain `scheme://host[:port]`: the
    /// text is substituted into a string literal, so a quote or a backslash
    /// must never reach it. `GatewayAddress.origin(of:)` cannot produce one.
    nonisolated static func chipRowStyle(origin: String) -> String? {
        guard isScriptSafeOrigin(origin) else { return nil }
        return """
        (function () {
          try {
            if (window.location.origin !== '\(origin)') { return; }
            if (document.getElementById('\(chipRowStyleID)')) { return; }
            var style = document.createElement('style');
            style.id = '\(chipRowStyleID)';
            style.textContent = '\(chipRowCSS)';
            (document.head || document.documentElement).appendChild(style);
          } catch (e) {
            // Never break the page over this: without it, the page is
            // exactly the bundle's own.
          }
        })();
        """
    }

    /// True for a plain lowercase `scheme://host[:port]` that may be baked
    /// into a script's string literal: no quote or backslash can reach it.
    nonisolated static func isScriptSafeOrigin(_ origin: String) -> Bool {
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789.-:/[]")
        return (origin.hasPrefix("https://") || origin.hasPrefix("http://"))
            && origin.allSatisfy({ allowed.contains($0) })
    }

    /// The dashboard's notification-sound settings key and the event it
    /// re-reads them on (F25). KiroCrew 0.7.1 keeps them in its sound
    /// module (`MemoryTab-*.js`): `{enabled, volume, perCategory}`, default
    /// `enabled: true`. `fake_gateway.py`'s bundle check pins both names.
    nonisolated static let chirpSettingsKey = "mc-notification-sound"
    nonisolated static let chirpSettingsEvent = "mc-notification-sound-changed"

    /// A JS function expression, `function (muted)`, that sets the
    /// dashboard's chirps to `!muted` (F25). It keeps every other field of
    /// the stored settings, writes them back and dispatches the dashboard's
    /// change event, which the page listens for on `window`; a DOM event
    /// reaches the page's listeners from any content world. Returns
    /// `applied` when a settings object was there, `no-key` when there was
    /// none (or it did not parse) and a fresh `{enabled}` was written, which
    /// the dashboard fills from its own defaults, or `failed` when storage
    /// refused the write. Never throws.
    nonisolated static let chirpMuteApply = """
    function (muted) {
      var key = '\(chirpSettingsKey)';
      var prior = null;
      try { prior = JSON.parse(window.localStorage.getItem(key)); } catch (e) { prior = null; }
      var had = !!prior && typeof prior === 'object' && !Array.isArray(prior);
      var next = had ? prior : {};
      next.enabled = !muted;
      try { window.localStorage.setItem(key, JSON.stringify(next)); } catch (e) { return 'failed'; }
      try { window.dispatchEvent(new CustomEvent('\(chirpSettingsEvent)')); } catch (e) {}
      return had ? 'applied' : 'no-key';
    }
    """

    /// The name `chirpMute` posts to, in the app's own content world.
    nonisolated static let chirpMuteHandler = "latchkeyChirpMute"

    /// The document-start script that applies the mute state to `origin`'s
    /// dashboard before its sound module first reads it (F25). The state
    /// and the origin are baked in: a user script cannot be removed (the
    /// M1 finding), so a toggle adds a newer one, which runs after this one
    /// and wins. `generation` tells the app which post is the newest
    /// script's. Posts `{status, muted, generation}` to `chirpMuteHandler`.
    ///
    /// `nil` for an origin that is not a plain `scheme://host[:port]`.
    nonisolated static func chirpMute(origin: String, muted: Bool, generation: Int) -> String? {
        guard isScriptSafeOrigin(origin) else { return nil }
        return """
        (function () {
          try {
            if (window.location.origin !== '\(origin)') { return; }
            var status = (\(chirpMuteApply))(\(muted));
            window.webkit.messageHandlers.\(chirpMuteHandler).postMessage(
              {status: status, muted: \(muted), generation: \(generation)});
          } catch (e) {
            // Never break the page over this: the chirps are then the
            // dashboard's own setting.
          }
        })();
        """
    }

    /// The id of the `<style>` element `calmShell` adds.
    nonisolated static let calmShellStyleID = "latchkey-calm-shell"

    /// The rule `calmShell` adds (F21 §4.4). KiroCrew's shell ships
    /// `<html data-theme="dark">`, its CSS is driven by that attribute alone
    /// (no `prefers-color-scheme` rule), and the theme the owner chose, or
    /// the system's, is written onto `<html>` -- `data-theme` and
    /// `data-mode` -- by the app's `ThemeProvider` only after it has booted,
    /// from a passive effect. So on a light phone the first paint is a fully
    /// styled dark shell, held for the whole module load, then a 250 ms fade
    /// to the light theme (F21 §9). Until the page has chosen, three
    /// declarations make it paint nothing of its own:
    ///
    /// 1. `color-scheme: light dark` on the root. WebKit paints a
    ///    `color-scheme: dark` document's base canvas black whatever the
    ///    view's colours are (measured: a transparent body over the shell's
    ///    dark scheme was a black page area, F21 §9). With both schemes
    ///    offered, the base canvas follows the phone, as the web view's
    ///    backing already does (`RawWebView`): white on a light phone, black
    ///    on a dark one.
    /// 2. The body's background transparent, so the theme nobody chose does
    ///    not paint over that.
    /// 3. `#root` invisible. The app mounts with the shell's dark attributes
    ///    still on `<html>` and paints its toolbar in dark colours for a few
    ///    frames before its effect writes the choice (measured: ~60 ms).
    ///    Hidden, not removed, so nothing reflows and nothing is delayed:
    ///    the chosen theme paints the moment the page writes it, as before.
    ///
    /// Three facts of the 0.7.1 shell must hold for it to match: the static
    /// `data-theme="dark"`, `data-mode` as the mark of a chosen theme (the
    /// bundle writes both attributes in one effect), and the body taking its
    /// background from the theme. A bundle that changes the first makes it a
    /// no-op, which is today's flash; `calmShell` hands the paint back by
    /// itself if the second goes. `!important` because the bundle's own
    /// `body { background: var(--bg) }` is an author rule too.
    nonisolated static let calmShellCSS =
        "html[data-theme=\"dark\"]:not([data-mode]) { color-scheme: light dark !important; } "
        + "html[data-theme=\"dark\"]:not([data-mode]) body { background-color: transparent !important; } "
        + "html[data-theme=\"dark\"]:not([data-mode]) #root { visibility: hidden !important; }"

    /// Adds `calmShellCSS` at document start, main frame only, and removes
    /// it once `<html>` carries `data-mode` -- the page has chosen, and the
    /// rule matches nothing from then on anyway -- or two seconds after
    /// `#root` gained its first child (the shell's own "did we boot" test)
    /// with no choice made: a bundle whose resolver does not write
    /// `data-mode`, which must not be left with a transparent canvas for
    /// good. Nothing at all on a document that already carries `data-mode`.
    nonisolated static var calmShell: String {
        """
        (function () {
          try {
            var doc = document, root = doc.documentElement;
            if (!root || root.hasAttribute('data-mode')) { return; }
            if (doc.getElementById('\(calmShellStyleID)')) { return; }
            var style = doc.createElement('style');
            style.id = '\(calmShellStyleID)';
            style.textContent = '\(calmShellCSS)';
            (doc.head || root).appendChild(style);
            var observer = null, timer = null;
            function handBack() {
              if (observer) { try { observer.disconnect(); } catch (e) {} observer = null; }
              if (timer !== null) { clearTimeout(timer); timer = null; }
              var s = doc.getElementById('\(calmShellStyleID)');
              if (s && s.parentNode) { s.parentNode.removeChild(s); }
            }
            observer = new MutationObserver(function () {
              if (root.hasAttribute('data-mode')) { handBack(); return; }
              var app = doc.getElementById('root');
              if (timer === null && app && app.firstChild) { timer = setTimeout(handBack, 2000); }
            });
            observer.observe(root, {attributes: true, attributeFilter: ['data-mode'],
                                    childList: true, subtree: true});
          } catch (e) {
            // Never break the page over this: without it, the page is
            // exactly the bundle's own.
          }
        })();
        """
    }

    /// Parses what `pageBackground` posts into sRGB components in 0…1.
    /// `nil` for anything else — an empty report, `color(…)`, `oklch(…)` —
    /// and for a colour that is not fully opaque: the strip would then show
    /// the app's background through it and match nothing. The caller falls
    /// back to the system background, which is the web view's own before
    /// the first paint.
    nonisolated static func opaqueRGB(fromCSS css: String) -> (red: Double, green: Double, blue: Double)? {
        let s = css.trimmingCharacters(in: .whitespaces).lowercased()
        let body: Substring
        if s.hasPrefix("rgba("), s.hasSuffix(")") {
            body = s.dropFirst(5).dropLast()
        } else if s.hasPrefix("rgb("), s.hasSuffix(")") {
            body = s.dropFirst(4).dropLast()
        } else {
            return nil
        }
        let parts = body.split(whereSeparator: { $0 == "," || $0 == " " || $0 == "/" })
            .compactMap { Double($0) }
        guard parts.count == 3 || parts.count == 4,
              parts.prefix(3).allSatisfy({ (0...255).contains($0) }) else { return nil }
        if parts.count == 4, parts[3] < 1 { return nil }
        return (parts[0] / 255, parts[1] / 255, parts[2] / 255)
    }
}
