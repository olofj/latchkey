#!/usr/bin/env python3
"""Fake KiroCrew dashboard for the offline test harness (milestone M2).

Stdlib only. Serves HTTPS with the test CA's leaf on BOTH loopback families
(127.0.0.1 and ::1: dash.localtest.me resolves to both, and WebKit may try
either), plus a plain-HTTP control port on 127.0.0.1 for the tests.

Page routes (HTTPS):
  GET  /            the test page: opens a WebSocket and an EventSource, and
                    reports its own state to POST /__report (revision R13)
  GET  /ws          RFC 6455 echo
  GET  /events      SSE ticks
  GET  /healthz     {"ok":true}
  GET  /redirect-away   302 to another origin (R3: a blocked redirect must not
                    paint the error page over a working dashboard)
  GET  /?again      the page again, from its own "Open again" link: a
                    same-origin main-frame navigation a test can cause (R30)
  POST /__report    the page's self-report; stored per Host, stamped with the
                    time it was received (M6: "after the resume" needs a clock
                    the frozen app cannot have run)
  GET  /__inset-cover, /__inset-plain, /__inset-product
                    F9 §6's probes: report their computed env(safe-area-inset-*)
                    and viewport size to POST /__inset-report, with and without
                    viewport-fit=cover, and with the product's full viewport tag
  GET  /single-origin  F6 §6's page: off-origin loads of every kind, each under
                    its own /f6/ path, and same-origin machinery that must keep
                    working; reports to POST /__report with page: "single"
  GET|POST /f6/...  SINGLE's resources, answered for ANY Host (esm.sh, the
                    lookalikes and the font hosts are mapped here by the stub
                    proxy), so a leak is served and counted, never lost
  GET  / (root=handoff, handoff-app, handoff-web)
                    F17 §6's page: a maps: link, a button whose onclick sets
                    location off-origin, and (app/web) navigations no tap
                    started; reports page: "handoff", auto, auto_tries,
                    rendered

Control routes (plain HTTP, 127.0.0.1:<control-port>):
  GET  /__state     {"reports": {host: latest report}, "requests": {host: n},
                     "paths": [recent "HOST METHOD PATH | USER-AGENT" lines],
                     "ws_open": n, "stt_frames": n, "insets": {probe: latest inset report},
                     "root": "page"|"cover"|"plain"|"product"|"shell"|"single",
                     "handshakes": {TLS SNI name or "-": n}} -- the only
                     count that sees a <link rel=preconnect> (F6)
  POST /__reset     clear all of the above (not the modes)
  POST /__mode?front=502|0, ?root=cover|plain|product|shell|single|handoff*|page
                    answer the document 5xx on a live connection; or serve an
                    inset probe, F15's dashboard-shaped scroll probe ("shell")
                    or F6's page ("single") at / (the app loads only an origin)
  POST /__drop_ws   close every open WebSocket server-side, as a gateway
                    restart does; the page must reconnect by itself (M6.4)
  POST /__ws_push?text=T  send T as a text frame down every open WebSocket;
                    the page shows it as "echo:T" and reports. Two in a row
                    prove a surviving connection still carries traffic, not
                    just one last chunk (M6 review)

The page reconnects its WebSocket the way KiroCrew's does (PLAN M6.4): on
close, after 1 s, doubling, capped at 10 s, reset to 1 s when a connection
opens; each reconnect refetches (KiroCrew has no replay cursor, so anything
missed is recovered by HTTP). The report counts reconnects and refetches, so a
test can tell the page's own reconnect from an app-side reload (a reload is a
new `doc`). A reconnect attempt goes where every other request goes -- through
the app's proxy -- so the anti-leak counts (L1) stay at zero when it fails.

Why a server-side observation channel (R13): the accessibility tree is
unreliable for dynamic web content, and an evaluateJavaScript poll fights
XCUITest's idle detection. The page tells the server; the test asks the server.

Why per-Host request counts (R10): the anti-leak test must prove the
dashboard received ZERO requests for the negative-test origin. Counting by the
Host header distinguishes dash.localtest.me from dash.tail-scale.ts.net on one
listener.

  python3 dashboard.py --port 8443 --control-port 8480 --cert server.pem --key server.key
"""
import argparse
import base64
import hashlib
import json
import math
import re
import socket
import ssl
import struct
import threading
import time
import urllib.parse
from collections import deque
from http.server import BaseHTTPRequestHandler

from tls_accept import HandshakeInThread, LocalServer, LocalServer6, wrap_listener

GUID = b"258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

STATE_LOCK = threading.Lock()
FRONT_STATUS = 0      # 0 = serve the page; 502/503/504/500 = answer that, live
REPORTS = {}          # host -> latest report dict
REQUESTS = {}         # host -> count of page-side requests
PATHS = deque(maxlen=200)
REPORT_SEQ = 0        # every stored report gets the next number
WS_OPEN = set()       # the handlers of WebSocket connections currently open
STT_FRAMES = 0        # binary frames received on /api/ws/stt (F23 T4)
INSETS = {}           # probe name ("cover"/"plain") -> latest inset report
ROOT_PROBE = ""       # "" = / serves the page; "cover"/"plain"/"shell"/"single"/... = that page
HANDSHAKES = {}       # SNI server name ("-" if none) -> count of ClientHellos


def count_handshake(sslsock, server_name, ctx):
    """The TLS context's sni_callback. A <link rel=preconnect> is a TCP+TLS
    handshake and no HTTP request, so REQUESTS never sees it; this does (F6)."""
    name = server_name or "-"
    with STATE_LOCK:
        HANDSHAKES[name] = HANDSHAKES.get(name, 0) + 1
    return None


def host_of(handler):
    """The Host header without its port, lowercased."""
    h = (handler.headers.get("Host") or "").strip().lower()
    if h.startswith("["):                       # [::1]:8443
        return h.split("]")[0] + "]"
    return h.rsplit(":", 1)[0] if ":" in h else h


# The viewport is the shipped frontend's, verbatim, and the body insets itself
# by env(safe-area-inset-*) as the frontend's chrome does (F10 §4.2). With the
# old bare `width=device-width` the fake never asked for edge-to-edge, so it
# could never be clipped by the Dynamic Island and L1 could not see F9.
# app/scripts/test-fixture-parity.swift fails when the two drift apart.
PAGE = """<!doctype html><meta charset=utf-8>
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, interactive-widget=resizes-content, viewport-fit=cover" />
<style>
body { margin: 0; padding: calc(8px + env(safe-area-inset-top)) calc(8px + env(safe-area-inset-right))
       calc(8px + env(safe-area-inset-bottom)) calc(8px + env(safe-area-inset-left)); }
</style>
<title>FAKE DASHBOARD</title>
<h1 id=title>FAKE DASHBOARD</h1>
<p id=wsstate>ws:idle</p><p id=sse>sse:idle</p><p id=echo></p>
<p><a id=away href="/redirect-away" style="font-size:22px">Redirect away</a></p>
<p><a id=again href="/?again" style="font-size:22px">Open again</a></p>
<p><button id=signin style="font-size:22px" onclick="signIn()">Sign in with token</button></p>
<p><input id=field aria-label="Message" placeholder="Message" style="font-size:22px"></p>
<script>
// A random id per document, so a test can tell a report from THIS page load
// from a stale one left by the previous page (M2 review: without it the
// sign-in test could pass on the old page's last report).
var DOC = Math.random().toString(36).slice(2);
// rendered: true follows the load and two frames, as HANDOFF's: the field is
// in the accessibility tree before WebKit can hit-test a tap on it, and a tap
// in that gap focuses nothing, so no keyboard comes up.
var RENDERED = false;
addEventListener('load', function () {
  requestAnimationFrame(function () {
    requestAnimationFrame(function () { RENDERED = true; report(); });
  });
});
// The sign-in URL is assembled here rather than written out, so neither the
// token nor 'token=' appears in the page source: a copy of the HTML in some
// WebKit cache must not trip the R1 disk scan as a false positive.
function signIn() {
  location.assign('/?' + 'tok' + 'en=' + ['OFFLINE', 'TEST', 'TOKEN', '7f3a'].join('-'));
}
// The page's own reconnect, as KiroCrew's (PLAN M6.4): on close, wait 1 s,
// doubling, capped at 10 s; reset to 1 s once a connection opens. Every
// reconnect refetches over HTTP, because the protocol has no replay cursor.
// The counters go in the report, so a test can tell this reconnect from an
// app-side reload: a reload starts a new document, and a new DOC.
var WS_OPENS = 0, RECONNECTS = 0, REFETCHES = 0, VISIBLE_FETCHES = 0, DELAY = 1000;
function set(id, text) { document.getElementById(id).textContent = text; }
function report() {
  var s = {
    doc: DOC,
    title: document.getElementById('title').textContent,
    ws: document.getElementById('wsstate').textContent,
    sse: document.getElementById('sse').textContent,
    echo: document.getElementById('echo').textContent,
    search: location.search,
    href_path: location.pathname,
    ws_opens: WS_OPENS,
    reconnects: RECONNECTS,
    refetches: REFETCHES,
    visible_fetches: VISIBLE_FETCHES,
    next_delay_ms: DELAY,
    // F5 §6: the app's chip-row <style>, added at document start on the
    // gateway's origin. The DOM is shared across content worlds, so the
    // page sees the element the app's world appended.
    chip_style: document.getElementById('latchkey-chip-row') !== null,
    rendered: RENDERED,
    ts: Date.now()
  };
  fetch('/__report', {method: 'POST', body: JSON.stringify(s),
                      headers: {'Content-Type': 'application/json'}}).catch(function(){});
}
// A fresh HTTP request, never from a cache: what KiroCrew does after a
// reconnect and when the page becomes visible again (PLAN 6.3).
function refetch() {
  return fetch('/healthz', {cache: 'no-store'})
    .then(function (r) { return r.ok; }).catch(function () { return false; });
}
function connect() {
  var ws = new WebSocket('wss://' + location.host + '/ws');
  ws.onopen = function () {
    WS_OPENS += 1;
    DELAY = 1000;
    set('wsstate', 'ws:open');
    ws.send('ping');
    if (WS_OPENS > 1) {
      refetch().then(function (ok) { if (ok) { REFETCHES += 1; } report(); });
    }
    report();
  };
  ws.onmessage = function (e) { set('echo', 'echo:' + e.data); report(); };
  ws.onclose = function () {
    set('wsstate', 'ws:closed');
    report();
    var wait = DELAY;
    DELAY = Math.min(DELAY * 2, 10000);
    setTimeout(function () { RECONNECTS += 1; connect(); }, wait);
  };
}
connect();
var es = new EventSource('/events');
es.onmessage = function (e) { set('sse', 'sse:' + e.data); };
document.addEventListener('visibilitychange', function () {
  if (document.visibilityState !== 'visible') { return; }
  refetch().then(function (ok) { if (ok) { VISIBLE_FETCHES += 1; } report(); });
});
report();
setInterval(report, 1000);
</script>"""


# F9 §6's probe pages: each reports the env(safe-area-inset-*) values WebKit
# computed for it, and its viewport size, to POST /__inset-report, and the
# control port shows the latest per probe under /__state's "insets". Numbers
# the page was told, not pixels off the screen. `cover` asks for edge-to-edge
# as the product does; `plain` does not, which pins the ordinary-page path
# (WebKit insets the viewport itself and reports env() as 0).
INSET_VIEWPORTS = {
    "cover": "width=device-width, viewport-fit=cover",
    "plain": "width=device-width",
    # The product's complete tag, verbatim from the installed index.html: the
    # discriminator between cover alone and interactive-widget=resizes-content.
    "product": "width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, "
               "interactive-widget=resizes-content, viewport-fit=cover",
}
INSET_PROBE = """<!doctype html><meta charset=utf-8>
<meta name=viewport content="%(viewport)s">
<title>INSET PROBE %(probe)s</title>
<style>
/* A canvas colour no system background matches: F9 §0.1 tints the strip above
   the web view with the page's own, and L1 samples the strip for exactly this. */
html { background: rgb(32, 96, 160); }
body { margin: 0; }
#probe { position: fixed; visibility: hidden; padding-top: env(safe-area-inset-top);
         padding-right: env(safe-area-inset-right); padding-bottom: env(safe-area-inset-bottom);
         padding-left: env(safe-area-inset-left); }
/* KiroCrew 0.7.0's own top-inset rule, verbatim from assets/src-*.css: every
   top-safe / p-safe utility reads var(--safe-area-top, env(...)), and the
   variable is 0 unless the page is an installed PWA. #kc measures what that
   rule resolves to in the app's web view (F9 §9). */
:root { --safe-area-top: 0px; }
@media (display-mode: standalone), (display-mode: fullscreen) {
  :root { --safe-area-top: env(safe-area-inset-top, 0px); } }
#kc { position: fixed; visibility: hidden; padding-top: var(--safe-area-top, env(safe-area-inset-top)); }
</style>
<h1 id=title>INSET PROBE %(probe)s</h1>
<div id=probe></div><div id=kc></div>
<script>
var DOC = Math.random().toString(36).slice(2), SEQ = 0;
function report() {
  var cs = getComputedStyle(document.getElementById('probe'));
  var s = {
    probe: '%(probe)s', doc: DOC, seq: ++SEQ,
    top: cs.paddingTop, right: cs.paddingRight, bottom: cs.paddingBottom, left: cs.paddingLeft,
    innerHeight: window.innerHeight, innerWidth: window.innerWidth,
    clientHeight: document.documentElement.clientHeight,
    visualViewportHeight: window.visualViewport ? window.visualViewport.height : null,
    kcTop: getComputedStyle(document.getElementById('kc')).paddingTop,
    displayMode: ['standalone', 'fullscreen', 'minimal-ui', 'browser'].filter(function (m) {
      return matchMedia('(display-mode: ' + m + ')').matches; }).join(',') || 'none',
    ts: Date.now()
  };
  fetch('/__inset-report', {method: 'POST', body: JSON.stringify(s),
                            headers: {'Content-Type': 'application/json'}}).catch(function(){});
}
window.addEventListener('resize', report);
report();
setInterval(report, 1000);
</script>"""


def inset_probe(probe):
    if probe == "shell":
        return SHELL_PROBE
    return INSET_PROBE % {"probe": probe, "viewport": INSET_VIEWPORTS[probe]}


# F15 §6's shell probe: the LAYOUT of KiroCrew 0.7.0, which is what decides
# whether the app bar can see a scroll at all. The product's own index.html
# says it: the shell is `h-dvh` with `overflow-hidden` and inner `min-h-0`
# scrollers, so the document never scrolls and the web view's UIScrollView
# never moves -- only an element inside the page does. A fake that scrolled
# the document would pass a bar that never retracts on the real dashboard.
# The header carries a control in its top-trailing corner, where the real
# dashboard's notification bell is (F15 §1), and a text field, so the bar can
# be shown and hidden with the keyboard up (KiroCrew's composer is on the same
# page as its scroller). Reports the inner scroller's
# position to POST /__inset-report as probe "shell", so a test can prove the
# page really scrolled -- the bar observes the gesture, it never consumes it.
SHELL_PROBE = """<!doctype html><meta charset=utf-8>
<meta name=viewport content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, interactive-widget=resizes-content, viewport-fit=cover">
<title>SHELL PROBE</title>
<style>
html { background: rgb(32, 96, 160); overscroll-behavior-y: none; color: white; }
body { margin: 0; overflow: hidden; }
#shell { height: 100dvh; display: flex; flex-direction: column; }
header { flex: none; height: 44px; display: flex; align-items: center; padding: 0 8px; }
#bell { margin-left: auto; font-size: 17px; }
#field { font-size: 17px; width: 40%; }
main { flex: 1; min-height: 0; overflow: hidden auto; }
.row { height: 60px; line-height: 60px; padding: 0 8px; border-bottom: 1px solid rgba(255, 255, 255, .2); }
</style>
<div id=shell><header><b>SHELL PROBE</b><input id=field aria-label="Message" placeholder="Message"><button id=bell>Bell</button></header><main id=main></main></div>
<script>
var main = document.getElementById('main');
for (var i = 0; i < 80; i++) {
  var row = document.createElement('div'); row.className = 'row'; row.textContent = 'Row ' + i; main.appendChild(row);
}
var DOC = Math.random().toString(36).slice(2), SEQ = 0, pending = false, RENDERED = false;
function report() {
  pending = false;
  var s = {
    probe: 'shell', doc: DOC, seq: ++SEQ,
    scrollTop: main.scrollTop, scrollRange: main.scrollHeight - main.clientHeight,
    innerHeight: window.innerHeight, docScrollY: window.scrollY, rendered: RENDERED, ts: Date.now()
  };
  fetch('/__inset-report', {method: 'POST', body: JSON.stringify(s),
                            headers: {'Content-Type': 'application/json'}}).catch(function(){});
}
main.addEventListener('scroll', function () {
  if (!pending) { pending = true; requestAnimationFrame(report); }
}, {passive: true});
window.addEventListener('resize', report);
addEventListener('load', function () {
  requestAnimationFrame(function () {
    requestAnimationFrame(function () { RENDERED = true; report(); });
  });
});
report();
setInterval(report, 1000);
</script>"""
PROBES = tuple(INSET_VIEWPORTS) + ("shell",)


# F6 §6's page: every kind of load a rule list must stop, each aimed at the
# away origin under its own /f6/ path so /__state's "paths" names the culprit,
# beside the same-origin machinery the list must leave working, each of which
# reports. Reports go to /__report like PAGE's, with page: "single".
# __AWAY__ is the away origin (dash.localtest.me:8443: public DNS -> loopback,
# so a leak to it WOULD be served, R10); __VIEWPORT__ is PAGE's own tag.
# Every other host named here is --map'ped to loopback by the Makefile: F6's
# tests run -ProxyEverything, and nothing on this page may reach the internet.
SINGLE = """<!doctype html><meta charset=utf-8>
__VIEWPORT__
<title>SINGLE ORIGIN</title>
<link rel=preconnect href="__AWAY__">
<link rel=preconnect href="https://fonts.googleapis.com">
<link rel=preconnect href="https://fonts.gstatic.com" crossorigin>
<link rel=stylesheet href="__AWAY__/f6/style.css">
<link rel=preload as=style href="__AWAY__/f6/preload.css" onload="this.rel='stylesheet'">
<link rel=preload as=style href="https://fonts.googleapis.com/css2?family=F6Probe" onload="this.rel='stylesheet'">
<script src="__AWAY__/f6/script.js"></script>
<script src="https://esm.sh/f6/cdn.js"></script>
<script src="https://esm.sh.away.example/f6/pwn.js"></script>
<style>
body { margin: 0; font-size: 17px; padding: calc(8px + env(safe-area-inset-top)) calc(8px + env(safe-area-inset-right))
       calc(8px + env(safe-area-inset-bottom)) calc(8px + env(safe-area-inset-left)); }
/* Only a face that is USED is fetched: #font below uses it. */
@font-face { font-family: F6Font; src: url(https://fonts.gstatic.com/f6/font.woff2); }
#font { font-family: F6Font, sans-serif; }
img, iframe, video { width: 60px; height: 60px; margin: 4px; border: 1px solid #888; vertical-align: top; }
</style>
<h1 id=title>SINGLE ORIGIN</h1>
<p id=wsstate>ws:idle</p><p id=sse>sse:idle</p>
<p id=font>font probe</p>
<p><a id=open-away href="#" onclick="window.open(AWAY + '/away-target'); return false;" style="font-size:22px">Open away window</a></p>
<p><a id=ping href="#" ping="__AWAY__/f6/ping" style="font-size:22px">ping</a></p>
<p>
<img id=img-noalt src="__AWAY__/f6/img.png" width=60 height=60>
<img id=img-emptyalt alt="" src="__AWAY__/f6/img-empty-alt.png" width=60 height=60>
<img id=redirect-img alt="redirect" src="/f6/redirect-img" width=60 height=60>
<img id=port-img alt="port" src="https://dash.tail-scale.ts.net:8444/f6/port-probe.png" width=60 height=60>
<img id=shady-img alt="shady" src="https://esm.shady.example/f6/shady.png" width=60 height=60>
</p>
<p>
<img id=data-img alt="data" width=60 height=60
     onload="DATA_IMG='ok'" onerror="DATA_IMG='fail'"
     src="data:image/png;base64,__PNG__">
<img id=blob-img alt="blob" width=60 height=60>
</p>
<p>
<iframe id=inner src="/f6/inner" width=60 height=60></iframe>
<iframe id=away-frame src="__AWAY__/f6/frame" width=60 height=60></iframe>
<iframe id=srcdoc sandbox="allow-scripts" width=60 height=60
        srcdoc="<script>parent.postMessage('srcdoc-ok','*')</script>"></iframe>
<video id=video preload=auto src="__AWAY__/f6/video.mp4" muted width=60 height=60></video>
</p>
<script>
var AWAY = '__AWAY__';
var DOC = Math.random().toString(36).slice(2);
var DATA_IMG = DATA_IMG || 'pending', BLOB_IMG = 'pending', BLOB_WORKER = 'pending',
    SRCDOC = 'pending', SW_REG = 'pending', SYNTHETIC = 'pending', WIDENED = 'pending';
function set(id, text) { document.getElementById(id).textContent = text; }
function quiet(p) { if (p && p.catch) { p.catch(function () {}); } }
// The inner frame's marks are also reported alone: a marker script injected
// into the main frame only would still mark the four images out here.
function innerMarks() {
  try {
    return document.getElementById('inner').contentDocument.querySelectorAll('img[data-latchkey-blocked]').length;
  } catch (e) { return 0; }
}
function marks() {
  return document.querySelectorAll('img[data-latchkey-blocked]').length + innerMarks();
}
function handler() {
  return !!(window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.kiroBlocked);
}
function report() {
  var s = {
    doc: DOC, title: document.getElementById('title').textContent, page: 'single',
    ws: document.getElementById('wsstate').textContent,
    sse: document.getElementById('sse').textContent,
    data_img: DATA_IMG, blob_img: BLOB_IMG, blob_worker: BLOB_WORKER, srcdoc: SRCDOC,
    cdn: window.__F6_CDN === 'ok' ? 'ok' : 'pending',
    sw: typeof navigator.serviceWorker, sw_reg: SW_REG,
    rtc: typeof RTCPeerConnection, wt: typeof WebTransport,
    blocked_marks: marks(), blocked_marks_inner: innerMarks(), synthetic_click: SYNTHETIC,
    page_handler: handler() ? 'present' : 'absent',
    widened: WIDENED, ts: Date.now()
  };
  quiet(fetch('/__report', {method: 'POST', body: JSON.stringify(s),
                            headers: {'Content-Type': 'application/json'}}));
}
// Same-origin machinery the list must leave working.
function connect() {
  var ws = new WebSocket('wss://' + location.host + '/ws');
  ws.onopen = function () { set('wsstate', 'ws:open'); report(); };
  ws.onclose = function () { set('wsstate', 'ws:closed'); report(); setTimeout(connect, 2000); };
}
connect();
new EventSource('/events').onmessage = function (e) { set('sse', 'sse:' + e.data); };
fetch('/f6/blob-src.png').then(function (r) { return r.blob(); }).then(function (b) {
  var img = document.getElementById('blob-img');
  img.onload = function () { BLOB_IMG = 'ok'; report(); };
  img.onerror = function () { BLOB_IMG = 'fail'; report(); };
  img.src = URL.createObjectURL(b);
}).catch(function () { BLOB_IMG = 'fail'; report(); });
try {
  var bw = new Worker(URL.createObjectURL(new Blob(["postMessage('ok')"], {type: 'text/javascript'})));
  bw.onmessage = function (e) { if (e.data === 'ok') { BLOB_WORKER = 'ok'; report(); } };
} catch (e) { BLOB_WORKER = 'fail:' + e.name; }
window.addEventListener('message', function (e) {
  if (e.data === 'srcdoc-ok') { SRCDOC = 'ok'; report(); }
});
if (!('serviceWorker' in navigator)) {
  SW_REG = 'unavailable';
} else {
  navigator.serviceWorker.register('/f6/sw.js').then(function () { SW_REG = 'registered'; report(); },
    function (e) { SW_REG = 'failed:' + (e && e.name); report(); });
}
// Off-origin loads from script, each of which the list must stop.
quiet(fetch(AWAY + '/f6/fetch'));
try { new EventSource(AWAY + '/f6/events'); } catch (e) {}
try { new WebSocket(AWAY.replace(/^https:/, 'wss:') + '/f6/ws'); } catch (e) {}
try { navigator.sendBeacon(AWAY + '/f6/beacon', 'x'); } catch (e) {}
try { new Worker('/f6/worker.js'); } catch (e) {}
if (typeof SharedWorker !== 'undefined') { try { new SharedWorker('/f6/shared-worker.js'); } catch (e) {} }
quiet(fetch('https://dash.tail-scale.ts.net:8444/f6/port-probe'));
quiet(fetch('https://esm.sh:8444/f6/cdn-port'));
// A page cannot add to a compiled list: try to, at runtime.
setTimeout(function () {
  [AWAY + '/f6/widen.js', 'https://esm.sh.away.example/f6/widen.js'].forEach(function (src) {
    var s = document.createElement('script'); s.src = src; document.head.appendChild(s);
  });
  quiet(fetch(AWAY + '/f6/widen-fetch'));
  quiet(fetch('https://esm.sh.away.example/f6/widen-fetch'));
  WIDENED = 'done';
  report();
}, 2000);
// Neither a script's click on a marker nor a page-world post to the app's
// handler may open Safari: only a real tap may.
setTimeout(function () {
  var m = document.querySelector('img[data-latchkey-blocked]');
  if (m) { m.click(); }
  try {
    if (handler()) {
      window.webkit.messageHandlers.kiroBlocked.postMessage({event: 'open', url: AWAY + '/f6/img.png'});
    }
  } catch (e) {}
  SYNTHETIC = m ? 'done' : 'done:none';
  report();
}, 4000);
report();
setInterval(report, 1000);
</script>"""

# The same-origin frame's content: a marker must reach into it too.
F6_INNER = """<!doctype html><meta charset=utf-8><title>f6 inner</title>
<img id=inner-img src="__AWAY__/f6/inner-img.png" width=60 height=60>"""

# Same-origin workers that each reach for the away origin (F6 §4.2's rows).
F6_WORKERS = {
    "/f6/worker.js": "fetch('__AWAY__/f6/worker-fetch').catch(function () {});\n",
    "/f6/shared-worker.js": "fetch('__AWAY__/f6/shared-fetch').catch(function () {});\n"
                            "onconnect = function (e) { e.ports[0].start(); };\n",
}

PNG_1X1 = base64.b64decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=")
# F17 §6's page: links that leave the app, tapped and untapped. maps: is the
# "another app" (the simulator has Maps); the away origin is the web link.
# __AUTO__ is what the page tries with no tap at all:
#   "app"  sets location to maps: at 3 s and clicks a hidden maps: link at 4 s
#   "web"  sets location to the away origin every 2 s, ten times
# Each attempt is counted in the report (auto_tries), and auto: done follows
# the last, so a test can tell "nothing happened" from "nothing was tried".
# rendered: true follows the load and two frames. A link is in the
# accessibility tree once it is parsed, before WebKit can hit-test a tap on
# it; tapped then, the tap reaches nothing and no click is ever dispatched.
# A tap test waits for rendered first.
HANDOFF = """<!doctype html><meta charset=utf-8>
__VIEWPORT__
<title>HANDOFF</title>
<style>body { margin: 0; font-size: 22px; padding: calc(8px + env(safe-area-inset-top)) 8px 8px 8px; }</style>
<h1 id=title>HANDOFF</h1>
<p><a id=maps href="maps://?q=Latchkey+tap">Open in Maps</a></p>
<p><button id=js-away onclick="location.href = AWAY + '/away-target?js-tap'">Script link away</button></p>
<a id=maps-hidden href="maps://?q=Latchkey+synthetic" style="display:none">hidden</a>
<script>
var AWAY = '__AWAY__', MODE = '__AUTO__', TRIES = 0, DONE = MODE ? 'pending' : 'none';
var DOC = Math.random().toString(36).slice(2), RENDERED = false;
function report() {
  fetch('/__report', {method: 'POST', headers: {'Content-Type': 'application/json'},
    body: JSON.stringify({doc: DOC, page: 'handoff', mode: MODE, auto: DONE,
                          auto_tries: TRIES, rendered: RENDERED, ts: Date.now()})}).catch(function () {});
}
addEventListener('load', function () {
  requestAnimationFrame(function () {
    requestAnimationFrame(function () { RENDERED = true; report(); });
  });
});
if (MODE === 'app') {
  setTimeout(function () { TRIES++; location.href = 'maps://?q=Latchkey+location'; report(); }, 3000);
  setTimeout(function () { TRIES++; document.getElementById('maps-hidden').click(); DONE = 'done'; report(); }, 4000);
}
if (MODE === 'web') {
  var n = 0;
  var t = setInterval(function () {
    n++; TRIES++;
    location.href = AWAY + '/away-target?untapped=' + n;
    if (n >= 10) { clearInterval(t); DONE = 'done'; }
    report();
  }, 2000);
}
report();
setInterval(report, 1000);
</script>"""
HANDOFF_ROOTS = {"handoff": "", "handoff-app": "app", "handoff-web": "web"}

# F23 §6's page: what the dashboard's voice input does, and what it must not
# be able to do. The main frame asks for the mic (granted on the gateway's
# origin) and the camera (never); a srcdoc frame -- the dashboard's widget
# shape, which inherits the gateway's origin -- asks for the mic (denied:
# subframe). Then the STT socket: one binary frame to /api/ws/stt, one JSON
# reply back, through the app's relay like /ws. Each outcome is "granted" or
# the DOMException's name; "pending" until it is known.
VOICE = """<!doctype html><meta charset=utf-8>
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>voice</title><p>voice input probe</p>
<script>
var r = {page: "voice", doc: Math.random().toString(36).slice(2),
         mic: "pending", camera: "pending", frame_mic: "pending", stt: "pending"};
function report() {
  fetch("/__report", {method: "POST", body: JSON.stringify(r)}).catch(function () {});
}
function gum(c) {
  if (!navigator.mediaDevices) return Promise.resolve("no-mediaDevices");
  return navigator.mediaDevices.getUserMedia(c).then(function (s) {
    s.getTracks().forEach(function (t) { t.stop(); });
    return "granted";
  }, function (e) { return e.name || String(e); });
}
// The main frame's mic stays live until the frame has asked: with it
// stopped, the app's audio session is "playback" again (issue #10), and
// WebKit refuses the frame's capture with InvalidStateError before the
// media-capture policy is asked. Live, the policy is what answers.
var live = null;
window.addEventListener("message", function (e) {
  if (e.data && e.data.frame_mic) {
    r.frame_mic = e.data.frame_mic; report();
    if (live) live.getTracks().forEach(function (t) { t.stop(); });
  }
});
(navigator.mediaDevices ? navigator.mediaDevices.getUserMedia({audio: true}).then(function (s) {
  live = s; return "granted";
}, function (e) { return e.name || String(e); }) : Promise.resolve("no-mediaDevices")).then(function (v) {
  r.mic = v; report();
  return gum({video: true});
}).then(function (v) {
  r.camera = v; report();
  var f = document.createElement("iframe");
  f.srcdoc = "<script>navigator.mediaDevices.getUserMedia({audio:true}).then(" +
    "function(s){s.getTracks().forEach(function(t){t.stop()});parent.postMessage({frame_mic:'granted'},'*')}," +
    "function(e){parent.postMessage({frame_mic:e.name||String(e)},'*')})<\\/script>";
  document.body.appendChild(f);
});
try {
  var ws = new WebSocket("wss://" + location.host + "/api/ws/stt");
  ws.binaryType = "arraybuffer";
  ws.onopen = function () { ws.send(new Uint8Array([0, 1, 2, 3, 4, 5, 6, 7])); };
  ws.onmessage = function (e) {
    try { r.stt = "reply:" + JSON.parse(e.data).type; } catch (x) { r.stt = "bad-reply"; }
    report(); ws.close();
  };
  ws.onerror = function () { if (r.stt === "pending") { r.stt = "error"; report(); } };
} catch (x) { r.stt = "throw:" + x; }
report();
setInterval(report, 1000);
</script>"""

# Issue #10's page: the dashboard's read-aloud, in the order KiroCrew 0.7.2
# plays it (client-*.js, the Web Audio player's unlock()/enqueue()). The
# Speak tap creates and resumes an AudioContext synchronously; the audio
# arrives later (here: a POST answered with a WAV, in the product a
# voice_chunk on /api/ws); enqueue() resumes again if still suspended (1.5 s,
# then "voice_playback_blocked"), decodes, and starts a buffer source. "auto"
# is the same without a tap -- auto-speak's shape -- on its own context.
# Each outcome is "ended" (the source played out), the error, or "pending";
# "*_state" is the context's state when it ended or failed.
SPEAK = """<!doctype html><meta charset=utf-8>
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>speak</title>
<button id=speak style="font-size:40px;padding:30px">Speak</button>
<script>
var r = {page: "speak", doc: Math.random().toString(36).slice(2),
         audio_session: navigator.audioSession ? navigator.audioSession.type : "absent",
         auto: "pending", auto_state: "", tap: "pending", tap_state: ""};
// F25: the chirps' setting on this origin as the page loaded, so a test can
// show read-aloud plays while they are muted. "absent" when nothing stored.
try {
  var chirps = JSON.parse(localStorage.getItem("mc-notification-sound"));
  r.chirps_enabled = chirps && typeof chirps.enabled === "boolean" ? chirps.enabled : "absent";
} catch (e) { r.chirps_enabled = "absent"; }
function report() {
  fetch("/__report", {method: "POST", body: JSON.stringify(r)}).catch(function () {});
}
function synthesize() {
  return fetch("/api/voice/synthesize", {method: "POST", body: "{}"})
    .then(function (res) { return res.arrayBuffer(); });
}
function play(ctx, key) {
  return synthesize().then(function (wav) {
    return (ctx.state === "suspended" ? new Promise(function (ok, no) {
      var t = setTimeout(function () { no(Error("voice_playback_blocked")); }, 1500);
      ctx.resume().then(ok, function () { no(Error("voice_playback_blocked")); })
        .finally(function () { clearTimeout(t); });
    }) : Promise.resolve()).then(function () { return ctx.decodeAudioData(wav); });
  }).then(function (buf) {
    return new Promise(function (ok) {
      var s = ctx.createBufferSource();
      s.buffer = buf; s.connect(ctx.destination);
      s.onended = function () { ok("ended"); };
      s.start(ctx.currentTime + 0.03);
    });
  }).then(function (v) { r[key] = v; }, function (e) { r[key] = e.message || String(e); })
    .then(function () { r[key + "_state"] = ctx.state; report(); });
}
var tapped = null;
document.getElementById("speak").addEventListener("click", function () {
  if (tapped) return;
  tapped = new AudioContext();
  if (tapped.state === "suspended") tapped.resume().catch(function () {});
  play(tapped, "tap");
});
setTimeout(function () { play(new AudioContext(), "auto"); }, 300);
report();
setInterval(report, 1000);
</script>"""


# F24's page: the hooks KiroCrew 0.7.1/0.7.2's chat page offers its drawers
# at phone width (App-e17PGpKz.js), and nothing else. The chat root carries
# data-owns-swipe="left right"; the header's "Toggle sessions" button opens
# the sessions drawer, which shows a [data-testid=sessions-backdrop]; a
# window "toggle-activity-panel" event toggles the activity drawer, whose
# header has a "Close panel" button. "left"/"right" are each drawer's state,
# "events" counts the toggle events. Like the real shell (h-dvh,
# overflow-hidden), the document never scrolls: the chat is an inner
# scroller, which WebKit backs with a scroll view of its own. "top" is its
# scrollTop, so a test can tell whether a swipe also scrolled the chat.
PANES = """<!doctype html><meta charset=utf-8>
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>panes</title>
<style>body{margin:0;font:20px -apple-system;height:100vh;overflow:hidden}
#l,#r,#b{display:none;position:fixed;top:0;bottom:0}
#l{left:0;width:70%;background:#cde;z-index:2}#r{left:0;right:0;background:#edc;z-index:1}
#b{left:0;right:0;background:rgba(0,0,0,.3);z-index:1}
#s{position:absolute;top:120px;bottom:0;left:0;right:0;overflow-y:auto}
#s p{margin:0;padding:20px;border-bottom:1px solid #ccc}</style>
<div data-owns-swipe="left right" style="height:100vh;position:relative">
<button aria-label="Toggle sessions" id=t style="font-size:20px;margin:60px 20px">=</button>
<div id=s></div></div>
<div id=l>Sessions</div>
<div id=r><button aria-label="Close panel" id=c style="font-size:20px;margin:60px 20px">x</button>Activity</div>
<script>
var r = {page: "panes", doc: Math.random().toString(36).slice(2),
         left: "closed", right: "closed", events: 0, top: 0};
var s = document.getElementById("s");
for (var i = 0; i < 60; i++) {
  var p = document.createElement("p"); p.textContent = "Chat line " + i; s.appendChild(p);
}
s.addEventListener("scroll", function () { r.top = Math.round(s.scrollTop); });
function report() {
  r.top = Math.round(s.scrollTop);
  fetch("/__report", {method: "POST", body: JSON.stringify(r)}).catch(function () {});
}
function show(id, on) { document.getElementById(id).style.display = on ? "block" : "none"; }
function left(open) {
  r.left = open ? "open" : "closed"; show("l", open);
  // Like the real page: the backdrop exists only while the drawer does.
  var b = document.getElementById("b");
  if (open && !b) {
    b = document.createElement("div"); b.id = "b"; b.dataset.testid = "sessions-backdrop";
    document.body.appendChild(b);
  } else if (!open && b) { b.remove(); }
  if (b) { b.style.display = "block"; b.onclick = function () { left(false); }; }
  report();
}
function right(open) { r.right = open ? "open" : "closed"; show("r", open); report(); }
document.getElementById("t").addEventListener("click", function () { left(r.left !== "open"); });
document.getElementById("c").addEventListener("click", function () { right(false); });
window.addEventListener("toggle-activity-panel", function () {
  r.events++; right(r.right !== "open");
});
report();
setInterval(report, 1000);
</script>"""


# F25's page: a stub of KiroCrew 0.7.1's notification-sound module
# (MemoryTab-e91XvJr7.js, Tt() and the hook around it). It reads
# localStorage["mc-notification-sound"] once when it starts, as the hook's
# mount does, and again on a window "mc-notification-sound-changed" event or
# a "storage" event for the key. "enabled" is what it read last (the
# module's default is true), "reads" how often it read, "doc" changes only
# with a new document, so a live change can be told from a reload.
CHIRPS = """<!doctype html><meta charset=utf-8>
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>chirps</title>
<p style="font:20px -apple-system;margin:60px 20px">Chirps</p>
<script>
var KEY = "mc-notification-sound";
var r = {page: "chirps", doc: Math.random().toString(36).slice(2),
         enabled: null, volume: null, reads: 0, events: 0};
function report() {
  fetch("/__report", {method: "POST", body: JSON.stringify(r)}).catch(function () {});
}
function read() {
  var s = {enabled: true, volume: 0.35};
  try {
    var raw = localStorage.getItem(KEY);
    if (raw) {
      var t = JSON.parse(raw);
      if (typeof t.enabled === "boolean") s.enabled = t.enabled;
      if (typeof t.volume === "number") s.volume = t.volume;
    }
  } catch (e) {}
  r.enabled = s.enabled; r.volume = s.volume; r.reads++;
  report();
}
read();
window.addEventListener("mc-notification-sound-changed", function () { r.events++; read(); });
window.addEventListener("storage", function (e) { if (e.key === null || e.key === KEY) read(); });
setInterval(report, 1000);
</script>"""


def speak_wav():
    """0.3 s of 440 Hz, 16-bit mono PCM: what SPEAK's synthesize() fetches."""
    rate, n = 22050, 6615
    pcm = b"".join(struct.pack("<h", int(8000 * math.sin(2 * math.pi * 440 * i / rate)))
                   for i in range(n))
    return (b"RIFF" + struct.pack("<I", 36 + len(pcm)) + b"WAVEfmt "
            + struct.pack("<IHHIIHH", 16, 1, 1, rate, rate * 2, 2, 16)
            + b"data" + struct.pack("<I", len(pcm)) + pcm)


# What /__mode?root= accepts: the page, the probes, F6's page, F17's,
# F23's, issue #10's, F24's and F25's. "single", "handoff*", "voice",
# "speak", "panes" and "chirps" are not PROBEs: they report to /__report,
# not /__inset-report.
ROOTS = ("page",) + PROBES + ("single",) + tuple(HANDOFF_ROOTS) + ("voice", "speak", "panes", "chirps")


def away_origin():
    u = urllib.parse.urlsplit(Page.away_url)
    return "%s://%s" % (u.scheme, u.netloc)


def f6(text):
    """Fill SINGLE's (or an /f6/ resource's) placeholders."""
    viewport = re.search(r'<meta name="viewport"[^>]*>', PAGE).group(0)
    return (text.replace("__VIEWPORT__", viewport).replace("__AWAY__", away_origin())
            .replace("__PNG__", base64.b64encode(PNG_1X1).decode()))


class Page(HandshakeInThread, BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    away_url = "https://dash.localtest.me:8443/away-target"

    def log_message(self, fmt, *a):
        print("[dash] %s %s - %s" % (host_of(self), self.client_address[0], fmt % a), flush=True)

    def count(self):
        with STATE_LOCK:
            h = host_of(self)
            REQUESTS[h] = REQUESTS.get(h, 0) + 1
            # The User-Agent tells the app's WKWebView (no "Safari/" token)
            # from Mobile Safari, which the app hands other origins to (R3):
            # both can reach a loopback name like dash.localtest.me.
            ua = self.headers.get("User-Agent") or "-"
            PATHS.append("%s %s %s | %s" % (h, self.command, self.path, ua))

    def do_GET(self):
        self.count()
        path = self.path.split("?", 1)[0]
        # A 5xx on a LIVE connection, which is a different failure from every
        # other mode here. The others close, reset or blackhole, and all of
        # those raise an NSURLError the app can see. `tailscale serve`'s
        # reverse proxy has no error handler, so a stopped Kiro Crew answers
        # 502 with an empty body on a healthy port 443: TLS completes, no
        # NSURLError exists, and until F4 D10 the app committed that emptiness
        # as the document. Reproducing it needs a server that answers, so it
        # could not be tested with any mode the harness already had.
        if FRONT_STATUS and path in ("/", "/index.html"):
            self.send_response(FRONT_STATUS)
            # Go's httputil.ReverseProxy default error handler sends no body.
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        if path == "/ws":
            return self.ws()
        if path == "/api/ws/stt":
            return self.ws(stt=True)
        if path == "/events":
            return self.sse()
        if path == "/healthz":
            return self.body(b'{"ok":true}', "application/json")
        if path == "/away-target":
            # Where /redirect-away points. Deliberately inert -- no scripts, no
            # reports -- because Safari (which the app hands this origin to)
            # can load it: a live page here could post reports as
            # dash.localtest.me and impersonate the app (M2 review).
            return self.body(b"<!doctype html><title>away</title><p>away target</p>",
                             "text/html; charset=utf-8")
        if path == "/redirect-away":
            self.send_response(302)
            self.send_header("Location", self.away_url)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        if path in ("/__inset-cover", "/__inset-plain", "/__inset-product"):
            return self.body(inset_probe(path[len("/__inset-"):]).encode(), "text/html; charset=utf-8")
        if path == "/single-origin":
            return self.body(f6(SINGLE).encode(), "text/html; charset=utf-8")
        if path.startswith("/f6/"):
            return self.f6_get(path)
        if path == "/css2":
            # fonts.googleapis.com's stylesheet shape, for SINGLE's preload.
            return self.body(b"", "text/css")
        # The app loads only a gateway's origin (GatewayAddress.persistable
        # drops any path), so a test reaches a probe by switching what / serves
        # from the control port: POST /__mode?root=cover.
        if ROOT_PROBE == "single" and path in ("/", "/index.html"):
            return self.body(f6(SINGLE).encode(), "text/html; charset=utf-8")
        if ROOT_PROBE == "voice" and path in ("/", "/index.html"):
            return self.body(VOICE.encode(), "text/html; charset=utf-8")
        if ROOT_PROBE == "speak" and path in ("/", "/index.html"):
            return self.body(SPEAK.encode(), "text/html; charset=utf-8")
        if ROOT_PROBE == "panes" and path in ("/", "/index.html"):
            return self.body(PANES.encode(), "text/html; charset=utf-8")
        if ROOT_PROBE == "chirps" and path in ("/", "/index.html"):
            return self.body(CHIRPS.encode(), "text/html; charset=utf-8")
        if ROOT_PROBE in HANDOFF_ROOTS and path in ("/", "/index.html"):
            page = f6(HANDOFF).replace("__AUTO__", HANDOFF_ROOTS[ROOT_PROBE])
            return self.body(page.encode(), "text/html; charset=utf-8")
        if ROOT_PROBE and path in ("/", "/index.html"):
            return self.body(inset_probe(ROOT_PROBE).encode(), "text/html; charset=utf-8")
        return self.body(PAGE.encode(), "text/html; charset=utf-8")

    def f6_get(self, path):
        """SINGLE's resources, from ANY Host: count() has already recorded the
        request, which is all a leak test reads; the answer only has to be
        plausible enough that nothing retries."""
        if path == "/f6/ws":
            # Refused, not accepted: an accepted one would sit in ws_open and
            # blur the page's own /ws in /__state.
            return self.body(b"refused", "text/plain", 403)
        if path == "/f6/cdn.js":
            # Only the allowlisted CDN runs: cdn: ok then proves esm.sh's load
            # was let through, not that some other host answered.
            js = b"window.__F6_CDN = 'ok';\n" if host_of(self) == "esm.sh" else b""
            return self.body(js, "text/javascript")
        if path in F6_WORKERS:
            return self.body(f6(F6_WORKERS[path]).encode(), "text/javascript")
        if path == "/f6/inner":
            return self.body(f6(F6_INNER).encode(), "text/html; charset=utf-8")
        if path == "/f6/redirect-img":
            # Starts same-origin, ends on the away origin: the list must stop
            # the second hop (F6 §4.2).
            self.send_response(302)
            self.send_header("Location", away_origin() + "/f6/redirected.png")
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        if path == "/f6/events":
            # Short, with a long retry: a leak shows once, not as a reconnect storm.
            return self.body(b"retry: 60000\ndata: f6\n\n", "text/event-stream")
        if path.endswith(".png"):
            return self.body(PNG_1X1, "image/png")
        if path.endswith(".css"):
            return self.body(b"", "text/css")
        if path.endswith(".js"):
            return self.body(b"", "text/javascript")
        return self.body(b"ok", "text/plain")

    def do_POST(self):
        self.count()
        if self.path.startswith("/f6/"):
            # sendBeacon and <a ping>: counted above, which is the point.
            return self.body(b"ok", "text/plain")
        if self.path == "/api/voice/synthesize":
            self.rfile.read(int(self.headers.get("Content-Length") or 0))
            return self.body(speak_wav(), "audio/wav")
        if self.path not in ("/__report", "/__inset-report"):
            return self.body(b"not found", "text/plain", 404)
        n = int(self.headers.get("Content-Length") or 0)
        try:
            data = json.loads(self.rfile.read(n) or b"{}")
        except ValueError:
            return self.body(b"bad json", "text/plain", 400)
        # Stamped with the server's clock: "received after the app resumed"
        # cannot be judged by a timestamp the page took, and a frozen app
        # cannot forge a receive time.
        global REPORT_SEQ
        with STATE_LOCK:
            REPORT_SEQ += 1
            data["received_at"] = time.time()
            data["received_seq"] = REPORT_SEQ
            if self.path == "/__report":
                REPORTS[host_of(self)] = data
            elif data.get("probe") in PROBES:
                data["host"] = host_of(self)
                INSETS[data["probe"]] = data
            else:
                return self.body(b"unknown probe", "text/plain", 400)
        return self.body(b'{"ok":true}', "application/json")

    def body(self, b, ctype, status=200):
        self.send_response(status)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(b)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(b)

    def sse(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.send_header("Cache-Control", "no-cache")
        self.send_header("Connection", "keep-alive")
        self.end_headers()
        try:
            for i in range(1000):
                self.wfile.write(("data: tick-%d\n\n" % i).encode())
                self.wfile.flush()
                time.sleep(0.5)
        except (BrokenPipeError, ConnectionResetError, ssl.SSLError):
            pass
        self.close_connection = True

    def ws(self, stt=False):
        """RFC 6455. stt=True is KiroCrew's /api/ws/stt shape (F23 T4): binary
        audio frames in, a JSON transcript out; counted in /__state's
        stt_frames, kept out of ws_open."""
        k = self.headers.get("Sec-WebSocket-Key")
        if not k:
            return self.body(b"missing key", "text/plain", 400)
        acc = base64.b64encode(hashlib.sha1(k.encode() + GUID).digest()).decode()
        self.send_response(101)
        self.send_header("Upgrade", "websocket")
        self.send_header("Connection", "Upgrade")
        self.send_header("Sec-WebSocket-Accept", acc)
        # Frames are written by this thread (echoes) and by /__ws_push's.
        self.ws_write_lock = threading.Lock()
        # Registered before the 101 goes out, so a client that sees the
        # upgrade can count on /__state's ws_open including it.
        if not stt:
            with STATE_LOCK:
                WS_OPEN.add(self)
        self.end_headers()
        self.close_connection = True
        try:
            while True:
                op, payload = self.ws_read()
                if op == 0x8:
                    self.ws_write(0x8, b"")
                    return
                if op == 0x9:
                    self.ws_write(0xA, payload)
                    continue
                if stt and op == 0x2:
                    global STT_FRAMES
                    with STATE_LOCK:
                        STT_FRAMES += 1
                    self.ws_write(0x1, b'{"type":"final","text":"%d bytes"}' % len(payload))
                    continue
                if op in (0x1, 0x2):
                    self.ws_write(op, b"echo:" + payload)
        except Exception:
            return
        finally:
            with STATE_LOCK:
                WS_OPEN.discard(self)

    def drop(self):
        """Cut this WebSocket's TCP connection from another thread, as a
        gateway restart does: no close frame, the client sees the FIN."""
        try:
            self.request.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass

    def push(self, text):
        """Send a text frame from another thread. False if the socket is gone."""
        try:
            self.ws_write(0x1, text.encode())
            return True
        except (OSError, ssl.SSLError):
            return False

    def ws_read(self):
        b1, b2 = self.rfile.read(2)
        op, masked, ln = b1 & 0x0F, b2 & 0x80, b2 & 0x7F
        if ln == 126:
            ln = struct.unpack("!H", self.rfile.read(2))[0]
        elif ln == 127:
            ln = struct.unpack("!Q", self.rfile.read(8))[0]
        mask = self.rfile.read(4) if masked else b"\0\0\0\0"
        data = bytearray(self.rfile.read(ln))
        for i in range(ln):
            data[i] ^= mask[i % 4]
        return op, bytes(data)

    def ws_write(self, op, payload):
        h = bytes([0x80 | op])
        n = len(payload)
        if n < 126:
            h += bytes([n])
        elif n < 1 << 16:
            h += bytes([126]) + struct.pack("!H", n)
        else:
            h += bytes([127]) + struct.pack("!Q", n)
        with self.ws_write_lock:
            self.wfile.write(h + payload)
            self.wfile.flush()


class Control(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    instance = "0"

    def log_message(self, fmt, *a):
        pass

    def reply(self, obj, status=200):
        b = json.dumps(obj, indent=1).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(b)))
        self.end_headers()
        self.wfile.write(b)

    def do_GET(self):
        if self.path != "/__state":
            return self.reply({"error": "not found"}, 404)
        with STATE_LOCK:
            return self.reply({"reports": REPORTS, "requests": REQUESTS, "paths": list(PATHS),
                               "ws_open": len(WS_OPEN), "stt_frames": STT_FRAMES, "front": FRONT_STATUS,
                               "insets": INSETS, "root": ROOT_PROBE or "page",
                               "handshakes": HANDSHAKES, "instance": self.instance})

    def do_POST(self):
        global FRONT_STATUS, ROOT_PROBE
        if self.path == "/__reset":
            with STATE_LOCK:
                REPORTS.clear()
                REQUESTS.clear()
                PATHS.clear()
                INSETS.clear()
                HANDSHAKES.clear()
                global STT_FRAMES
                STT_FRAMES = 0
            return self.reply({"ok": True})
        # POST /__mode?front=502 makes the document answer 5xx on a live
        # connection; front=0 restores it. Deliberately only the document, so
        # /__state and /__report keep working while the front is "down" and a
        # test can still read what happened.
        #
        # It belongs HERE, on the plain-HTTP control port, and not on the
        # dashboard itself: a UI test reaches the dashboard only through the
        # app's SOCKS proxy, so a switch served over TLS on :8443 is one the
        # test cannot operate. It was written on the dashboard handler first;
        # every test posted it to the control port, got a 404, and asserted
        # against a perfectly healthy server. The Makefile's `check` now proves
        # the switch works from this port, and the tests' own `post()` now fails
        # on a non-2xx instead of shrugging at one.
        path, _, query = self.path.partition("?")
        if path == "/__mode":
            q = urllib.parse.parse_qs(query)
            # root=cover|plain|product makes / serve that inset probe (F9 §6),
            # root=shell the dashboard-shaped scroll probe (F15 §6); root=page
            # restores the dashboard page, root=single F6's page, root=handoff*
            # F17's. Independent of front=.
            if "root" in q:
                root = q["root"][0]
                if root not in ROOTS:
                    return self.reply({"error": "root must be one of " + ", ".join(ROOTS)}, 400)
                ROOT_PROBE = "" if root == "page" else root
                if "front" not in q:
                    return self.reply({"ok": True, "front": FRONT_STATUS, "root": root})
            want = q.get("front", ["0"])[0]
            if not re.fullmatch(r"0|5[0-9][0-9]", want):
                return self.reply({"error": "front must be 0 or a 5xx status"}, 400)
            FRONT_STATUS = int(want)
            return self.reply({"ok": True, "front": FRONT_STATUS, "root": ROOT_PROBE or "page"})
        if self.path == "/__drop_ws":
            with STATE_LOCK:
                open_now = list(WS_OPEN)
            for h in open_now:
                h.drop()
            return self.reply({"ok": True, "dropped": len(open_now)})
        if path == "/__ws_push":
            text = urllib.parse.parse_qs(query).get("text", [""])[0]
            if not re.fullmatch(r"[A-Za-z0-9-]{1,32}", text):
                return self.reply({"error": "text must be 1-32 of [A-Za-z0-9-]"}, 400)
            with STATE_LOCK:
                open_now = list(WS_OPEN)
            pushed = sum(1 for h in open_now if h.push(text))
            return self.reply({"ok": True, "pushed": pushed})
        return self.reply({"error": "not found"}, 404)


def ws_drop_probe(port, control_port, ca):
    """Self-test (make check): an open WebSocket is counted by /__state, gets
    what POST /__ws_push sends, twice, and is cut by POST /__drop_ws within
    3 s. Exits non-zero otherwise."""
    import os
    import urllib.request
    ctx = ssl.create_default_context(cafile=ca)
    s = ctx.wrap_socket(socket.create_connection(("127.0.0.1", port), timeout=5),
                        server_hostname="dash.localtest.me")
    key = base64.b64encode(os.urandom(16)).decode()
    s.sendall(("GET /ws HTTP/1.1\r\nHost: dash.localtest.me\r\nUpgrade: websocket\r\n"
               "Connection: Upgrade\r\nSec-WebSocket-Key: %s\r\nSec-WebSocket-Version: 13\r\n\r\n" % key).encode())
    head = b""
    while b"\r\n\r\n" not in head:
        chunk = s.recv(1024)
        if not chunk:
            raise SystemExit("ws_drop_probe: no upgrade response")
        head += chunk
    if not head.startswith(b"HTTP/1.1 101"):
        raise SystemExit("ws_drop_probe: upgrade refused: %r" % head[:80])
    ctl = "http://127.0.0.1:%d" % control_port
    state = json.load(urllib.request.urlopen(ctl + "/__state", timeout=5))
    if state.get("ws_open", 0) < 1:
        raise SystemExit("ws_drop_probe: /__state does not count the open socket: %r" % state.get("ws_open"))
    s.settimeout(3)
    for text in ("probe-1", "probe-2"):
        req = urllib.request.Request(ctl + "/__ws_push?text=" + text, method="POST")
        pushed = json.load(urllib.request.urlopen(req, timeout=5)).get("pushed", 0)
        frame = b""
        want = bytes([0x81, len(text)]) + text.encode()
        while len(frame) < len(want):
            try:
                chunk = s.recv(len(want) - len(frame))
            except OSError:  # a timeout too: reported below, not as a traceback
                break
            if not chunk:
                break
            frame += chunk
        if pushed < 1 or frame != want:
            raise SystemExit("ws_drop_probe: /__ws_push %s: pushed %r, got %r" % (text, pushed, frame))
    reply = json.load(urllib.request.urlopen(urllib.request.Request(ctl + "/__drop_ws", method="POST"), timeout=5))
    if reply.get("dropped", 0) < 1:
        raise SystemExit("ws_drop_probe: /__drop_ws dropped nothing: %r" % reply)
    try:
        data = s.recv(16)
    except (ssl.SSLError, OSError):
        data = b""           # a reset is a cut too
    if data:
        raise SystemExit("ws_drop_probe: the socket was not cut; got %r" % data)
    s.close()
    state = json.load(urllib.request.urlopen(ctl + "/__state", timeout=5))
    if state.get("ws_open", 1) != 0:
        raise SystemExit("ws_drop_probe: a dropped socket is still counted: %r" % state.get("ws_open"))


def serve(server):
    t = threading.Thread(target=server.serve_forever, daemon=True)
    t.start()
    return t


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--port", type=int, default=8443)
    ap.add_argument("--control-port", type=int, default=8480)
    ap.add_argument("--cert", required=True)
    ap.add_argument("--key", required=True)
    ap.add_argument("--away-url",
                    help="where /redirect-away sends the browser (another origin); "
                         "default https://dash.localtest.me:<--port>/away-target")
    ap.add_argument("--instance", default="0",
                    help="which harness instance this is (F14); /__state reports it")
    a = ap.parse_args()
    # The away origin is this server under its public loopback name, so it
    # follows --port: an instance on another port must not send the page to
    # its sibling's dashboard.
    Page.away_url = a.away_url or "https://dash.localtest.me:%d/away-target" % a.port
    Control.instance = a.instance

    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(a.cert, a.key)
    ctx.sni_callback = count_handshake

    v4 = LocalServer(("127.0.0.1", a.port), Page)
    v4.socket = wrap_listener(ctx, v4.socket)   # handshake per connection (tls_accept)
    servers = [v4]
    try:
        v6 = LocalServer6(("::1", a.port), Page)
        v6.socket = wrap_listener(ctx, v6.socket)
        servers.append(v6)
    except OSError as e:
        print("dashboard: no IPv6 loopback (%s); IPv4 only" % e, flush=True)
    control = LocalServer(("127.0.0.1", a.control_port), Control)
    servers.append(control)

    for s in servers:
        serve(s)
    print("dashboard https://127.0.0.1:%d/ and https://[::1]:%d/, control http://127.0.0.1:%d/__state"
          % (a.port, a.port, a.control_port), flush=True)
    try:
        while True:
            time.sleep(3600)
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
