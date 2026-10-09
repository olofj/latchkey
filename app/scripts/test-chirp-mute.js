// Copyright (c) 2026 Olof Johansson
// SPDX-License-Identifier: BSD-3-Clause

// Runs F25's chirp-mute scripts (PageScriptSources.chirpMuteApply and
// chirpMute(origin:muted:generation:)) under Node against a fake window.
// Invoked by test-page-scripts.sh, which passes the sources as JSON on stdin.

'use strict';
const fs = require('fs');
const vm = require('vm');

const p = JSON.parse(fs.readFileSync(0, 'utf8'));
let failures = 0;
let checks = 0;

function expect(cond, what, detail) {
  checks++;
  if (!cond) { failures++; console.log(`  FAIL: ${what}${detail ? '\n        ' + detail : ''}`); }
}

// KiroCrew 0.7.1's reader, MemoryTab-e91XvJr7.js `Tt()`, de-minified: what
// the dashboard makes of whatever the script stored.
const DEFAULTS = { enabled: true, volume: 0.35, perCategory: { all: 'chime' } };
function dashboardReads(storage) {
  try {
    const raw = storage.getItem('mc-notification-sound');
    if (!raw) return { ...DEFAULTS, perCategory: { ...DEFAULTS.perCategory } };
    const t = JSON.parse(raw);
    const n = { ...DEFAULTS.perCategory, ...(t.perCategory || {}) };
    return {
      enabled: typeof t.enabled === 'boolean' ? t.enabled : DEFAULTS.enabled,
      volume: typeof t.volume === 'number' ? t.volume : DEFAULTS.volume,
      perCategory: n,
    };
  } catch (e) {
    return { ...DEFAULTS, perCategory: { ...DEFAULTS.perCategory } };
  }
}

// A page on `origin`: localStorage, window events, and the app world's
// message handler. `refuseWrites` makes setItem throw (a full or disabled
// storage); `handler: false` leaves the handler out.
function page({ origin = p.origin, seed, refuseWrites = false, handler = true } = {}) {
  const store = new Map();
  if (seed !== undefined) store.set(p.key, seed);
  const pg = { events: [], posts: [], store };
  pg.localStorage = {
    getItem: (k) => (store.has(k) ? store.get(k) : null),
    setItem: (k, v) => { if (refuseWrites) throw new Error('QuotaExceededError'); store.set(k, String(v)); },
  };
  class CustomEvent { constructor(type) { this.type = type; } }
  pg.window = {
    location: { origin },
    localStorage: pg.localStorage,
    dispatchEvent: (e) => { pg.events.push(e.type); return true; },
  };
  if (handler) {
    pg.window.webkit = { messageHandlers: { [p.handler]: { postMessage: (m) => pg.posts.push(m) } } };
  }
  pg.context = vm.createContext({ window: pg.window, JSON, Array, CustomEvent });
  pg.apply = (muted) => vm.runInContext(`(${p.apply})(${muted})`, pg.context);
  pg.run = (script) => vm.runInContext(script, pg.context);
  pg.stored = () => (store.has(p.key) ? JSON.parse(store.get(p.key)) : undefined);
  return pg;
}

console.log('\n== chirpMute');

expect(p.key === 'mc-notification-sound', 'the key is the dashboard\'s', p.key);
expect(p.event === 'mc-notification-sound-changed', 'the event is the dashboard\'s', p.event);

// First launch: nothing stored, muted. The dashboard would default to on.
let pg = page();
expect(dashboardReads(pg.localStorage).enabled === true, 'control: with no key the dashboard chirps');
expect(pg.apply(true) === 'no-key', 'no key: no-key');
expect(pg.stored().enabled === false, 'no key: enabled false is written', JSON.stringify(pg.stored()));
expect(dashboardReads(pg.localStorage).enabled === false, 'and the dashboard reads it as off');
expect(dashboardReads(pg.localStorage).volume === 0.35, 'with its own default volume');
expect(pg.events.length === 1 && pg.events[0] === p.event, 'the change event is dispatched once', pg.events);

// The owner's own volume and categories survive both directions.
const own = JSON.stringify({ enabled: true, volume: 0.8, perCategory: { all: 'ding', approval: 'none' } });
pg = page({ seed: own });
expect(pg.apply(true) === 'applied', 'a stored setting: applied');
let s = pg.stored();
expect(s.enabled === false && s.volume === 0.8 && s.perCategory.all === 'ding' && s.perCategory.approval === 'none',
       'muting keeps volume and perCategory', JSON.stringify(s));
expect(pg.apply(false) === 'applied', 'unmuting: applied');
s = pg.stored();
expect(s.enabled === true && s.volume === 0.8 && s.perCategory.approval === 'none',
       'unmuting keeps them too', JSON.stringify(s));
expect(dashboardReads(pg.localStorage).enabled === true, 'and the dashboard chirps again');
expect(pg.events.length === 2, 'one event per apply', pg.events);

// Garbage is replaced, as the dashboard would ignore it.
for (const seed of ['{not json', '[1,2]', 'null', '"on"']) {
  pg = page({ seed });
  expect(pg.apply(true) === 'no-key', `unusable value ${seed}: no-key`);
  expect(pg.stored().enabled === false, `unusable value ${seed}: replaced`, JSON.stringify(pg.stored()));
}

// Storage refuses: reported, never thrown, no event.
pg = page({ refuseWrites: true });
let threw = false;
let r;
try { r = pg.apply(true); } catch (e) { threw = true; }
expect(!threw && r === 'failed', 'a refused write: failed, not thrown', r);
expect(pg.events.length === 0, 'and no event', pg.events);

// The document-start script: its origin only, and it reports.
expect(typeof p.muted === 'string' && p.muted.length > 0, 'the script is built for a plain origin');
pg = page();
pg.run(p.muted);
expect(pg.stored() && pg.stored().enabled === false, 'on its origin it mutes', JSON.stringify(pg.stored()));
expect(pg.posts.length === 1 && pg.posts[0].status === 'no-key' && pg.posts[0].muted === true
       && pg.posts[0].generation === 0, 'and posts status, state and generation', JSON.stringify(pg.posts));

for (const other of ['https://gw.tail-scale.ts.net:8443', 'https://evil.example', 'null']) {
  pg = page({ origin: other });
  pg.run(p.muted);
  expect(pg.stored() === undefined && pg.posts.length === 0 && pg.events.length === 0,
         `on ${other} it does nothing`);
}

// A toggle adds a newer script; both run at the next document start, in
// order, and the newer wins.
pg = page({ seed: own });
pg.run(p.muted);
pg.run(p.unmuted);
expect(pg.stored().enabled === true, 'the newer script wins', JSON.stringify(pg.stored()));
expect(pg.posts.map((m) => m.generation).join() === '0,1', 'each posts its generation',
       JSON.stringify(pg.posts));

// No handler (or one that throws): the page is never broken.
pg = page({ handler: false });
threw = false;
try { pg.run(p.muted); } catch (e) { threw = true; }
expect(!threw && pg.stored().enabled === false, 'no handler: still applied, nothing thrown');

expect(p.refused === null, 'an origin with a quote is refused', String(p.refused));

console.log('');
if (failures === 0) {
  console.log(`${checks}/${checks} chirp mute checks passed`);
} else {
  console.log(`${failures} of ${checks} chirp mute checks FAILED`);
  process.exit(1);
}
