// The browser corpus kind's driver: loads one built program into a page,
// drives it with a script of steps, and prints what the page showed after
// the load and after every step. The corpus walker compares that transcript
// with the fixture's golden (tests/corpus/README.md, `browser/`).
//
//   node driver.mjs --dom=<happy-dom.mjs> [--server=127.0.0.1:<port> [--wait-handshakes]] <entry.mjs> [<steps>]
//   node driver.mjs --chrome=<ws://…/devtools/browser/…> <entry.mjs> [<steps>]
//
// The first runs the page in Node under happy-dom (the gates); the second in
// a headless Chrome the caller launched, as a fresh target (`zorg build
// test-browser`). Both run the same page code below — the prelude, the step
// runner and the serialiser — so a transcript differs between them only
// where the two DOMs do.
//
// Exit 0: the transcript is on stdout. Exit 1: the page threw an uncaught
// exception, or a step could not run; the transcript so far is on stdout and
// the reason on stderr. Exit 2: the driver was called wrongly.
//
//   node driver.mjs --dom=<happy-dom.mjs> [--steps=<steps>] --page=<entry.mjs>@<report.json>…
//
// runs each page in turn in this one process, each in a page of its own,
// and writes what a run of it alone would have given — its exit code,
// stdout and stderr — to its report, as `{"code":…,"stdout":…,"stderr":…}`.
// A `--fiber-page=<entry.mjs>@<report.json>` is such a page whose test hook
// asks a development build to run every listener subscription in a fiber
// (`fiberSubscriptions`, below; docs/design/boundary.md §9.8.5). The corpus
// walker runs a fixture's development and release builds so — and its
// development build again as a `--fiber-page` when that build carries the
// hook: Node starts, and compiles the DOM, once for all of them.
//
// A `--html-page=<entry.mjs>@<report.json>` is such a page opened on the
// page the build wrote — the `index.html` beside the entry file, its body
// and the body's attributes, its module and `src` scripts left out, since the driver
// imports the program itself, and its inline scripts run (prerender.md §6.5) — where every other page opens on an empty
// body (docs/design/prerender.md §11, slice P1: a prerendered page holds
// the program's first render before the program runs). When the script's
// setup steps hold a `url`, the page is the file a static host answers that
// address with (§7.4, `beni serve`'s rule): `/` and a path ending in `/` its
// `index.html`, any other path the file itself, else its `index.html`, else `<path>.html`, else
// the root `index.html`, the single-page fallback.
//
// A `--fuzz=<spec.json>@<report.json>` is a run of the page fuzzer
// (`fuzz.mjs`, docs/design/browser-direct.md §8.3) in the same process:
// two builds the spec names, replayed against each other on random
// sequences of steps, in pages this driver makes. Its report is the
// fuzzer's verdict, in the same three fields.
//
// The steps file has one step per line; `#` starts a comment line:
//
//   click <selector> [ctrl|shift|alt|meta]… [button:<n>]
//                               a bubbling, cancelable `click` MouseEvent with
//                               those modifiers held and that `button`
//                               (default 0); one whose default a handler or a
//                               listener prevented logs `(click's default
//                               prevented)` when its dispatch returns; one on a
//                               link nothing prevented is stopped by the
//                               driver after every listener of the page and
//                               logs `(the host follows the link to "<href>")`
//   click <selector> <n>        `n` of them in one task, then the line
//                               `(the step's task ended)` in the transcript
//   click-wait <selector> <target> "<text>"
//                               a click, then a wait in real time, 5 s at
//                               most, until the target's text is `text`
//                               or the page throws: for a native worker's
//                               work, which settling does not wait for.
//                               Under `throws` only the throw ends it
//   flush <selector>…           a click, then the program runtime's `flush`
//                               export in the same task, then the line
//                               `(flushed)`; with several selectors, each
//                               in turn, all in that one task
//   input <selector> "<text>"   set `.value`, then a bubbling `input` InputEvent
//   set <selector> "<text>"     set `.value` and dispatch nothing: a write no
//                               event reveals, as a script outside beni makes
//   type <selector> "<text>"    per character, a task of its own: append it to
//                               the live `.value`, then an `input` InputEvent;
//                               the page settles between two characters, as
//                               it does between two keystrokes
//   key <selector> <key> [<modifier>…] [code:<code>]
//                               `keydown` then `keyup` KeyboardEvents with that
//                               `key`, each modifier (`ctrl`, `shift`, `alt`,
//                               `meta`, `repeat`) set and `code` given (default
//                               ""); each one whose default a handler
//                               prevented logs `(keydown's default prevented)`
//                               or `(keyup's …)` when its dispatch returns
//   dblclick <selector>         a bubbling, cancelable `dblclick` MouseEvent
//                               (`detail` 2), alone: no `click`s before it
//   drag <selector> <name>      a bubbling drag event (`dragstart`, `drag`,
//                               `dragenter`, `dragover`, `dragleave`, `drop`,
//                               `dragend`), a MouseEvent with no
//                               `dataTransfer`, cancelable but for
//                               `dragleave` and `dragend`; one whose default
//                               a handler prevented logs `(drop's default
//                               prevented)` (or its own name's)
//   press <selector> [right]    a user's click: trusted, as the browser
//                               dispatches one with nothing of the page's
//                               beneath it (Chrome: `Input.dispatchMouseEvent`
//                               at the element's centre, which nothing may
//                               cover) — the button pressed, which focuses
//                               the nearest focusable element, the page
//                               settled, then released; a listener the
//                               driver added on the window, after every
//                               listener of the page, logs `(a later listener
//                               ran)` from the `click`. With `right`, the
//                               right button: `contextmenu` comes after the
//                               `mousedown`, and `auxclick` in place of the
//                               `click`; the later listener hears the
//                               `contextmenu`, and logs `(contextmenu's
//                               default prevented)` first when a handler
//                               prevented it
//   focus <selector>            `.focus()`
//   blur <selector>             `.blur()`
//   advance <ms> [tasks]        move the page's virtual clock on by `ms`,
//                               firing each timer that comes due, in
//                               order, the page settling after each as a
//                               step's page settles (`settle`), before the
//                               next fires; with
//                               `tasks`, `(the timer's task ended)` is logged
//                               as each timer's callback returns, before any
//                               microtask it queued
//   frame <n> [<ms>] [tasks]    draw `n` virtual frames, each `ms` (default
//                               16) after the one before: the clock moves on
//                               as `advance` moves it, then the callbacks
//                               `requestAnimationFrame` was asked for before
//                               the frame began run in one task, in order,
//                               each handed the frame's time; the frame is
//                               logged `(frame at <t> ms: <k> callbacks)`
//                               before they run, `k` those asked for before
//                               it began (one an earlier callback cancels is
//                               counted, and does not run);
//                               with `tasks`, `(the frame's task ended)` as
//                               its callbacks return; the page settles after
//                               each frame, as after a timer, before the
//                               clock moves on
//   frames                      log `(frames: <n>)`, the callbacks asked
//                               for and neither run nor cancelled
//   event <window|document|selector> <name> [<n>]
//                               `n` (default 1) plain `Event`s of that name
//                               on the window, the document or the element,
//                               in one task
//   url "<url>"                 `history.replaceState` to the URL, relative to
//                               the page's (`"?q=1#/active"`); nothing fires
//   hash "<#fragment>"          the same, then one `popstate` and one
//                               `hashchange` on the window
//                               in the step's task — what following a link
//                               to the fragment does, without happy-dom's
//                               second event
//   back / forward              `history.back()` / `history.forward()`, then
//                               wait for the `popstate` the traversal fires
//   location                    log `(location: <path><?query><#fragment>)`
//   title                       log `(title: "<document.title>")`
//   file                        as the script's first step: the page is opened
//                               from a file, its address `file:`, not `http:`
//   throws load                 after the steps that set the page up: the
//                               program must throw while it loads
//   store <local|session> "<key>" "<value>"
//                               `setItem` on that storage
//   storage <local|session>     log `(localStorage: {…})`, every item by key
//   fullscreen <allow|refuse|unsupported|inactive>
//                               how the page's scripted Fullscreen API
//                               answers the next requests (default
//                               `allow`): show the element, reject with a
//                               `TypeError`, `fullscreenEnabled` false, or
//                               no user activation
//   fullscreen escape           leave full screen, as the user's Escape
//                               key does
//   timers                      log `(timers: <n>)`, the timers the virtual
//                               clock holds that have not fired or been cleared
//   posted                      wait in real time, 5 s at most, until every
//                               `iframe` with a `srcdoc` has loaded, and
//                               100 ms more; then log
//                               `(#<id> posted <json>)` for each message a
//                               frame posted to the page since the last
//                               `posted`, by frame in document order, or
//                               `(no frame posted)`
//   listeners <window|document> [<name>]
//                               log `(listeners: <n>)`, the listeners the page
//                               added to that target (for that event) and has
//                               not removed
//   respond <n> <status> "<body>" [<name>: "<value>"]…
//                               answer the `n`-th request the page made with a
//                               `Response` of that status, body and headers,
//                               its `url` the request's
//   respond <n> <status> chunks "<a>" "<b>"… [<name>: "<value>"]… [open]
//                               the same, its body a stream that yields each
//                               chunk in a task of its own, the page settling
//                               (`settle`) before each chunk and before the
//                               end; `open` leaves it unfinished. A
//                               request the page aborted is not answered and
//                               logs `(fetch <n> was aborted: …)`
//   fail <n>                    reject the `n`-th request with `new
//                               TypeError("Failed to fetch")`, the Fetch
//                               standard's network error
//   socket <n> open ["<protocol>"]
//                               the `n`-th WebSocket the page made opens,
//                               with that subprotocol (default none). The
//                               protocol must be one the page offered, and
//                               a page that offered some must get one: a
//                               host fails any other handshake
//   socket <n> message "<text>" the server sends a text message
//   socket <n> binary <bytes>   the server sends a binary message of that
//                               many bytes
//   socket <n> close <code> "<reason>"
//                               the server's close frame: `close`, clean
//   socket <n> fail             the connection fails: `error`, then `close`
//                               with 1006, not clean
//   socket <n> error-only       the connection fails as WebKit fails one:
//                               `error`, and no `close`
//   socket <n> buffered <bytes> set the socket's `bufferedAmount`
//   socket <n> wait <k>|open|closed
//                               with `--server` only: give the page what
//                               the host's socket did, one event at a time
//                               in order, until the socket has received
//                               `k` messages in all, has opened, or has
//                               closed; the next event is waited for in
//                               real time, 5 s at most
//   socket blocked              the next `new WebSocket` throws a
//                               `SecurityError`
//   sockets                     log `(sockets: <n>)`, the sockets the page
//                               made and has not closed
//   inject <selector> "<html>"  before the program loads, on a page opened
//                               with `--html-page` that holds a prerendered
//                               unit (`[data-beni]`): the HTML inserted
//                               before the element, as an extension inserts
//                               it; on a page with no unit it does nothing
//   retag <selector> <name>     the same, the element replaced by one of
//                               element `name` with its attributes and
//                               children
//   remove <selector>           the same, the element taken out
//   retext <selector> "<text>"  before the program loads: the element's text
//                               replaced, on any page — a data site's
//                               `script[data-beni-data]` a host changed
//                               (docs/design/prerender.md §8.6)
//   fresh                      before the program loads: the prerendered
//                               unit is to be mounted fresh, not taken over
//                               (docs/design/prerender.md §6.4). Without
//                               it, a `--html-page` page whose unit the load
//                               does not take over whole — an element
//                               taken out of the page or made by the mount
//                               — fails; with it, one that keeps any
//                               element of the unit fails. A page with no
//                               unit checks neither
//   early <step>                a `click`, `input`, `set` or `event` step
//                               made on a prerendered page before its
//                               program loads, after its inline scripts ran
//                               (docs/design/prerender.md §6.5): a user's
//                               input before the takeover. It is a setup
//                               step, its heading alone in the transcript;
//                               on a page with no unit it does nothing
//   throws <step>               any step above, which must make the page
//                               throw: each uncaught exception is the line
//                               `(threw: <its first line>)` instead of the
//                               end of the run, and none is a failure
//
// The page's clock is virtual from the start: `Date.now()` and
// `performance.now()` are 0 until an `advance` or `frame` step moves them,
// a `setTimeout` callback runs only when such a step reaches its time, and
// a `requestAnimationFrame` callback only when a `frame` step draws a
// frame — in Chrome as in happy-dom.
//
// A step's page is the page once all the work core's scheduler queued for
// the step has run, in both DOMs: its microtasks, then turns of the event
// loop while the scheduler has a continuation queued — a `setImmediate`
// under happy-dom, a message to a `MessagePort` in Chrome, which has no
// `setImmediate` and whose messages the prelude counts from the post to the
// delivery. A turn is one task the driver queues in that same queue — a
// `setImmediate`, a message to a port of its own — and waits for no real
// time. After 1 000 such turns the driver stops waiting and fails the
// step with an error that says so; the step fires no later timer, frame or
// chunk, and a later settle of that page waits one turn. Work a page starts
// outside that scheduler — a
// `window.postMessage`, a `BroadcastChannel`, a worker's reply, a
// `requestIdleCallback` — is not waited for.
//
// The page's `fetch` is scripted from the start: each call is logged as it
// is made, `(fetch <n>: <METHOD> <path> <headers> [<body>]
// [credentials:<mode>])` — the headers as JSON, by lower-cased name, a
// multipart boundary written `…`, a `FormData` body as its entries, a
// buffer as its length, and the bytes of each on lines `(fetch <n> carries
// …)` after it — and
// stays pending until a `respond` or `fail` step answers it. Aborting it
// rejects it with the signal's reason, as the host's `fetch` does, and logs
// `(fetch <n> aborted: <the reason's name>)`. A `data:` URL is the host's
// own `fetch`, not numbered or logged. Its native promise and finite
// response-body reads are counted until they settle, so a snapshot cannot
// precede their replies. A scripted request still pending when the script
// ends fails the run, as an uncaught exception does.
//
// The page's `WebSocket` is scripted too (docs/design/boundary.md §9.11
// (l)): each socket is logged as it is made, `(socket <n>: <path>
// [<protocols>])`, and stays connecting until a `socket` step answers it;
// what the page sends and closes is logged as it happens.
//
// With `--server=127.0.0.1:<port>` (happy-dom only), the page is opened
// from that address, and its sockets are happy-dom's own `WebSocket`
// (which wraps the `ws` library), connected to the server there. Node's
// `WebSocket` (undici) cannot serve: it calls `unref` on what `setTimeout`
// returns, and the page's virtual clock returns a number, as a browser's
// does. Each socket is still numbered and logged. What the host's socket
// does is held, and reaches the page only in a `socket <n> wait` step, in
// the order it happened, so a step's snapshot never depends on when the
// server answered. The line of each step the driver has run goes to file
// descriptor 3, for the serve driver that started the page
// (`tests/serve/driver.mjs`'s `page` steps). `--wait-handshakes` is a test
// of that hold: after each step, the driver waits until the host has
// answered every socket's handshake, and lets the page settle again before
// the snapshot. Without the hold, the snapshot would then show the open.
//
// The page never leaves its document. A navigation it starts to another
// document — `location.assign`, `replace` or `reload`, a write to
// `location.href` — is stopped as it starts and logs `(the host leaves the
// page for "<url>")`, the address as the fetch log writes one; the address
// stays, and no event of the page's fires — Chrome's Navigation API reports
// the cancel, `navigateerror` with an `AbortError` on `navigation`, which no
// platform reads. A navigation inside the document (a fragment, `pushState`)
// runs as the host runs it. Chrome would load the other
// document, under the driver's feet, and happy-dom, whose window loads
// nothing, would change only the address. The page's history begins at the
// page in both: a Chrome target opens at `about:blank`, which the driver
// drops from its history once the page has loaded, so `back` past the
// page's first entry does nothing.
//
// The two lines are written when the step's own task ends, before any
// microtask it queued, so what the page logged before and after them says
// what ran in that task: a render the program ran at once is logged
// before the line, one it deferred after. The program runtime is the
// module the entry file imports `run` from: `_platform/runtime.foreign.mjs`,
// or a base platform's under `_platform/_<name>/` when the program's
// platform is layered on it.
//
// A selector is one CSS selector without spaces (`#id`, `li:nth-child(2)>a`)
// and must match an element. Events are dispatched with `dispatchEvent`, in
// both DOMs, so none is trusted and `key` types nothing: text goes in with
// `input`. The two exceptions are trusted as Chrome makes them: `press`, and
// the focus events a `focus()` or `blur()` call fires. happy-dom has no
// `isTrusted`, so the prelude gives it one that says so (an emulation: a
// trusted event here is still dispatched from the driver's stack, where
// Chrome runs microtasks between two listeners of a user's click).

import { Console } from "node:console";
import { fstatSync, mkdirSync, readFileSync, statSync, writeFileSync, writeSync } from "node:fs";
import { enableCompileCache } from "node:module";
import { tmpdir } from "node:os";
import { basename, dirname, join, resolve } from "node:path";
import process from "node:process";
import { Writable } from "node:stream";
import { fileURLToPath, pathToFileURL } from "node:url";
import { pruneCompileCache } from "./compile-cache.mjs";

// happy-dom is one 890 kB file that every run compiles. V8's code cache for
// it (and this file), kept between runs, makes a run about 100 million
// instructions cheaper — the test budget counts Node's. It changes nothing a
// page does: a stale or missing cache is compiled again.
//
// Node keys an entry by the compiled file's absolute path, so the cache
// lives in the checkout's own `zig-out/`: a checkout's happy-dom is one
// entry, replaced when it changes, and a worktree's cache goes with it.
// Every page program is compiled too, each from a project directory no
// later run repeats, so its entries are never read again and would pile
// up without end: once a cache holds more than 1 024 entries, the old ones
// go (`compile-cache.mjs`), a few at a run, so that what a page spends on
// pruning does not depend on the size of the cache a fuzz sweep left.
const cacheDir = fileURLToPath(new URL("../../zig-out/browser-driver-cache", import.meta.url));
pruneCompileCache(cacheDir);
enableCompileCache(cacheDir);

// ---------------------------------------------------------------------------
// Page code. Each function is self-contained: Chrome receives its source.
// ---------------------------------------------------------------------------

// Installed before the program runs: console output and uncaught exceptions
// are recorded, in order, for the driver to collect after each phase.
function prelude() {
  // `unsettled` is set once a settle of the page reaches its cap: the step
  // has failed, and every later settle of the page waits one turn.
  const record = { log: [], errors: [], unsettled: false };
  globalThis.__beniHarness = record;
  // A native host promise settles in real time, after work outside the
  // page: each one the page is waiting for is counted from its call to its
  // settling, for `settle`. In either DOM, data: fetches and their finite
  // body reads, an image's `decode` and `createImageBitmap` (`Browser.Image`);
  // and in Chrome, Chrome's own WebGPU (docs/design/webgpu.md §10), with
  // `--webgpu` or without: without it, `requestAdapter` still answers
  // null in real time, after the turn that ends a settle (#3491). The fake
  // host (tests/platforms/gpu/GpuHost.js) replaces `navigator.gpu` and
  // calls none of these. The count sees the promise, never
  // changes it: the page's own reactions get what the host gave. The
  // count is `gpu` because WebGPU's promises were its first, and the test
  // host's media loads add to it (tests/platforms/gpu/GpuHost.js).
  record.gpu = { pending: 0 };
  const count = (owner, name) => {
    if (owner === undefined || typeof owner[name] !== "function") return;
    const original = owner[name];
    owner[name] = function (...args) {
      const promise = original.apply(this, args);
      record.gpu.pending += 1;
      const done = () => {
        record.gpu.pending -= 1;
      };
      promise.then(done, done);
      return promise;
    };
  };
  count(globalThis.HTMLImageElement?.prototype, "decode");
  count(globalThis, "createImageBitmap");
  count(globalThis.GPU?.prototype, "requestAdapter");
  count(globalThis.GPUAdapter?.prototype, "requestDevice");
  count(globalThis.GPUDevice?.prototype, "popErrorScope");
  count(globalThis.GPUDevice?.prototype, "createComputePipelineAsync");
  count(globalThis.GPUDevice?.prototype, "createRenderPipelineAsync");
  count(globalThis.GPUShaderModule?.prototype, "getCompilationInfo");
  count(globalThis.GPUBuffer?.prototype, "mapAsync");
  count(globalThis.GPUQueue?.prototype, "onSubmittedWorkDone");
  // Every page starts with empty storage: Chrome keeps an origin's
  // across the pages of one run, happy-dom's window starts empty.
  try {
    localStorage.clear();
    sessionStorage.clear();
  } catch {}
  // The page's clock is virtual: `Date.now()` starts at 0 and moves only
  // when an `advance` step moves it, and a `setTimeout` callback runs only
  // when an `advance` step reaches its time. The driver keeps the real
  // timer for itself.
  const clock = { now: 0, next: 1, timers: [], real: globalThis.setTimeout.bind(globalThis) };
  record.clock = clock;
  globalThis.setTimeout = (fn, ms, ...args) => {
    const id = clock.next++;
    // Both hosts fire a timer whose delay is past 2³¹ − 1 ms after 1 ms;
    // so does this clock.
    const asked = Number(ms);
    const wait = asked > 2147483647 ? 1 : asked;
    clock.timers.push({ id, due: clock.now + (wait > 0 ? wait : 0), fn, args });
    return id;
  };
  globalThis.clearTimeout = (id) => {
    clock.timers = clock.timers.filter((t) => t.id !== id);
  };
  // An interval is a timer that is set again for its next time as it fires,
  // under the same id, until it is cleared.
  globalThis.setInterval = (fn, ms, ...args) => {
    const id = clock.next++;
    const asked = Number(ms);
    const every = asked > 2147483647 ? 1 : asked > 0 ? asked : 0;
    clock.timers.push({ id, due: clock.now + every, fn, args, every });
    return id;
  };
  globalThis.clearInterval = globalThis.clearTimeout;
  Date.now = () => clock.now;
  // So is `performance.now()`, which `Clock.elapsed` reads on the real
  // clock: it reads the same virtual time, as the fuzzer's pin does. It is
  // the page's own property, which shadows the host's `Performance`
  // method; a happy-dom page shares Node's `performance` with the driver,
  // and its `close` deletes the property again. The driver keeps the
  // host's reading for itself, for a real deadline.
  clock.realNow = globalThis.performance.now.bind(globalThis.performance);
  Object.defineProperty(globalThis.performance, "now", { configurable: true, writable: true, value: () => clock.now });
  // The page's frames are virtual too: a `requestAnimationFrame` callback
  // runs only when a `frame` step draws a frame, in both DOMs, so how many
  // frames a page asks for, and what each sends, is the script's and not
  // the host's display. Their ids are the timers'.
  // `drawing` holds the callbacks of the frame being drawn, so one that an
  // earlier callback of that frame cancels does not run, as the host's
  // does not.
  clock.frames = [];
  clock.drawing = [];
  globalThis.requestAnimationFrame = (fn) => {
    const id = clock.next++;
    clock.frames.push({ id, fn, cancelled: false });
    return id;
  };
  globalThis.cancelAnimationFrame = (id) => {
    for (const f of clock.drawing) if (f.id === id) f.cancelled = true;
    clock.frames = clock.frames.filter((f) => f.id !== id);
  };
  // `settle`'s turn of the event loop: one task the driver queues in the
  // queue core's scheduler goes on in, and no timer, which Node holds to
  // 1 ms and Chrome, nested, to 4 ms. Under happy-dom it is Node's
  // `setImmediate`; in Chrome, which has none, a message to a port of the
  // driver's own channel, made here before the page runs and before the
  // ports below are counted, so the count never sees it. Each message
  // resolves the oldest turn waiting.
  if (typeof process === "object") {
    const immediate = globalThis.setImmediate;
    record.turn = () => new Promise((done) => immediate(done));
  } else {
    const channel = new MessageChannel();
    const send = MessagePort.prototype.postMessage;
    const waiting = [];
    channel.port1.onmessage = () => waiting.shift()();
    record.turn = () =>
      new Promise((done) => {
        waiting.push(done);
        send.call(channel.port2, null);
      });
  }
  // Where the host has no `setImmediate` — Chrome — core's scheduler goes on
  // in a message to a `MessagePort`, so the messages the page posted and
  // that were not yet delivered are counted, for `settle`: a post that did
  // not throw on a port of a channel the page made adds one, and the other
  // port takes one away when the host delivers a message, or its
  // `messageerror`, to it — an event a script dispatched is not a delivery.
  // The count holds only while those ports stay in this page, so a post that
  // transfers one — to a worker, a frame, another port, `structuredClone` —
  // is an error of the page at once, told to the page that made the port in
  // whichever frame the post runs; and so is a message that arrives with
  // nothing counted, which only a transferred port could send.
  const ports = { pending: 0 };
  record.ports = ports;
  if (typeof process !== "object") {
    const counted = Symbol.for("beni: a MessagePort the page driver counts");
    const unsure = (what) => `Error: ${what}, so the driver cannot tell when the page has settled`;
    const delivered = (event) => {
      if (!event.isTrusted) return;
      if (ports.pending === 0) {
        record.errors.push(unsure("a MessagePort message arrived that the driver did not count as posted"));
        return;
      }
      ports.pending -= 1;
    };
    const transfers = (options) => {
      const list = Array.isArray(options) ? options : options !== null && typeof options === "object" && Array.isArray(options.transfer) ? options.transfer : [];
      for (const item of list) {
        if (item !== null && typeof item === "object" && item[counted] !== undefined) {
          item[counted].errors.push(unsure("the page transferred a MessagePort whose messages the driver counts"));
        }
      }
    };
    const Channel = globalThis.MessageChannel;
    globalThis.MessageChannel = class MessageChannel extends Channel {
      constructor() {
        super();
        for (const port of [this.port1, this.port2]) {
          Object.defineProperty(port, counted, { value: record });
          port.addEventListener("message", delivered);
          port.addEventListener("messageerror", delivered);
        }
      }
    };
    const post = MessagePort.prototype.postMessage;
    MessagePort.prototype.postMessage = function (message, ...rest) {
      for (const options of rest) transfers(options);
      const sent = post.call(this, message, ...rest);
      if (this[counted] !== undefined) this[counted].ports.pending += 1;
      return sent;
    };
    // The other ways a post can transfer a port: a worker's, a window's (this
    // page's, or a frame's, whose own prelude wraps it), and a clone's.
    for (const [target, name] of [[globalThis.Worker?.prototype, "postMessage"], [globalThis, "postMessage"], [globalThis, "structuredClone"]]) {
      const original = target?.[name];
      if (typeof original !== "function") continue;
      target[name] = function (message, ...rest) {
        for (const options of rest) transfers(options);
        return original.call(this, message, ...rest);
      };
    }
  }
  // The page's `fetch` is scripted: each request is numbered and logged as
  // it is made, and stays pending until a `respond` or `fail` step answers
  // it. The request and the answer are the DOM's own `Request` and
  // `Response`, so header normalisation, `ok`, `text()` and the body's
  // reader are the DOM's. A `data:` URL is the host's, as before: settle
  // waits for its answer and for each read of its body.
  const hostFetch = globalThis.fetch;
  const requests = [];
  record.requests = requests;
  globalThis.fetch = (input, init = undefined) => {
    let request;
    try {
      request = new Request(input, init);
    } catch (error) {
      // The host's `fetch` rejects what `new Request` throws.
      return Promise.reject(error);
    }
    if (request.url.startsWith("data:")) {
      const promise = hostFetch.call(globalThis, input, init);
      record.gpu.pending += 1;
      const done = () => { record.gpu.pending -= 1; };
      // Register before the page's reaction: it must see counted body
      // methods even when it reads the response immediately. Return the
      // original fetch promise, and preserve its result or rejection.
      promise.then((response) => {
        try {
          for (const method of ["arrayBuffer", "blob", "bytes", "formData", "json", "text"]) count(response, method);
          // A tracked `Http` request reads the body chunk by chunk, with the
          // reader of `response.body` (#3503): each `read()` is the host's
          // too, answered in real time.
          const stream = response.body;
          if (stream !== null && typeof stream.getReader === "function") {
            const getReader = stream.getReader;
            stream.getReader = function (...args) {
              const reader = getReader.apply(this, args);
              count(reader, "read");
              return reader;
            };
          }
        } finally {
          done();
        }
      }, done);
      return promise;
    }
    const entry = { n: requests.length + 1, request, signal: init?.signal ?? null, settled: false, resolve: null, reject: null };
    requests.push(entry);
    const headers = {};
    for (const [name, value] of request.headers) headers[name.toLowerCase()] = value.replace(/boundary=\S+/, "boundary=…");
    const sorted = {};
    for (const name of Object.keys(headers).sort()) sorted[name] = headers[name];
    const body = init?.body;
    const field = ([name, value]) => [name, typeof value === "string" ? value : { filename: value.name, type: value.type, size: value.size }];
    const shown = body === undefined || body === null ? "" : body instanceof ArrayBuffer ? ` (${body.byteLength} bytes)` : ` ${JSON.stringify(body instanceof FormData ? [...body.entries()].map(field) : String(body))}`;
    const where = new URL(request.url);
    const path = where.origin === location.origin ? where.pathname + where.search + where.hash : where.href;
    const credentials = request.credentials === "same-origin" ? "" : ` credentials:${request.credentials}`;
    // The Fetch standard upper-cases only the six methods it names (Chrome
    // does), happy-dom every one: the log normalises as the standard says.
    const asked = init?.method ?? request.method;
    const method = ["DELETE", "GET", "HEAD", "OPTIONS", "POST", "PUT"].includes(asked.toUpperCase()) ? asked.toUpperCase() : asked;
    record.log.push(`(fetch ${entry.n}: ${method} ${path} ${JSON.stringify(sorted)}${shown}${credentials})`);
    // The bytes that a server would receive, read from the DOM's own
    // encoding of the body: a buffer's, and each part's that is a file. The
    // reads are the driver's, and the step's snapshot waits for them; their
    // entry's place in the log is taken now, so no read's timing shows.
    const files = body instanceof FormData && [...body.values()].some((value) => typeof value !== "string");
    if (body instanceof ArrayBuffer || files) {
      const list = (buffer) => JSON.stringify([...new Uint8Array(buffer)]);
      const carried = request.clone();
      const read = async () => {
        if (!files) return [`(fetch ${entry.n} carries ${list(await carried.arrayBuffer())})`];
        const lines = [];
        for (const [name, value] of (await carried.formData()).entries()) {
          if (typeof value !== "string") lines.push(`(fetch ${entry.n} carries ${JSON.stringify(name)} ${JSON.stringify(value.name)} ${value.type} ${list(await value.arrayBuffer())})`);
        }
        return lines;
      };
      const log = record.log;
      const place = log.push("") - 1;
      record.gpu.pending += 1;
      read().then((lines) => { log[place] = lines.join("\n"); }, (error) => { log[place] = `(fetch ${entry.n} carries a body that cannot be read)`; record.errors.push(String(error)); }).finally(() => { record.gpu.pending -= 1; });
    }
    return new Promise((resolve, reject) => {
      entry.resolve = (response) => {
        entry.settled = true;
        resolve(response);
      };
      entry.reject = (error) => {
        entry.settled = true;
        reject(error);
      };
      const signal = entry.signal;
      if (signal === null) return;
      const aborted = () => {
        if (entry.settled) return;
        record.log.push(`(fetch ${entry.n} aborted: ${signal.reason?.name})`);
        entry.aborted = true;
        entry.reject(signal.reason);
      };
      if (signal.aborted) aborted();
      else signal.addEventListener("abort", aborted, { once: true });
    });
  };
  // The page's Fullscreen API is scripted (docs/design/boundary.md §9.8.6),
  // in both DOMs: happy-dom has none, and headless Chrome refuses every
  // request, as a page's click is untrusted. A `fullscreen` step sets how
  // the host answers the next requests — `allow` (the default), `refuse`
  // (the standard's `TypeError`), `unsupported` (`fullscreenEnabled` is
  // false) or `inactive` (no user activation) — or, with `escape`, leaves
  // full screen as the user's Escape key does. Each change is logged
  // `(fullscreen: #<id>)` or `(fullscreen: none)`, and fires
  // `fullscreenchange` at the element, bubbling, before the promise
  // settles.
  const screen = { mode: "allow", element: null };
  record.screen = screen;
  const fullscreenTo = (element) => {
    const before = screen.element;
    screen.element = element;
    record.log.push(`(fullscreen: ${element === null ? "none" : `#${element.id}`})`);
    const at = element ?? before;
    (at.isConnected ? at : document).dispatchEvent(new Event("fullscreenchange", { bubbles: true, composed: true }));
  };
  screen.leave = () => fullscreenTo(null);
  // On the page's `document` itself: happy-dom's is no instance of its
  // `Document`.
  Object.defineProperty(document, "fullscreenEnabled", { configurable: true, get: () => screen.mode !== "unsupported" });
  Object.defineProperty(document, "fullscreenElement", { configurable: true, get: () => screen.element });
  Object.defineProperty(globalThis.navigator, "userActivation", { configurable: true, value: { get isActive() { return screen.mode !== "inactive"; }, hasBeenActive: true } });
  Element.prototype.requestFullscreen = function () {
    if (screen.mode === "refuse" || screen.mode === "unsupported" || screen.mode === "inactive") {
      record.log.push(`(fullscreen refused: #${this.id})`);
      return Promise.reject(new TypeError("Permissions check failed"));
    }
    if (screen.element !== this) fullscreenTo(this);
    return Promise.resolve(undefined);
  };
  document.exitFullscreen = function () {
    if (screen.element === null) return Promise.reject(new TypeError("Not in fullscreen"));
    fullscreenTo(null);
    return Promise.resolve(undefined);
  };
  // The page's `WebSocket` is scripted too (docs/design/boundary.md §9.11
  // (l)): each socket is numbered and logged as it is made, and stays
  // connecting until a `socket <n> open` or `socket <n> fail` step answers
  // it. What the page sends and closes is logged; what the server sends is
  // a step. The constructor and `send` and `close` check their arguments as
  // the standard says, so a platform that hands the host something it
  // refuses meets the host's own exception.
  const sockets = [];
  record.sockets = sockets;
  record.blockSocket = false;
  const socketPath = (href) => {
    const where = new URL(href);
    return where.host === location.host ? where.pathname + where.search : href;
  };
  const tokenPattern = /^[!#$%&'*+.^_`|~0-9A-Za-z-]+$/;
  class ScriptedSocket extends EventTarget {
    static CONNECTING = 0;
    static OPEN = 1;
    static CLOSING = 2;
    static CLOSED = 3;
    constructor(url, protocols = []) {
      super();
      let target;
      try {
        target = new URL(url, document.baseURI);
      } catch (error) {
        if (!(error instanceof TypeError)) throw error;
        throw new DOMException(`The URL '${url}' is invalid.`, "SyntaxError");
      }
      if (target.protocol === "http:") target.protocol = "ws:";
      if (target.protocol === "https:") target.protocol = "wss:";
      if (target.protocol !== "ws:" && target.protocol !== "wss:") throw new DOMException(`The URL's scheme must be either 'http', 'https', 'ws', or 'wss'.`, "SyntaxError");
      if (target.href.includes("#")) throw new DOMException("The URL contains a fragment identifier.", "SyntaxError");
      const list = typeof protocols === "string" ? [protocols] : [...protocols];
      for (const [i, p] of list.entries()) {
        if (!tokenPattern.test(p) || list.indexOf(p) !== i) throw new DOMException(`The subprotocol '${p}' is invalid.`, "SyntaxError");
      }
      if (record.blockSocket) {
        record.blockSocket = false;
        record.log.push(`(socket blocked: ${socketPath(target.href)})`);
        throw new DOMException("The operation is insecure.", "SecurityError");
      }
      this.url = target.href;
      this.readyState = 0;
      this.protocol = "";
      this.extensions = "";
      this.bufferedAmount = 0;
      this.binaryType = "blob";
      this.n = sockets.length + 1;
      this.offered = list;
      sockets.push(this);
      record.log.push(`(socket ${this.n}: ${socketPath(this.url)}${list.length === 0 ? "" : ` ${JSON.stringify(list)}`})`);
    }
    send(data) {
      if (this.readyState === 0) throw new DOMException("Still in CONNECTING state.", "InvalidStateError");
      const text = String(data);
      if (this.readyState !== 1) {
        // The standard drops it, and counts it as buffered.
        this.bufferedAmount += new TextEncoder().encode(text).length;
        record.log.push(`(socket ${this.n} dropped: ${JSON.stringify(text)})`);
        return;
      }
      record.log.push(`(socket ${this.n} sent: ${JSON.stringify(text)})`);
    }
    close(code = undefined, reason = undefined) {
      if (code !== undefined && code !== 1000 && !(code >= 3000 && code <= 4999)) {
        throw new DOMException(`The code must be either 1000, or between 3000 and 4999. ${code} is neither.`, "InvalidAccessError");
      }
      if (reason !== undefined && new TextEncoder().encode(reason).length > 123) {
        throw new DOMException("The message must not be greater than 123 bytes.", "SyntaxError");
      }
      if (this.readyState >= 2) return;
      record.log.push(`(socket ${this.n} close${code === undefined ? "" : `: ${code} ${JSON.stringify(reason ?? "")}`})`);
      if (this.readyState === 0) {
        // Closing a socket that is still connecting fails the connection:
        // `error`, then `close` with 1006, as a task of the host's would.
        this.readyState = 2;
        queueMicrotask(() => this.ended(1006, "", false));
        return;
      }
      this.readyState = 2;
    }
    ended(code, reason, clean) {
      this.readyState = 3;
      if (!clean) this.dispatchEvent(new Event("error"));
      const event = new Event("close");
      Object.defineProperties(event, { code: { value: code }, reason: { value: reason }, wasClean: { value: clean } });
      this.dispatchEvent(event);
    }
  }
  // With `--server`, the page's sockets are the host's own, connected to
  // the server the page was opened from (docs/design/boundary.md §9.11
  // (l), the page and the server together): each is still numbered and
  // logged. What the host's socket does — `open`, `message`, `error`,
  // `close` — is held, in the order it happened, and reaches the page only
  // in a `socket <n> wait` step, so what a step shows depends on the
  // script and never on when the server answered. The page sees the
  // socket's state and `protocol` as of the last event it was given. Its
  // `bufferedAmount` is the host's at the time the page reads it, so a
  // golden must not show it (#632).
  if (globalThis.__beniHostSocket !== undefined) {
    const Host = globalThis.__beniHostSocket;
    class RealSocket extends EventTarget {
      static CONNECTING = 0;
      static OPEN = 1;
      static CLOSING = 2;
      static CLOSED = 3;
      constructor(url, protocols = []) {
        super();
        this.host = new Host(url, protocols);
        this.n = sockets.length + 1;
        this.readyState = 0;
        this.held = [];
        // Whether the host has answered the handshake, for `--wait-handshakes`.
        this.answered = false;
        // What the page was given: the open, the messages, the close.
        this.opened = false;
        this.received = 0;
        this.ended = false;
        this.dropped = 0;
        this.chosen = "";
        sockets.push(this);
        const list = typeof protocols === "string" ? [protocols] : [...protocols];
        record.log.push(`(socket ${this.n}: ${socketPath(this.url)}${list.length === 0 ? "" : ` ${JSON.stringify(list)}`})`);
        for (const type of ["open", "message", "error", "close"]) {
          this.host.addEventListener(type, (event) => {
            this.answered = true;
            this.held.push({ type, data: event.data, code: event.code, reason: event.reason, clean: event.wasClean, protocol: this.host.protocol });
          });
        }
      }
      get url() {
        return this.host.url;
      }
      get protocol() {
        return this.chosen;
      }
      get extensions() {
        return this.host.extensions;
      }
      get binaryType() {
        return this.host.binaryType;
      }
      set binaryType(type) {
        this.host.binaryType = type;
      }
      get bufferedAmount() {
        return this.host.bufferedAmount + this.dropped;
      }
      // Give the page the next event the host's socket had.
      deliver() {
        const held = this.held.shift();
        const event = new Event(held.type);
        if (held.type === "open") {
          this.readyState = 1;
          this.opened = true;
          this.chosen = held.protocol;
        } else if (held.type === "message") {
          this.received += 1;
          Object.defineProperty(event, "data", { value: held.data });
        } else if (held.type === "error") {
          // The standard closes the socket, then fires `error` and `close`.
          this.readyState = 3;
        } else if (held.type === "close") {
          this.readyState = 3;
          this.ended = true;
          Object.defineProperties(event, { code: { value: held.code }, reason: { value: held.reason }, wasClean: { value: held.clean } });
        }
        this.dispatchEvent(event);
      }
      // As the page sees the socket: a message it sends while it is open
      // is logged as sent, whether or not the host's socket has closed
      // under it, which the page learns only from a later event. The host
      // drops what it can no longer send, as the standard does.
      send(data) {
        if (this.readyState === 0) throw new DOMException("Still in CONNECTING state.", "InvalidStateError");
        const text = String(data);
        if (this.readyState === 1) record.log.push(`(socket ${this.n} sent: ${JSON.stringify(text)})`);
        if (this.readyState === 1 && this.host.readyState === 1) this.host.send(data);
        else this.dropped += new TextEncoder().encode(text).length;
      }
      close(code = undefined, reason = undefined) {
        if (code === undefined) this.host.close();
        else this.host.close(code, reason);
        if (this.readyState >= 2) return;
        record.log.push(`(socket ${this.n} close${code === undefined ? "" : `: ${code} ${JSON.stringify(reason ?? "")}`})`);
        this.readyState = 2;
      }
    }
    globalThis.WebSocket = RealSocket;
  } else globalThis.WebSocket = ScriptedSocket;
  // The page's entropy is a fixed sequence (an LCG from 1), so a program
  // that seeds `Random` from `crypto.getRandomValues` is deterministic.
  let entropy = 1;
  Object.defineProperty(globalThis.crypto, "getRandomValues", {
    configurable: true,
    value: (array) => {
      for (let i = 0; i < array.length; i++) {
        entropy = (Math.imul(entropy, 1664525) + 1013904223) >>> 0;
        array[i] = entropy;
      }
      return array;
    },
  });
  // The page never leaves its document: a navigation to another one is
  // stopped and logged. Chrome says which navigations those are, in the
  // Navigation API's `navigate` event, heard here before the program can
  // listen. happy-dom has no such event, and every navigation through
  // `location` writes `href` or calls `reload`, so those two stop one,
  // deciding as HTML does: the same address with a fragment stays in the
  // document. An address that does not parse, and a `javascript:` one, are
  // happy-dom's as before. Its classes are shared by every page of one
  // process, so they are changed once and log to the current page's record.
  const leave = (url) => {
    const where = new URL(url);
    const to = where.origin === location.origin ? where.pathname + where.search + where.hash : where.href;
    globalThis.__beniHarness.log.push(`(the host leaves the page for ${JSON.stringify(to)})`);
  };
  const place = Object.getPrototypeOf(location);
  // The only navigation to another document Chrome does not let a page
  // cancel is a traversal, and the history holds no other document
  // (`chromePage`).
  if (globalThis.navigation !== undefined) {
    navigation.addEventListener("navigate", (event) => {
      if (event.destination.sameDocument || !event.cancelable) return;
      event.preventDefault();
      leave(event.destination.url);
    });
  } else if (!Object.hasOwn(place, "__beniLeave")) {
    const href = Object.getOwnPropertyDescriptor(place, "href");
    const bare = (url) => url.href.split("#")[0];
    Object.defineProperty(place, "__beniLeave", { value: leave });
    Object.defineProperty(place, "href", {
      ...href,
      set(url) {
        const to = URL.canParse(url, this.href) ? new URL(url, this.href) : null;
        const leaves = to !== null && to.protocol !== "javascript:" && !(to.href.includes("#") && bare(to) === bare(new URL(this.href)));
        if (leaves) this.__beniLeave(to.href);
        else href.set.call(this, url);
      },
    });
    place.reload = function () {
      this.__beniLeave(this.href);
    };
  }
  const show = (value) => {
    if (typeof value === "string") return value;
    try {
      return typeof value === "object" && value !== null ? JSON.stringify(value) : String(value);
    } catch {
      return String(value);
    }
  };
  for (const level of ["log", "info", "warn", "error", "debug"]) {
    console[level] = (...args) => record.log.push(`console.${level}: ${args.map(show).join(" ")}`);
  }
  const describe = (error) => {
    if (error !== null && typeof error === "object" && "message" in error) {
      const frame = String(error.stack ?? "")
        .split("\n")
        .find((line) => /^\s+at /.test(line));
      return `${error.name}: ${error.message}${frame ? `\n${frame.trim()}` : ""}`;
    }
    return `a thrown ${typeof error}: ${show(error)}`;
  };
  record.describe = describe;
  // Trusted events. Chrome says which events it dispatched itself in
  // `isTrusted`; happy-dom has no `isTrusted` at all, so here it is read
  // from a set: the `press` step's events are in it, and so is every focus
  // event fired while a `focus()` or `blur()` call runs, which Chrome
  // dispatches as its own (trusted) whoever called the method. Every other
  // event — `dispatchEvent`'s, the other steps' — is untrusted, in both.
  // happy-dom's classes are shared by every page of one process, so the
  // emulation is installed once and found again by the next page.
  if (Event.prototype.__beniTrust !== undefined) {
    record.trust = Event.prototype.__beniTrust;
  } else if (new Event("beni").isTrusted === undefined) {
    const trusted = new WeakSet();
    const focusing = new Set(["focus", "blur", "focusin", "focusout"]);
    let inside = 0;
    record.trust = (event) => {
      trusted.add(event);
      return event;
    };
    Object.defineProperty(Event.prototype, "__beniTrust", { value: record.trust });
    Object.defineProperty(Event.prototype, "isTrusted", {
      configurable: true,
      get() {
        return trusted.has(this) || (inside !== 0 && focusing.has(this.type));
      },
    });
    for (const name of ["focus", "blur"]) {
      const method = HTMLElement.prototype[name];
      HTMLElement.prototype[name] = function (...args) {
        inside += 1;
        try {
          return method.apply(this, args);
        } finally {
          inside -= 1;
        }
      };
    }
  } else {
    record.trust = null;
  }
  // Boxes. happy-dom lays nothing out and puts every box at 0, so under it
  // a reader of a box that subtracts the wrong element's box, or none,
  // reads what a correct one reads (`Html.localX`, issue #558). So under
  // happy-dom an element gets the box Chrome gives it on a page that is
  // not scrolled when an allow list leaves nothing else that can move or
  // size its box:
  // - the document has no style sheet, and no `style` or `link` element;
  // - the element is a `div` or a `span`, which have no default margin,
  //   border or padding. Its inline style sets `position: absolute` or
  //   `fixed`, `left` and `top` as `Npx` or `0`, and `width` and `height`
  //   as `Npx` or `0` that is not negative;
  // - each ancestor is an `html`, `body`, `main`, `div` or `span`, whose
  //   children Chrome renders;
  // - the element and each ancestor are HTML elements with no `hidden` or
  //   `popover` attribute. Their inline style names no property but
  //   `position`, `left`, `top`, `width`, `height` and `touch-action`, and
  //   names each one once;
  // - the element is in the document, not in a shadow tree.
  // happy-dom keeps a declaration only for a property that it knows, so a
  // `-webkit-` alias or an unknown name leaves no trace in `element.style`.
  // The names therefore come from the `style` attribute's text, which
  // happy-dom keeps as written until a write through `element.style`
  // writes it again. Every such write reads `element.style` first: its
  // getter marks the element when the text names a property outside the
  // list, and `setProperty` marks it when its name is outside the list. A
  // marked element is never placed. The marks see the two writes that the
  // runtimes make, the `style` attribute and `setProperty`, and not
  // `cssText`, a style property's assignment (`style.left = …`),
  // `attachShadow` or `element.animate`: a runtime that starts to use one
  // of those must add it here.
  // The box is from the containing block: the viewport for `fixed`; for
  // `absolute`, the box of the nearest ancestor whose inline `position` is
  // not `static`, which the list must allow too, or the page's origin when
  // there is none. Every other element keeps happy-dom's box at 0. The list
  // reads no computed style: happy-dom computes CSS in part only, so a
  // computed value can differ from Chrome's. Installed once, as above.
  if (globalThis.happyDOM !== undefined && !Object.hasOwn(Element.prototype, "__beniBox")) {
    const own = Element.prototype.getBoundingClientRect;
    const html = "http://www.w3.org/1999/xhtml";
    const allowed = new Set(["position", "left", "top", "width", "height", "touch-action"]);
    const tags = new Set(["html", "body", "main", "div", "span"]);
    // A name is tested as it is written. Chrome applies `LEFT` or `Left`,
    // and happy-dom drops them, so another case is outside the list.
    const names = (text) =>
      text
        .split(";")
        .map((d) => (d.includes(":") ? d.slice(0, d.indexOf(":")) : d).trim())
        .filter((name) => name !== "");
    const listed = (text) => {
      const all = names(text);
      return all.every((name) => allowed.has(name)) && new Set(all).size === all.length;
    };
    // The marks. `element.style` is a proxy of happy-dom's, and the `this`
    // of `setProperty` is the declaration behind it, which `__beniSelf`
    // returns: `owner` maps each declaration to its element.
    const marked = new WeakSet();
    const owner = new WeakMap();
    const declaration = CSSStyleDeclaration.prototype;
    Object.defineProperty(declaration, "__beniSelf", {
      value() {
        return this;
      },
    });
    let holder = Object.getPrototypeOf(document.createElement("div"));
    while (!Object.hasOwn(holder, "style")) holder = Object.getPrototypeOf(holder);
    const style = Object.getOwnPropertyDescriptor(holder, "style");
    Object.defineProperty(holder, "style", {
      ...style,
      get() {
        const text = this.getAttribute("style");
        if (text !== null && !listed(text)) marked.add(this);
        const d = style.get.call(this);
        owner.set(d.__beniSelf(), this);
        return d;
      },
    });
    const setProperty = declaration.setProperty;
    declaration.setProperty = function (name, value, priority) {
      const element = owner.get(this);
      if (element !== undefined && !allowed.has(String(name))) marked.add(element);
      return setProperty.call(this, name, value, priority);
    };
    const pixels = (text) => {
      if (text === "0") return 0;
      const match = /^(-?[0-9]+(?:\.[0-9]+)?)px$/.exec(text);
      return match === null ? null : Number(match[1]);
    };
    const size = (text) => {
      const n = pixels(text);
      return n === null || n < 0 ? null : n;
    };
    // An element whose markup and inline style the list allows.
    const plain = (element, kinds) => {
      if (element.namespaceURI !== html || !kinds.has(element.localName)) return false;
      if (element.hasAttribute("hidden") || element.hasAttribute("popover")) return false;
      const text = element.getAttribute("style");
      if (text !== null && !listed(text)) return false;
      return !marked.has(element);
    };
    const boxes = new Set(["div", "span"]);
    const placed = (element) => {
      const style = element.style;
      if (style === undefined || (style.position !== "absolute" && style.position !== "fixed")) return null;
      if (element.getRootNode() !== document || !plain(element, boxes)) return null;
      if (document.styleSheets.length !== 0 || document.adoptedStyleSheets?.length || document.querySelector("style, link") !== null) return null;
      const box = { x: pixels(style.left), y: pixels(style.top), width: size(style.width), height: size(style.height) };
      if (box.x === null || box.y === null || box.width === null || box.height === null) return null;
      let block = null;
      for (let up = element.parentElement; up !== null; up = up.parentElement) {
        if (!plain(up, tags)) return null;
        if (block === null && style.position === "absolute" && up.style.position !== "" && up.style.position !== "static") block = up;
      }
      if (block === null) return box;
      const origin = placed(block);
      if (origin === null) return null;
      box.x += origin.x;
      box.y += origin.y;
      return box;
    };
    Object.defineProperty(Element.prototype, "__beniBox", { value: true });
    Element.prototype.getBoundingClientRect = function () {
      const box = placed(this);
      return box === null ? own.call(this) : new DOMRect(box.x, box.y, box.width, box.height);
    };
  }
  // The delegated pointer events' walk defines `currentTarget` on the event
  // while it calls a handler, and removes it when the walk ends
  // (`boundary.md` §9.8.20 (d)). A listener on the window, after every
  // listener of the page, records an error for an event whose walk left
  // it: an own `currentTarget`, or one that is not the window.
  for (const name of ["pointerdown", "pointermove", "pointerup", "pointercancel", "contextmenu"]) {
    globalThis.addEventListener(name, (event) => {
      if (Object.hasOwn(event, "currentTarget") || event.currentTarget !== document.defaultView) {
        record.errors.push(`a \`${name}\` reached the window with \`currentTarget\` defined by the walk`);
      }
    });
  }
  globalThis.addEventListener("error", (event) => record.errors.push(describe(event.error ?? event.message)));
  globalThis.addEventListener("unhandledrejection", (event) => record.errors.push(describe(event.reason)));
  // What the page's frames post to it, in the order it came, and the frames
  // that have loaded, for the `posted` step. A post of the page itself or
  // of a worker is not a frame's. `load` does not bubble, so the document
  // hears a frame's in its capture phase.
  record.posted = [];
  record.framesLoaded = new WeakSet();
  globalThis.addEventListener("message", (event) => {
    if (event.source !== null && event.source !== globalThis) record.posted.push({ source: event.source, data: event.data });
  });
  document.addEventListener(
    "load",
    (event) => {
      if (event.target?.localName === "iframe") record.framesLoaded.add(event.target);
    },
    true,
  );
  // Every listener the page adds to the window or the document from here
  // on, and has not removed, by target: a registration is its type, its
  // listener and its capture flag, as the DOM's own, so adding one twice
  // is one and removing it ends it; a `once` listener ends when it fires,
  // and one with a `signal` when the signal aborts. Only counted: each
  // call goes on to the DOM's own method unchanged.
  const listening = { window: new Map(), document: new Map() };
  record.listening = listening;
  const capture = (options) => (typeof options === "boolean" ? options : Boolean(options?.capture));
  for (const [name, target] of [["window", globalThis], ["document", document]]) {
    const live = listening[name];
    const add = target.addEventListener.bind(target);
    const remove = target.removeEventListener.bind(target);
    const keyOf = (type, listener, options) => `${type}\u0000${capture(options)}`;
    const ends = (type, listener, options) => {
      const ofKey = live.get(keyOf(type, listener, options));
      if (ofKey !== undefined) ofKey.delete(listener);
    };
    target.addEventListener = (type, listener, options) => {
      add(type, listener, options);
      if (listener === null || listener === undefined || options?.signal?.aborted) return;
      const key = keyOf(type, listener, options);
      if (!live.has(key)) live.set(key, new Set());
      if (live.get(key).has(listener)) return;
      live.get(key).add(listener);
      const end = () => ends(type, listener, options);
      if (typeof options === "object" && options?.once) add(type, end, { once: true, capture: capture(options) });
      if (typeof options === "object" && options?.signal) options.signal.addEventListener("abort", end, { once: true });
    };
    target.removeEventListener = (type, listener, options) => {
      remove(type, listener, options);
      ends(type, listener, options);
    };
  }
}

// Import the program's entry file; an exception while its modules evaluate
// is recorded like any other uncaught one.
async function load({ url, runtime }) {
  const record = globalThis.__beniHarness;
  try {
    record.entry = await import(url);
  } catch (error) {
    // A page's module script that throws while it evaluates is reported
    // to the window's `error` listeners; so is this, which is also how the
    // prelude records it.
    dispatchEvent(new ErrorEvent("error", { error, message: error instanceof Error ? error.message : String(error) }));
    return;
  }
  // The same module instance the program's entry file imported, for the
  // `flush` step; an entry file that imports no `run` has none.
  try {
    record.runtime = runtime === null ? null : await import(new URL(runtime, url).href);
  } catch {
    record.runtime = null;
  }
}

// Run one step. Returns null, or why the step could not run — or, for
// `advance`, a promise of one.
function step(s) {
  // One action and one observable completion, guarded by a real deadline.
  // Native workers are outside the scheduler tracked by settle(), so the
  // wait must end at the completion the step is about. Under `throws` that
  // is the throw alone: the text can show a task before the throw comes —
  // a worker's message, then its `Defect` frame in a task of its own — and
  // settle() does not wait for the second (#3206, #2646).
  if (s.command === "click-wait") {
    const clicked = step({ ...s, command: "click" });
    if (clicked !== null) return clicked;
    const realNow = globalThis.__beniHarness.clock.realNow;
    const now = realNow();
    return new Promise((resolve) => {
      const poll = () => {
        if (globalThis.__beniHarness.errors.length !== 0) return resolve(null);
        const target = document.querySelector(s.target);
        if (!s.throws && target !== null && target.textContent === s.text) return resolve(null);
        if (realNow() - now >= 5000) return resolve(`click-wait: ${s.target} did not become ${JSON.stringify(s.text)}`);
        globalThis.__beniHarness.clock.real(poll, 5);
      };
      poll();
    });
  }

  // An `early` step acts on a prerendered page before its program loads; a
  // page with no prerendered unit has nothing to act on.
  if (s.early && document.querySelector("[data-beni]") === null) return null;
  // Fire every timer due by `target`, earliest first (by when it was set,
  // among timers due at once), with the clock at its time, and let the
  // page settle after each, so the work a timer resumed runs — and may set
  // the next timer — before the next one fires. Then the clock is at
  // `target`. Resolves to false, with the clock at that timer, when the page
  // did not settle after one (`settle`), since the step has failed.
  const advanceTo = async (target, tasks) => {
    const clock = globalThis.__beniHarness.clock;
    for (;;) {
      let t = null;
      for (const c of clock.timers) {
        if (c.due <= target && (t === null || c.due < t.due || (c.due === t.due && c.id < t.id))) t = c;
      }
      if (t === null) break;
      clock.timers = clock.timers.filter((c) => c !== t);
      clock.now = t.due;
      if (t.every !== undefined) clock.timers.push({ ...t, due: t.due + (t.every > 0 ? t.every : 1) });
      // A timer's callback runs as a task of its own: what it throws is
      // reported to the window's `error` listeners, as a host reports it,
      // and the clock goes on.
      try {
        t.fn(...t.args);
      } catch (error) {
        dispatchEvent(new ErrorEvent("error", { error, message: error instanceof Error ? error.message : String(error) }));
      }
      if (tasks) globalThis.__beniHarness.log.push("(the timer's task ended)");
      if (!(await settle())) return false;
    }
    clock.now = target;
    return true;
  };
  if (s.command === "advance") {
    return advanceTo(globalThis.__beniHarness.clock.now + s.ms, s.tasks).then(() => null);
  }
  if (s.command === "frame") {
    // `count` frames, each `ms` after the one before: the clock moves on as
    // `advance` moves it, then the frame is drawn — the callbacks asked for
    // before it began run in one task, in the order they were asked for,
    // each handed the frame's time; one asked for while they run is the
    // next frame's. Each frame is logged with its time and the number of
    // callbacks it ran, and the page settles after it, as after a timer.
    const clock = globalThis.__beniHarness.clock;
    return (async () => {
      for (let n = 0; n < s.count; n++) {
        if (!(await advanceTo(clock.now + s.ms, false))) return null;
        clock.drawing = clock.frames;
        clock.frames = [];
        const ran = clock.drawing.length;
        globalThis.__beniHarness.log.push(`(frame at ${clock.now} ms: ${ran} callback${ran === 1 ? "" : "s"})`);
        for (const f of clock.drawing) {
          if (f.cancelled) continue;
          // What a callback throws is reported as a timer's is, and the
          // frame's other callbacks still run, as the host's do.
          try {
            f.fn(clock.now);
          } catch (error) {
            dispatchEvent(new ErrorEvent("error", { error, message: error instanceof Error ? error.message : String(error) }));
          }
        }
        clock.drawing = [];
        if (s.tasks) globalThis.__beniHarness.log.push("(the frame's task ended)");
        if (!(await settle())) return null;
      }
      return null;
    })();
  }
  if (s.command === "frames") {
    globalThis.__beniHarness.log.push(`(frames: ${globalThis.__beniHarness.clock.frames.length})`);
    return null;
  }
  if (s.command === "url") {
    history.replaceState(null, "", s.text);
    return null;
  }
  if (s.command === "title") {
    globalThis.__beniHarness.log.push(`(title: ${JSON.stringify(document.title)})`);
    return null;
  }
  // The page's unmount (`boundary.md` §9.4.5, amended 2026-10-17): the
  // entry file's `stop` export, called once.
  if (s.command === "stop") {
    const stop = globalThis.__beniHarness.entry?.stop;
    if (typeof stop !== "function") return "the entry file exports no `stop`";
    // A disposer that throws ends `stop` with its exception, which the
    // runtime does not catch (CLAUDE.md rule 9): the transcript shows it.
    // Only an `Error` is a thrown exception the page can name; anything
    // else is re-thrown.
    try {
      stop();
    } catch (e) {
      if (!(e instanceof Error)) throw e;
      globalThis.__beniHarness.log.push(`(stop threw: ${e.message})`);
      return null;
    }
    globalThis.__beniHarness.log.push("(stopped)");
    return null;
  }
  if (s.command === "location") {
    globalThis.__beniHarness.log.push(`(location: ${location.pathname}${location.search}${location.hash})`);
    return null;
  }
  if (s.command === "back" || s.command === "forward") {
    // A traversal fires its `popstate` later in Chrome and at once in
    // happy-dom: wait for it either way, a few real turns at most.
    const clock = globalThis.__beniHarness.clock;
    let heard = false;
    const hear = () => {
      heard = true;
    };
    addEventListener("popstate", hear, { once: true });
    if (s.command === "back") history.back();
    else history.forward();
    return new Promise((done) => {
      let turns = 0;
      const wait = () => {
        if (heard) return void done(null);
        if (++turns > 100) {
          removeEventListener("popstate", hear);
          return void done(`\`${s.command}\` fired no \`popstate\`: there is no entry to go to`);
        }
        clock.real(wait, 1);
      };
      wait();
    });
  }
  if (s.command === "respond" || s.command === "fail") {
    const entry = globalThis.__beniHarness.requests[s.n - 1];
    if (entry === undefined) return `the page made no request ${s.n}`;
    if (entry.aborted) {
      globalThis.__beniHarness.log.push(`(fetch ${s.n} was aborted: nothing hears the answer)`);
      return null;
    }
    if (entry.settled) return `request ${s.n} was already answered`;
    if (s.command === "fail") {
      entry.reject(new TypeError("Failed to fetch"));
      return null;
    }
    // A status that carries no body, or an answer to `HEAD`, is given none (a
    // `null` body), as a server sends none.
    const bodyless = [101, 103, 204, 205, 304].includes(s.status) || entry.request.method === "HEAD";
    const answer = (body) => {
      const response = new Response(bodyless ? null : body, { status: s.status, headers: s.headers });
      Object.defineProperty(response, "url", { value: entry.request.url });
      entry.resolve(response);
    };
    if (s.chunks === undefined) {
      // As bytes, which add no `Content-Type` of their own: the answer
      // carries the headers the step names and no others, as a server's.
      answer(new TextEncoder().encode(s.body));
      return null;
    }
    // Each chunk in a task of its own, the page settling between two; an
    // abort while the body streams errors it with the signal's reason, as
    // the host's does.
    let controller = null;
    let ended = false;
    const stream = new ReadableStream({
      start(c) {
        controller = c;
      },
      cancel() {
        ended = true;
      },
    });
    entry.signal?.addEventListener(
      "abort",
      () => {
        if (ended) return;
        ended = true;
        globalThis.__beniHarness.log.push(`(fetch ${entry.n} aborted: ${entry.signal.reason?.name})`);
        controller.error(entry.signal.reason);
      },
      { once: true },
    );
    answer(stream);
    return (async () => {
      const encoder = new TextEncoder();
      for (const chunk of s.chunks) {
        if (!(await settle())) return null;
        if (ended) return null;
        controller.enqueue(encoder.encode(chunk));
      }
      if (!(await settle())) return null;
      // `open`: the body stays unfinished, as a server's that stalls.
      if (!ended && !s.open) {
        ended = true;
        controller.close();
      }
      return null;
    })();
  }
  if (s.command === "socket" && s.action === "wait") {
    // A real socket: give the page what the host's socket did, one event
    // at a time in the order it happened, each in a task of its own as a
    // browser fires it, until the socket has opened, has received `count`
    // messages in all, or has closed. The next event is waited for in real
    // time, 5 s at most. Then the page settles as after any step.
    const harness = globalThis.__beniHarness;
    if (globalThis.__beniHostSocket === undefined) return `\`socket ${s.n} wait\` needs \`--server\`: the socket is scripted`;
    const socket = harness.sockets[s.n - 1];
    if (socket === undefined) return `the page made no socket ${s.n}`;
    const ready = () => (s.until === "open" ? socket.opened : s.until === "closed" ? socket.ended : socket.received >= s.count);
    const what = s.until === undefined ? `receive ${s.count} messages` : s.until === "open" ? "open" : "close";
    return new Promise((done) => {
      let turns = 0;
      const poll = () => {
        if (!ready() && socket.held.length !== 0) {
          socket.deliver();
          return void harness.clock.real(poll, 0);
        }
        if (ready()) return void done(null);
        if (socket.ended) return void done(`socket ${s.n} closed, and did not ${what}`);
        if (++turns > 1000) return void done(`socket ${s.n} did not ${what} within 5 s`);
        harness.clock.real(poll, 5);
      };
      poll();
    });
  }
  if (s.command === "socket") {
    const harness = globalThis.__beniHarness;
    if (globalThis.__beniHostSocket !== undefined) return `with \`--server\`, the page's sockets are the host's: only \`socket <n> wait\` reaches them`;
    if (s.selector === "blocked") {
      harness.blockSocket = true;
      return null;
    }
    const socket = harness.sockets[s.n - 1];
    if (socket === undefined) return `the page made no socket ${s.n}`;
    if (s.action === "open") {
      if (socket.readyState !== 0) return `socket ${s.n} is not connecting`;
      // A host fails the handshake when the server picks a protocol the
      // page did not offer, or none when the page offered some (RFC 6455
      // §4.1, the Fetch standard's "establish a WebSocket connection"), so
      // a script cannot open a socket so.
      const offered = JSON.stringify(socket.offered);
      if (s.text !== undefined && !socket.offered.includes(s.text)) return `socket ${s.n} offered ${offered}, not ${JSON.stringify(s.text)}: a host fails that handshake`;
      if (s.text === undefined && socket.offered.length !== 0) return `socket ${s.n} offered ${offered}: \`open\` names the one the server picked, since a host fails a handshake that picks none`;
      socket.readyState = 1;
      socket.protocol = s.text ?? "";
      socket.dispatchEvent(new Event("open"));
      return null;
    }
    if (s.action === "message" || s.action === "binary") {
      if (socket.readyState === 0 || socket.readyState === 3) return `socket ${s.n} is not open`;
      // The standard drops a message that arrives while the page closes.
      if (socket.readyState === 2) {
        harness.log.push(`(socket ${s.n} is closing: the host drops the message)`);
        return null;
      }
      const data = s.action === "message" ? s.text : socket.binaryType === "arraybuffer" ? new ArrayBuffer(s.bytes) : new Blob([new Uint8Array(s.bytes)]);
      const event = new Event("message");
      Object.defineProperty(event, "data", { value: data });
      socket.dispatchEvent(event);
      return null;
    }
    if (s.action === "buffered") {
      socket.bufferedAmount = s.bytes;
      return null;
    }
    if (socket.readyState === 3) return `socket ${s.n} is closed`;
    if (s.action === "close") socket.ended(s.code, s.text, true);
    else if (s.action === "fail") socket.ended(1006, "", false);
    else {
      // WebKit fails a connection with `error` alone, and no `close`.
      socket.readyState = 3;
      socket.dispatchEvent(new Event("error"));
    }
    return null;
  }
  if (s.command === "sockets") {
    const open = globalThis.__beniHarness.sockets.filter((socket) => socket.readyState < 2).length;
    globalThis.__beniHarness.log.push(`(sockets: ${open})`);
    return null;
  }
  if (s.command === "hash") {
    const oldURL = location.href;
    history.replaceState(null, "", s.text);
    dispatchEvent(new PopStateEvent("popstate", { state: null }));
    dispatchEvent(new HashChangeEvent("hashchange", { oldURL, newURL: location.href }));
    return null;
  }
  // An element the program mounts at, put in the page before it loads.
  if (s.command === "selection") {
    globalThis.__beniHarness.selection = true;
    return null;
  }
  if (s.command === "inject" || s.command === "retag" || s.command === "remove") return editPage(s);
  // A data site's script, its text changed by a host, on any page
  // (docs/design/prerender.md §8.6).
  if (s.command === "retext") {
    const el = document.querySelector(s.selector);
    if (el === null) return `no element matches ${s.selector}`;
    el.textContent = s.text;
    return null;
  }
  if (s.command === "element") {
    const at = document.createElement("div");
    at.id = s.text;
    document.body.append(at);
    return null;
  }
  if (s.command === "fullscreen") {
    const screen = globalThis.__beniHarness.screen;
    if (s.selector !== "escape") screen.mode = s.selector;
    else if (screen.element === null) return "`fullscreen escape`: no element is in full screen";
    else screen.leave();
    return null;
  }
  if (s.command === "store") {
    (s.selector === "local" ? localStorage : sessionStorage).setItem(s.key, s.value);
    return null;
  }
  if (s.command === "storage") {
    const area = s.selector === "local" ? localStorage : sessionStorage;
    const entries = {};
    const keys = [];
    for (let i = 0; i < area.length; i++) keys.push(area.key(i));
    for (const k of keys.sort()) entries[k] = area.getItem(k);
    globalThis.__beniHarness.log.push(`(${s.selector}Storage: ${JSON.stringify(entries)})`);
    return null;
  }
  if (s.command === "timers") {
    globalThis.__beniHarness.log.push(`(timers: ${globalThis.__beniHarness.clock.timers.length})`);
    return null;
  }
  if (s.command === "posted") {
    // Wait in real time, 5 s at most, until every frame of the page that
    // has a `srcdoc` has loaded — happy-dom loads no other frame, and fires
    // no `load` at one — then 100 ms more for what a frame posted as it
    // loaded. Then
    // log each post since the last `posted`, by frame in document order,
    // and in the order it came within one frame.
    const harness = globalThis.__beniHarness;
    return new Promise((done) => {
      let turns = 0;
      const report = () => {
        const frames = [...document.querySelectorAll("iframe")];
        const named = (i) => (i < 0 ? "a frame no longer in the page" : frames[i].id !== "" ? `#${frames[i].id}` : `iframe ${i + 1}`);
        const posts = harness.posted.map((p, k) => ({ ...p, k, at: frames.findIndex((f) => f.contentWindow === p.source) }));
        posts.sort((a, b) => (a.at < 0) - (b.at < 0) || a.at - b.at || a.k - b.k);
        harness.posted = [];
        if (posts.length === 0) harness.log.push("(no frame posted)");
        for (const p of posts) harness.log.push(`(${named(p.at)} posted ${JSON.stringify(p.data)})`);
        done(null);
      };
      const wait = () => {
        const waiting = [...document.querySelectorAll("iframe[srcdoc]")].filter((f) => !harness.framesLoaded.has(f));
        if (waiting.length === 0) return void harness.clock.real(report, 100);
        if (++turns > 1000) return void done(`${waiting.length} of the page's frames with a \`srcdoc\` did not load within 5 s`);
        harness.clock.real(wait, 5);
      };
      wait();
    });
  }
  if (s.command === "listeners") {
    let n = 0;
    for (const [key, set] of globalThis.__beniHarness.listening[s.selector]) {
      if (s.name === undefined || key.split("\u0000")[0] === s.name) n += set.size;
    }
    globalThis.__beniHarness.log.push(`(listeners: ${n})`);
    return null;
  }
  // A `CustomEvent` whose `detail` is the step's JSON, as a host page pushes
  // data to a program (the research adapter's `rr-push`).
  if (s.command === "detail") {
    const on = s.selector === "window" ? globalThis : s.selector === "document" ? document : document.querySelector(s.selector);
    if (on === null) return `no element matches \`${s.selector}\``;
    on.dispatchEvent(new CustomEvent(s.name, { detail: s.detail }));
    return null;
  }
  if (s.command === "event") {
    const on = s.selector === "window" ? globalThis : s.selector === "document" ? document : document.querySelector(s.selector);
    if (on === null) return `no element matches \`${s.selector}\``;
    for (let n = 0; n < s.count; n++) on.dispatchEvent(new Event(s.name));
    return null;
  }
  // The up half of a happy-dom `press`: released on the element the down
  // half pressed, not on what the selector matches now. One the down half's
  // handlers or the settle took off the page fails the step: where a
  // user's release would then land is layout, which happy-dom has none of.
  if (s.command === "press" && s.up) {
    const { target, prevented, at } = globalThis.__beniHarness.pressed;
    if (!target.isConnected) return `\`${s.selector}\` left the page while it was pressed: where the release lands is the layout's to say`;
    const trust = globalThis.__beniHarness.trust;
    target.dispatchEvent(trust(new PointerEvent("pointerup", { ...at, buttons: 0, pointerId: 1, pointerType: "mouse", isPrimary: true })));
    if (!prevented) target.dispatchEvent(trust(new MouseEvent("mouseup", { ...at, buttons: 0, detail: 1 })));
    if (s.right) target.dispatchEvent(trust(new PointerEvent("auxclick", { ...at, buttons: 0, detail: 1, pointerId: 1, pointerType: "mouse", isPrimary: false })));
    else target.dispatchEvent(trust(new MouseEvent("click", { ...at, detail: 1 })));
    return null;
  }
  const target = document.querySelector(s.selector);
  if (target === null) return `no element matches \`${s.selector}\``;
  const init = { bubbles: true, cancelable: true, composed: true };
  switch (s.command) {
    case "click":
      for (let n = 0; n < (s.count ?? 1); n++) {
        // A user's click on a disabled control reaches nothing, and happy-dom
        // delivers none; Chrome delivers a dispatched one to the listeners
        // of the ancestors (a delegated handler), so the step does what the
        // user does.
        if (target.matches(":disabled")) continue;
        // A link nothing prevented would take Chrome off the page (happy-dom
        // follows none): the driver's own listener, added after every
        // listener of the page, stops it and logs that the host would have
        // followed it.
        let followed = null;
        const stop = (event) => {
          if (event.defaultPrevented) return;
          const link = event.composedPath().find((node) => node instanceof HTMLAnchorElement && node.hasAttribute("href"));
          if (link === undefined) return;
          followed = link.getAttribute("href");
          event.preventDefault();
        };
        addEventListener("click", stop);
        const click = new MouseEvent("click", { ...init, button: s.button ?? 0, detail: 1, ...s.modifiers });
        target.dispatchEvent(click);
        removeEventListener("click", stop);
        if (followed !== null) globalThis.__beniHarness.log.push(`(the host follows the link to ${JSON.stringify(followed)})`);
        else if (click.defaultPrevented) globalThis.__beniHarness.log.push("(click's default prevented)");
      }
      if (s.count !== undefined) globalThis.__beniHarness.log.push("(the step's task ended)");
      return null;
    case "flush": {
      const runtime = globalThis.__beniHarness.runtime;
      if (typeof runtime?.flush !== "function") return "the program runtime exports no `flush`";
      for (const selector of [s.selector, ...s.more]) {
        const each = document.querySelector(selector);
        if (each === null) return `no element matches \`${selector}\``;
        each.dispatchEvent(new MouseEvent("click", { ...init, button: 0, detail: 1 }));
        runtime.flush();
        globalThis.__beniHarness.log.push("(flushed)");
      }
      return null;
    }
    case "set":
      if (!("value" in target)) return `\`${s.selector}\` has no \`value\``;
      target.value = s.text;
      return null;
    case "input":
      if (!("value" in target)) return `\`${s.selector}\` has no \`value\``;
      target.value = s.text;
      target.dispatchEvent(new InputEvent("input", { ...init, cancelable: false, inputType: "insertText", data: s.text }));
      return null;
    // One character of a `type` step: what the control shows now, plus it.
    case "type":
      if (!("value" in target)) return `\`${s.selector}\` has no \`value\``;
      target.value += s.text;
      target.dispatchEvent(new InputEvent("input", { ...init, cancelable: false, inputType: "insertText", data: s.text }));
      return null;
    // A caret or a range in a text control, as the user places one.
    case "select":
      if (typeof target.setSelectionRange !== "function") return "the element has no selection";
      target.setSelectionRange(s.start, s.end ?? s.start);
      return null;
    // Editing at the selection, which neither DOM offers as one call: the
    // selected text replaced by the step's, the caret after it, then an
    // input (inputType insertText) as after a user's edit.
    case "insert": {
      if (typeof target.setSelectionRange !== "function" || target.selectionStart === null) return "the element has no selection";
      const from = target.selectionStart;
      const to = target.selectionEnd;
      target.value = target.value.slice(0, from) + s.text + target.value.slice(to);
      target.setSelectionRange(from + s.text.length, from + s.text.length);
      target.dispatchEvent(new InputEvent("input", { ...init, cancelable: false, inputType: "insertText", data: s.text }));
      return null;
    }
    case "key": {
      const key = { ...init, key: s.key, code: s.code, ...s.modifiers };
      if (!target.dispatchEvent(new KeyboardEvent("keydown", key))) globalThis.__beniHarness.log.push("(keydown's default prevented)");
      if (!target.dispatchEvent(new KeyboardEvent("keyup", key))) globalThis.__beniHarness.log.push("(keyup's default prevented)");
      return null;
    }
    case "dblclick":
      target.dispatchEvent(new MouseEvent("dblclick", { ...init, button: 0, detail: 2 }));
      return null;
    // `contextmenu` here is the `MouseEvent` that a browser dispatched
    // before `contextmenu` became a `PointerEvent` (Chrome 92, Firefox 129,
    // Safari 18.2): it has no `pointerId`, `pointerType` or `isPrimary`.
    // The `pointer` step dispatches the `PointerEvent`.
    case "mouse":
      target.dispatchEvent(new MouseEvent(s.name, { ...init, button: 0 }));
      return null;
    // A pointer event at a point of a box: `x` and `y` are CSS pixels from
    // the top-left corner of the `box:` element (by default the element the
    // event is dispatched on), so its `clientX` is that box's left plus `x`.
    // happy-dom has no layout, so there only an element that the prelude's
    // allow list places has a box away from 0 (*Boxes*); Chrome
    // lays out every element. `pointerenter` and
    // `pointerleave` neither bubble nor cancel, and nor does
    // `pointercancel`, as the Pointer Events standard fires them.
    // `contextmenu` is a `PointerEvent` too (Pointer Events level 3,
    // §4.2.12), which bubbles and can be cancelled, as Chrome 153
    // dispatches a user's (`boundary.md` §9.8.20, *As built, 2026-11-24*);
    // the parser makes it not primary. `button` and `buttons`
    // are the step's, 0 and 0 when it names none: a step that another
    // program builds (the fuzzer's) names none.
    case "pointer": {
      const box = s.box === undefined ? target : document.querySelector(s.box);
      if (box === null) return `no element matches \`${s.box}\``;
      const r = box.getBoundingClientRect();
      // A user's mouse move (`trusted`), at the point. Chrome's is the
      // driver's to send, through `Input.dispatchMouseEvent`: this answers
      // where the point is, refuses one where a user's mouse would be over
      // an element outside the target, and arms a listener on the window
      // that tells the driver when Chrome has dispatched the move, which it
      // does at a frame and not when the command returns. happy-dom's is
      // dispatched here, `isTrusted` as the prelude reads it, as Chrome
      // makes it: `pointermove`, then `mousemove`. Neither logs whether a
      // handler prevented its default. Chrome also sends the over, out,
      // enter and leave events of the elements the mouse crosses, and
      // happy-dom does not.
      if (s.trusted) {
        const x = r.left + s.x;
        const y = r.top + s.y;
        const trust = globalThis.__beniHarness.trust;
        if (trust === null) {
          const hit = document.elementFromPoint(x, y);
          if (hit === null || !target.contains(hit)) {
            const name = hit === null ? "nothing" : `<${hit.localName}${hit.id ? `#${hit.id}` : ""}>`;
            return `\`${s.selector}\` cannot be moved over at ${s.x}, ${s.y}: a user's mouse there is over ${name}`;
          }
          globalThis.__beniHarness.moved = new Promise((done) => addEventListener("mousemove", () => done(), { once: true, capture: true }));
          return { move: true, x, y };
        }
        const at = { ...init, clientX: x, clientY: y };
        target.dispatchEvent(trust(new PointerEvent("pointermove", { ...at, pointerId: 1, pointerType: "mouse", isPrimary: true })));
        target.dispatchEvent(trust(new MouseEvent("mousemove", at)));
        return null;
      }
      const bubbles = s.name !== "pointerenter" && s.name !== "pointerleave";
      const cancelable = s.name === "pointerdown" || s.name === "pointermove" || s.name === "pointerup" || s.name === "pointerover" || s.name === "pointerout" || s.name === "contextmenu";
      const event = new PointerEvent(s.name, {
        bubbles,
        cancelable,
        composed: bubbles,
        clientX: r.left + s.x,
        clientY: r.top + s.y,
        button: s.button ?? 0,
        buttons: s.buttons ?? 0,
        pointerId: s.id,
        pointerType: s.type,
        isPrimary: s.primary,
      });
      if (!target.dispatchEvent(event)) globalThis.__beniHarness.log.push(`(${s.name}'s default prevented)`);
      return null;
    }
    // A drag event is a MouseEvent (DragEvent extends it), so both DOMs
    // dispatch the same object; nothing here carries a `dataTransfer`.
    // `dragleave` and `dragend` are not cancelable, as the HTML standard's
    // drag-and-drop processing model fires them.
    case "drag": {
      const cancelable = s.name !== "dragleave" && s.name !== "dragend";
      if (!target.dispatchEvent(new MouseEvent(s.name, { ...init, cancelable, button: 0 }))) globalThis.__beniHarness.log.push(`(${s.name}'s default prevented)`);
      return null;
    }
    // A user's click, trusted, in two tasks: the button pressed, then
    // released. Chrome's is the driver's to send, at the element's
    // centre: this answers where that is, and refuses an element a user
    // cannot reach there because something covers it. happy-dom's is
    // dispatched here, `isTrusted` as the prelude reads it, as Chrome
    // makes it: `pointerdown` and `mousedown`, whose default focuses the
    // nearest focusable element the press is in (or, when there is none,
    // takes focus from the element that has it), then — `up`, a task of
    // its own — `pointerup`, `mouseup` and `click`. A prevented
    // `pointerdown` suppresses the two mouse events, not the focus or the
    // click (Pointer Events §11.1, HTML's focusing steps on mousedown).
    // The right button (`right`) makes the same two tasks, with
    // `contextmenu` at the end of the first and `auxclick` in place of
    // `click`, as headless Chrome 153 on Linux dispatches them
    // (`boundary.md` §9.8.20, *As built, 2026-11-24*). Each event is at the
    // centre of the element's box, which happy-dom has at 0 for an element
    // that the prelude does not place (*Boxes*).
    case "press": {
      const trust = globalThis.__beniHarness.trust;
      const later = (event) => {
        if (s.right && event.defaultPrevented) globalThis.__beniHarness.log.push("(contextmenu's default prevented)");
        globalThis.__beniHarness.log.push("(a later listener ran)");
      };
      addEventListener(s.right ? "contextmenu" : "click", later, { once: true });
      const r = target.getBoundingClientRect();
      const x = r.left + r.width / 2;
      const y = r.top + r.height / 2;
      if (trust === null) {
        const hit = document.elementFromPoint(x, y);
        if (hit === null || !target.contains(hit)) {
          const name = hit === null ? "nothing" : `<${hit.localName}${hit.id ? `#${hit.id}` : ""}>`;
          return `\`${s.selector}\` cannot be pressed: at its centre a user presses ${name}, which covers it`;
        }
        return { x, y };
      }
      const at = { ...init, clientX: x, clientY: y, button: s.right ? 2 : 0 };
      const buttons = s.right ? 2 : 1;
      const mouse = target.dispatchEvent(trust(new PointerEvent("pointerdown", { ...at, buttons, pointerId: 1, pointerType: "mouse", isPrimary: true })));
      // The up half reads what the down half pressed, where, and whether
      // its `pointerdown` was prevented; every press sets all three first.
      globalThis.__beniHarness.pressed = { target, prevented: !mouse, at };
      if (!mouse || target.dispatchEvent(trust(new MouseEvent("mousedown", { ...at, buttons, detail: 1 })))) {
        // The focusable elements the corpus presses, not HTML's whole
        // definition of a focusable area (no `summary`, `iframe`,
        // `area` or `label` activation): widen it when a fixture needs it.
        const focusable =
          "button:not([disabled]),input:not([disabled]):not([type=hidden]),select:not([disabled]),textarea:not([disabled]),a[href],[tabindex],[contenteditable]:not([contenteditable=false])";
        const into = target.closest(focusable);
        if (into !== null) {
          if (document.activeElement !== into) into.focus();
        } else if (document.activeElement !== null && document.activeElement !== document.body) {
          document.activeElement.blur();
        }
      }
      if (s.right) target.dispatchEvent(trust(new PointerEvent("contextmenu", { ...at, buttons, pointerId: 1, pointerType: "mouse", isPrimary: false })));
      return { up: true };
    }
    case "focus":
      target.focus();
      return null;
    case "blur":
      target.blur();
      return null;
  }
  return `unknown command \`${s.command}\``;
}

// Let everything the last phase queued run: its microtasks, then turns of
// the event loop while core's scheduler has a continuation queued. A phase
// calls it at its end, `advance` after each timer it fires, `frame` after
// each frame it draws, and a streamed `respond` before each chunk and before
// the end. The scheduler runs
// 64 tasks a turn and escapes for the rest to a `setImmediate` where the
// host has one (happy-dom, in Node) and to a message to a `MessagePort`
// where it has not (Chrome), so a phase that starts more work than that is
// not over after one turn, and where the turn fell among those
// turns would be what a transcript shows (`browser/tea/SettlesManyFibers`,
// `browser/direct/SettlesManyFibers`). Under happy-dom a pending
// `setImmediate` is one Node lists; in Chrome a message is pending from its
// post to its delivery (the prelude counts them). A turn is the prelude's
// (`record.turn`): a task in the queue the scheduler goes on in, which
// waits for no real time; where it falls among the scheduler's tasks
// changes only how many turns a settle takes, since the count, not the
// turn, says when the page has settled. A page that queues one
// forever is not waited for after 1 000 turns: the step fails, and every
// later settle of the page waits one turn. Resolves to whether the page
// settled.
async function settle() {
  const record = globalThis.__beniHarness;
  const turn = record.turn;
  const node = typeof process === "object";
  const busy = () => (node ? process.getActiveResourcesInfo().includes("Immediate") : record.ports.pending > 0);
  // A native host promise (`prelude`'s count) settles in real time: while
  // one is pending and nothing else is, the settle waits 2 ms at a time,
  // 10 s at most, and then goes on as after any turn.
  const gpu = () => (record.gpu?.pending ?? 0) > 0;
  let waited = 0;
  await turn();
  if (record.unsettled) return false;
  for (let k = 1; busy() || gpu(); k++) {
    if (!busy()) {
      if (waited === 5000) {
        record.unsettled = true;
        record.errors.push("Error: a native host promise (WebGPU, media, a data: fetch/body or the fetch log's read of a request's bytes) was still pending after 10 s, so the step cannot end");
        return false;
      }
      waited += 1;
      k -= 1;
      await new Promise((done) => record.clock.real(done, 2));
      await turn();
      continue;
    }
    if (k === 1000) {
      record.unsettled = true;
      const what = node ? "a setImmediate to run" : "a message to deliver";
      record.errors.push(`Error: the page still had ${what} after 1 000 turns: core's scheduler never ran dry, so the step cannot end`);
      return false;
    }
    await turn();
  }
  return true;
}

// `--webgpu`: the adapter Chrome gives the page, described in one line for
// the run's summary (`test-webgpu`), or why there is none.
async function webgpuProbe() {
  if (globalThis.navigator.gpu === undefined) return `none: no navigator.gpu (secure context: ${globalThis.isSecureContext})`;
  const adapter = await globalThis.navigator.gpu.requestAdapter();
  if (adapter === null) return "none: requestAdapter gave null";
  const i = adapter.info;
  return `vendor=${i.vendor} architecture=${i.architecture} device=${i.device} description=${i.description} fallback=${i.isFallbackAdapter} features=${adapter.features.size} ${navigator.userAgent.match(/Chrome\/[0-9.]+/)?.[0] ?? ""}`;
}

// `--wait-handshakes`'s wait: in real time, 5 s at most, until the host has
// answered the handshake of every socket the page made.
function handshakes() {
  const record = globalThis.__beniHarness;
  return new Promise((done) => {
    let turns = 0;
    const poll = () => {
      if (record.sockets.every((socket) => socket.answered) || ++turns > 1000) return void done(null);
      record.clock.real(poll, 5);
    };
    poll();
  });
}

// A `--fiber-page`'s test hook, set before the program loads: a
// development build of `browser-tea` then runs every listener subscription
// in a fiber, as every subscription ran before listeners needed none
// (docs/design/boundary.md §9.8.5). A release build has no hook.
function fiberSubscriptions() {
  globalThis.__beniFiberSubscriptions = true;
  return null;
}

// The file below `dir` a static host answers `address` with
// (docs/design/prerender.md §7.4; `beni serve`'s rule, frontend.md §10.4).
function servedFile(dir, address) {
  const path = decodeURIComponent(new URL(address, "http://127.0.0.1/").pathname).slice(1);
  const isFile = (rel) => {
    try {
      return statSync(join(dir, rel)).isFile();
    } catch (error) {
      if (error?.code === "ENOENT" || error?.code === "ENOTDIR") return false;
      throw error;
    }
  };
  const tried = path === "" || path.endsWith("/") ? [`${path}index.html`] : [path, `${path}/index.html`, `${path}.html`];
  return tried.find(isFile) ?? "index.html";
}

// `--html-page`: the page the build wrote, `html`, in place of the empty
// one — its body's nodes and attributes. Its scripts are left out: the
// driver imports the program. Under happy-dom with `--parser` the body is
// parsed by the standard's algorithm (`standardParsing`), as Chrome's
// `DOMParser` parses it.
function openPage(html) {
  // The `<body>` element alone, its start tag to its end tag: what follows
  // it in the file — the newline before `</html>` — the parser would move
  // into it.
  const start = html.search(/<body[\s>]/i);
  const end = html.lastIndexOf("</body>");
  const body = html.slice(start === -1 ? 0 : start, end === -1 ? html.length : end + "</body>".length);
  const parse = globalThis.__beniParseBody;
  const parsed = parse === undefined ? new DOMParser().parseFromString(body, "text/html").body : parse(body);
  for (const script of parsed.querySelectorAll("script[src], script[type=module]")) script.remove();
  for (const a of parsed.attributes) document.body.setAttribute(a.name, a.value);
  document.body.replaceChildren(...[...parsed.childNodes].map((n) => document.importNode(n, true)));
  // Each inline classic script — a prerendered page's capture script
  // (docs/design/prerender.md §6.5) — run in document order, as the parser
  // runs one it reaches, `document.currentScript` the element. Neither DOM
  // runs a script a `DOMParser` made, and happy-dom runs none at all. A
  // data block (docs/design/prerender.md §8.6) stays, the program's to
  // read, and is not run.
  for (const script of [...document.body.querySelectorAll("script:not([type=\"application/json\"])")]) {
    Object.defineProperty(document, "currentScript", { value: script, configurable: true });
    (0, eval)(script.text);
    delete document.currentScript;
  }
  globalThis.__beniPrerendered = true;
  return null;
}

// Before the program loads, on a page opened with `openPage`: every
// element of the page marked, and the prerendered unit's (`[data-beni]`)
// remembered, for `takenOver` to check after the load. A page the build
// did not prerender holds no unit, and nothing is checked.
function markPage() {
  const unit = document.querySelector("[data-beni]");
  if (unit === null) {
    globalThis.__beniMarks = null;
    return null;
  }
  // A data site's script is the program's to read and take out before it
  // takes the page over (docs/design/prerender.md §8.6): not marked.
  const all = [...document.body.querySelectorAll("*")].filter((e) => !e.matches("script[data-beni-data]"));
  globalThis.__beniMarks = { all, set: new Set(all), unit: [unit, ...unit.querySelectorAll("*")] };
  return null;
}

// After the load: why the page is not what the load was to make of the
// prerendered page, or null. Taken over (docs/design/prerender.md §6.1):
// every element marked is still in the page and every element in it was
// marked — the mount replaced none and made none. `fresh` (a `fresh`
// step): no element of the prerendered unit is still in the page — the
// mount took the unit out and made its own (§6.4).
function takenOver(fresh) {
  const marks = globalThis.__beniMarks;
  if (marks === null || marks === undefined) return null;
  const shown = (e) => `<${e.localName}>${e.id === "" ? "" : ` #${e.id}`}`;
  if (fresh) {
    const kept = marks.unit.find((e) => e.isConnected);
    return kept === undefined ? null : `the prerendered page was to be mounted fresh, and its element ${shown(kept)} is still in the page`;
  }
  const gone = marks.all.find((e) => !e.isConnected);
  if (gone !== undefined) return `the prerendered page was to be taken over, and its element ${shown(gone)} was taken out of it`;
  const made = [...document.body.querySelectorAll("*")].find((e) => !marks.set.has(e));
  if (made !== undefined) return `the prerendered page was to be taken over, and the program made the element ${shown(made)}`;
  return null;
}

// An `inject`, `retag` or `remove` step: the prerendered page edited before the
// program loads, as a host or an extension edits it. On a page that holds
// no prerendered unit it does nothing: there is no view to edit.
function editPage(s) {
  if (document.querySelector("[data-beni]") === null) return null;
  const el = document.querySelector(s.selector);
  if (el === null) return `no element matches ${s.selector}`;
  if (s.command === "inject") {
    el.insertAdjacentHTML("beforebegin", s.text);
    return null;
  }
  if (s.command === "remove") {
    el.remove();
    return null;
  }
  const other = document.createElement(s.text);
  for (const a of el.attributes) other.setAttribute(a.name, a.value);
  other.append(...el.childNodes);
  el.replaceWith(other);
  return null;
}

// Chrome's half of a trusted `pointer` move: wait for the `mousemove`
// that follows the move's `pointermove`, which the step armed a listener
// for. Chrome dispatches a mouse move at a frame, not when the command
// that sent it returns. Resolves to null, or to why no move came; the
// wait is on the page's real clock, which no step moves.
function arrived() {
  const late = new Promise((done) => globalThis.__beniHarness.clock.real(() => done("Chrome dispatched no `mousemove` within 5 s of the move"), 5000));
  return Promise.race([globalThis.__beniHarness.moved.then(() => null), late]);
}

// The numbers of the requests no step answered and nothing aborted.
function pendingRequests() {
  return globalThis.__beniHarness.requests.filter((r) => !r.settled).map((r) => r.n);
}

// Observe a Chrome phase after it has settled. No action is combined with
// this observation: each step (and each character or burst repetition)
// keeps its own task. The DOM is read only when the phase can succeed,
// just as in runPage's host-side checks.
async function observe({ throws, fault }) {
  const settled = await settle();
  const { log, errors } = drain();
  const dom = settled && (throws ? errors.length !== 0 : errors.length === 0) && !fault ? serialise() : null;
  return { settled, log, errors, dom };
}

// What the phase logged and threw, taken out of the record.
function drain() {
  const record = globalThis.__beniHarness;
  const taken = { log: record.log, errors: record.errors };
  record.log = [];
  record.errors = [];
  return taken;
}

// `document.body` as text, one node per line, indented by depth. Text and
// attribute values are JSON strings, so whitespace is visible. A form
// control's live `value` (and a checkbox's or radio's `checked`) follows
// its attributes as `.value=…`, since it is not an attribute; the focused
// element is marked `:focus`. An element in the SVG or MathML namespace is
// written `svg:` or `math:` before its name. An element whose only child is
// text is written on one line, and an empty void element has no end tag.
// With `--no-comments` a comment is left out: a renderer's own marker,
// which no beni program can make or read, so two platforms' pages may hold
// them in different places (browser-direct.md §12.3, as amended for S3).
//
// With an argument it is the page fuzzer's look (`fuzz.mjs`), and the same
// walk gathers what the fuzzer reads of the body besides its markup, so a
// check walks the page once: `{dom, props, offer}`, `dom` the text above.
// `props` is the state of every element the text does not print, a line
// each — the element's selector, a `>` chain of `localName:nth-child`s from
// the body, and its properties that are not their defaults: an option's
// `selected`, `disabled`, `hidden`, `indeterminate`, `open`, `readOnly`, a
// text control's selection. With `{offer: true}`, `offer` is what the page
// offers the next action, null otherwise: the elements an event may go to,
// in document order, each with a selector the driver accepts (no spaces:
// `*` for a name that is not plain HTML), whether it takes text, whether
// it is a control, whether it holds a pointer handler (the `dom`
// runtime's `$$pointerdown` and the rest, which its walk and its own
// listeners read alike), and whether it holds a `contextmenu` handler
// (`$$contextmenu`); and the strings and ints the page shows — its text and
// its `id`, `value`, `href` and `data-` attributes, forty of each at most,
// for messages to name. Neither looks inside a `<template>`.
let comments = true;
function serialise(also) {
  const quote = (s) => JSON.stringify(s);
  const prefixes = { "http://www.w3.org/2000/svg": "svg:", "http://www.w3.org/1998/Math/MathML": "math:" };
  const voids = ["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr"];
  const lines = [];
  // On a page opened on what the build wrote (`openPage`), the prerendered
  // view's control state is attributes as well as properties — an input's
  // `value` and `checked`, an option's `selected`, a textarea's text — and
  // a hidden arm's anchor is its comment `<!--n-->` where a fresh mount
  // keeps an empty text (docs/design/prerender.md §6.1, §6.2). Neither is
  // printed as it is: the attributes are left out, as the properties are
  // printed, and the comment is printed as the empty text, so a page taken
  // over and a page mounted fresh give one transcript.
  const prerendered = globalThis.__beniPrerendered === true;
  const prerenderedState = (tag, attribute) =>
    (tag === "input" && (attribute === "value" || attribute === "checked")) || (tag === "option" && attribute === "selected");
  // Read once: nothing in the walk moves the focus.
  const active = document.activeElement;
  const fuzzing = also !== undefined;
  const offering = fuzzing && also.offer === true;
  // `normal`: the body in the oracle's normal form (browser-reference.md
  // §7.3, amended 2026-12-11) — how a lowering writes the page, not what
  // the page is. A comment and an empty text are dropped, adjacent texts
  // joined and attributes sorted by name; a `class` is the set of its
  // names and a `style` the map of its properties, each absent when
  // empty. Nothing else is normalised.
  const normal = fuzzing && also.normal === true;
  const classSet = (value) => [...new Set(value.split(/[ \t\n\f\r]+/).filter((n) => n !== ""))].sort().join(" ");
  // A declaration list, split at each `;` outside quotes and brackets; the
  // last declaration of a property wins, as the host's parser takes it.
  const styleMap = (value) => {
    const map = new Map();
    const declare = (text) => {
      const colon = text.indexOf(":");
      const name = (colon < 0 ? text : text.slice(0, colon)).trim();
      if (name === "") return;
      map.delete(name);
      map.set(name, colon < 0 ? null : text.slice(colon + 1).trim());
    };
    let depth = 0;
    let quoted = null;
    let start = 0;
    for (let i = 0; i < value.length; i++) {
      const ch = value[i];
      if (quoted !== null) {
        if (ch === "\\") i++;
        else if (ch === quoted) quoted = null;
      } else if (ch === '"' || ch === "'") quoted = ch;
      else if (ch === "(" || ch === "[") depth++;
      else if ((ch === ")" || ch === "]") && depth > 0) depth--;
      else if (ch === ";" && depth === 0) {
        declare(value.slice(start, i));
        start = i + 1;
      }
    }
    declare(value.slice(start));
    return [...map.keys()].sort().map((name) => (map.get(name) === null ? name : `${name}: ${map.get(name)}`)).join("; ");
  };
  // The style map as the host holds it: each property the element's
  // declaration lists, with the value and priority the host parsed, so one
  // value written two ways (`margin: 0 auto` as text, `0px auto` through
  // `setProperty`) is one value (browser-reference.md §7.3, amended
  // 2026-12-11). An element with no declaration is read from its text.
  const hostStyle = (node, value) => {
    const decl = node.style;
    if (decl === undefined || decl === null || typeof decl.getPropertyValue !== "function") return styleMap(value);
    const names = [];
    for (let i = 0; i < decl.length; i++) names.push(decl[i]);
    return [...new Set(names)].sort().map((name) => {
      const priority = decl.getPropertyPriority(name);
      return `${name}: ${decl.getPropertyValue(name)}${priority === "" ? "" : ` !${priority}`}`;
    }).join("; ");
  };
  const props = [];
  const targets = [];
  // `$$fuzzPointer` and `$$fuzzMenu`: an element the fuzzer saw given a
  // pointer listener, or one for `contextmenu` (`fuzz.mjs`,
  // `fuzzInstall`), as a `browser-inline` page's are.
  const pointerKeys = ["$$pointerdown", "$$pointermove", "$$pointerup", "$$pointercancel", "$$pointerenter", "$$pointerleave", "$$fuzzPointer"];
  const strings = new Set();
  const ints = new Set();
  const take = (text) => {
    const t = text.trim();
    if (t === "" || t.length > 40 || strings.size >= 40) return;
    strings.add(t);
    for (const m of t.matchAll(/-?\d+/g)) if (ints.size < 40) ints.add(Number(m[0]));
  };
  // The fuzzer's part for element `node`, whose selectors are `state` and
  // `target`, and whose element children's are made from them.
  const gather = (node, state, target) => {
    const tag = node.localName;
    const set = [];
    if (tag === "option") set.push(`selected=${node.selected}`);
    if (node.disabled === true) set.push("disabled=true");
    if (node.hidden === true) set.push("hidden=true");
    if (node.indeterminate === true) set.push("indeterminate=true");
    if (node.open === true) set.push("open=true");
    if (node.readOnly === true) set.push("readOnly=true");
    if ((tag === "input" || tag === "textarea") && typeof node.selectionStart === "number") {
      let start = null;
      try {
        start = node.selectionStart;
      } catch {}
      if (start !== null) set.push(`selection=${node.selectionStart}-${node.selectionEnd}`);
    }
    if (set.length !== 0) props.push(`${state} ${set.join(" ")}`);
    if (!offering) return;
    targets.push({
      selector: target,
      text: tag === "textarea" || (tag === "input" && !["checkbox", "radio", "button", "submit", "reset", "file"].includes(node.type)),
      control: ["input", "textarea", "select", "button", "a"].includes(tag) || node.tabIndex >= 0,
      pointer: pointerKeys.some((key) => node[key] !== undefined),
      menu: node.$$contextmenu !== undefined || node.$$fuzzMenu !== undefined,
    });
  };
  // `node` at `depth`; `state` and `target` its selectors when the fuzzer
  // reads it ("body" for the body itself, which is neither a target nor a
  // line of `props`), null inside a template or when it reads nothing.
  const pads = [""];
  const walk = (node, depth, state, target) => {
    const pad = (pads[depth] ??= "  ".repeat(depth));
    const type = node.nodeType;
    if (type === 3) {
      const data = node.data;
      if (offering && state !== null) take(data);
      return void lines.push(pad + quote(data));
    }
    if (type === 8) return void (comments && !normal && lines.push(`${pad}<!--${node.data}-->`));
    if (type !== 1) return void lines.push(`${pad}<?node type ${type}?>`);
    const tag = node.localName;
    const gathered = state !== null && depth !== 0;
    if (gathered) gather(node, state, target);
    const name = (prefixes[node.namespaceURI] ?? "") + tag;
    let open = `<${name}`;
    const attributes = normal ? [...node.attributes].sort((x, y) => (x.name < y.name ? -1 : x.name > y.name ? 1 : 0)) : node.attributes;
    for (const a of attributes) {
      if (prerendered && prerenderedState(tag, a.name)) continue;
      const value = a.value;
      const shown = normal && a.name === "class" ? classSet(value) : normal && a.name === "style" ? hostStyle(node, value) : value;
      if (normal && (a.name === "class" || a.name === "style") && shown === "") continue;
      open += ` ${a.name}=${quote(shown)}`;
      if (gathered && offering && (a.name === "id" || a.name === "value" || a.name === "href" || a.name.startsWith("data-"))) take(value);
    }
    if (tag === "input" || tag === "textarea" || tag === "select") {
      open += ` .value=${quote(node.value)}`;
      if (node.type === "checkbox" || node.type === "radio") open += ` .checked=${node.checked}`;
    }
    if (globalThis.__beniHarness.selection && (tag === "input" || tag === "textarea") && typeof node.selectionStart === "number") {
      open += ` .selection=${node.selectionStart}-${node.selectionEnd}`;
    }
    if (node === active && node !== document.body) open += " :focus";
    open += ">";
    const template = tag === "template";
    const children = [];
    for (let c = (template ? node.content : node).firstChild; c !== null; c = c.nextSibling) {
      if (prerendered && tag === "textarea") continue;
      if (prerendered && c.nodeType === 8 && /^[0-9]+$/.test(c.data)) children.push({ nodeType: 3, data: "" });
      else if (normal) {
        if (c.nodeType === 8) continue;
        const last = children[children.length - 1];
        if (c.nodeType !== 3) children.push(c);
        else if (last !== undefined && last.nodeType === 3) children[children.length - 1] = { nodeType: 3, data: last.data + c.data };
        else children.push({ nodeType: 3, data: c.data });
      } else if (comments || c.nodeType !== 8) children.push(c);
    }
    // A text empty once joined is dropped, as an empty one is.
    if (normal) for (let i = children.length - 1; i >= 0; i--) if (children[i].nodeType === 3 && children[i].data === "") children.splice(i, 1);
    const close = `</${name}>`;
    if (children.length === 0) return void lines.push(pad + open + (voids.includes(name) ? "" : close));
    if (children.length === 1 && children[0].nodeType === 3) {
      const data = children[0].data;
      if (offering && state !== null && !template) take(data);
      return void lines.push(pad + open + quote(data) + close);
    }
    lines.push(pad + open);
    let k = 0;
    for (const child of children) {
      if (state === null || template || child.nodeType !== 1) {
        walk(child, depth + 1, template ? null : state, null);
        continue;
      }
      k += 1;
      const tag = child.localName;
      const html = child.namespaceURI === "http://www.w3.org/1999/xhtml" && /^[a-z][a-z0-9-]*$/.test(tag);
      const nth = `:nth-child(${k})`;
      walk(child, depth + 1, `${state}>${tag}${nth}`, `${target}>${html ? tag : "*"}${nth}`);
    }
    lines.push(pad + close);
  };
  walk(document.body, 0, fuzzing ? "body" : null, "body");
  const dom = lines.join("\n");
  if (!fuzzing) return dom;
  return { dom, props: props.join("\n"), offer: offering ? { targets, strings: [...strings], ints: [...ints] } : null };
}

// ---------------------------------------------------------------------------
// The driver.
// ---------------------------------------------------------------------------

const usage = (why) => {
  process.stderr.write(
    `driver: ${why}\nusage: node driver.mjs (--dom=<happy-dom.mjs> [--server=127.0.0.1:<port> [--wait-handshakes]] | --chrome=<ws url>) <entry.mjs> [<steps>]\n` +
      `       node driver.mjs (--dom=<happy-dom.mjs> | --chrome=<ws url>) [--steps=<steps>] (--page | --fiber-page | --fuzz)=<entry.mjs | spec.json>@<report.json>…\n`,
  );
  process.exit(2);
};

// One page per run, its transcript on stdout and its exit code the run's;
// or, with `--page`, several pages one after another in this one process,
// each in a fresh window, each page's exit code, stdout and stderr written
// as JSON to its report (`{"code":…,"stdout":…,"stderr":…}`) — the same
// three a run of that page alone would give — and the run's exit code 0.
// Several pages in one process skip Node's start and the DOM's load for
// every page after the first.
const options = {};
const positional = [];
const pages = [];
for (const arg of process.argv.slice(2)) {
  const m = arg.match(/^--(dom|chrome|steps|parser|server)=(.+)$/);
  const p = arg.match(/^--(page|fiber-page|html-page|fuzz)=(.+)@(.+)$/);
  if (m) options[m[1]] = m[2];
  else if (arg === "--no-comments") comments = false;
  else if (arg === "--wait-handshakes") options.waitHandshakes = true;
  else if (arg === "--webgpu") options.webgpu = true;
  else if (p) pages.push({ entry: p[2], report: p[3], fiber: p[1] === "fiber-page", fuzz: p[1] === "fuzz", html: p[1] === "html-page" });
  else if (arg.startsWith("--")) usage(`unknown option ${arg}`);
  else positional.push(arg);
}
if (pages.length === 0 && (positional.length < 1 || positional.length > 2)) usage("expected an entry file and at most one steps file");
if (pages.length !== 0 && positional.length !== 0) usage("--page takes the place of the entry and steps files");
if ((options.dom === undefined) === (options.chrome === undefined)) usage("give exactly one of --dom and --chrome");
if (options.parser !== undefined && options.dom === undefined) usage("--parser goes with --dom: Chrome parses as the standard does");
if (options.server !== undefined && (options.dom === undefined || !/^127\.0\.0\.1:[0-9]+$/.test(options.server))) usage("--server goes with --dom, and is 127.0.0.1:<port>");
if (options.waitHandshakes && options.server === undefined) usage("--wait-handshakes goes with --server");
if (options.webgpu && options.chrome === undefined) usage("--webgpu goes with --chrome: happy-dom has no WebGPU");
// With `--server`, the line of each step goes to file descriptor 3, which
// the serve driver's `page` step opens. When the caller did not open it,
// Node's own event loop may hold that number (an epoll descriptor on
// Linux), so it must also be something a line can be written to.
if (options.server !== undefined) {
  let three = null;
  try {
    three = fstatSync(3);
  } catch (error) {
    if (error.code !== "EBADF") throw error;
  }
  if (three === null || !(three.isFIFO() || three.isSocket() || three.isFile() || three.isCharacterDevice())) {
    usage("--server writes the line of each step to file descriptor 3, and the caller did not open it: the serve driver's `page` step does");
  }
}
if (pages.length === 0) pages.push({ entry: positional[0], report: null, fiber: false });
const stepsPath = pages[0].report === null ? positional[1] : options.steps;

// The steps that set the page up, before the program loads.
const setupCommands = ["file", "url", "store", "element", "selection", "fresh", "inject", "retag", "remove", "retext"];
// The steps an `early` step may be: what a user does on the page before its
// program loads.
const earlyCommands = ["click", "input", "set", "event"];

// Parse the whole script before the page loads, so a malformed step is
// reported without running anything.
const steps = [];
if (stepsPath !== undefined) {
  const text = readFileSync(stepsPath, "utf8");
  text.split("\n").forEach((raw, i) => {
    const written = raw.trim();
    if (written === "" || written.startsWith("#")) return;
    const where = `${stepsPath}:${i + 1}`;
    // `early <step>`: the step, run on a prerendered page before its
    // program loads (`markEarly`).
    if (written.startsWith("early ")) {
      const before = steps.length;
      parseStep(written.slice("early ".length).trim(), where);
      markEarly(steps, before, written, where);
      return;
    }
    parseStep(written, where);
  });
}

// The step just parsed, `early`: one that acts on the page, run before the
// program loads, after every setup step but `fresh`; and never one that
// throws, sets the page up or needs the program.
function markEarly(steps, before, written, where) {
  const s = steps[before];
  if (steps.length !== before + 1 || s.throws || setupCommands.includes(s.command) || !earlyCommands.includes(s.command)) {
    usage(`${where}: \`early\` takes one of ${earlyCommands.map((c) => `\`${c}\``).join(", ")}`);
  }
  if (steps.slice(0, before).some((x) => !x.early && !setupCommands.includes(x.command))) usage(`${where}: an \`early\` step comes before the steps after the load`);
  s.early = true;
  s.line = written;
}

function parseStep(written, where) {
  {
    const throws = written.startsWith("throws ");
    const line = throws ? written.slice("throws ".length).trim() : written;
    if (line === "timers") return void steps.push({ line: written, where, command: "timers", throws });
    if (line === "frames") return void steps.push({ line: written, where, command: "frames", throws });
    if (line === "sockets") return void steps.push({ line: written, where, command: "sockets", throws });
    if (line === "posted") return void steps.push({ line: written, where, command: "posted", throws });
    if (line === "file" && !throws && steps.length !== 0) usage(`${where}: \`file\` must be the script's first step`);
    if (line === "load" && (!throws || steps.some((s) => !s.early && !setupCommands.includes(s.command)))) {
      usage(`${where}: \`load\` is written \`throws load\`, after the steps that set the page up`);
    }
    if (line === "selection") return void steps.push({ line: written, where, command: "selection", selector: null, throws });
    if (line === "fresh") return void steps.push({ line: written, where, command: "fresh", selector: null, throws });
    if (["back", "forward", "location", "title", "file", "load", "stop"].includes(line)) {
      steps.push({ line: written, where, command: line, selector: null, throws });
      return;
    }
    const m = line.match(/^(\S+)\s+(\S+)(?:\s+(.*))?$/);
    if (!m) usage(`${where}: \`${line}\` is not \`<command> <selector> [<argument>]\``);
    const [, command, selector, argument] = m;
    const s = { line: written, where, command, selector, throws };
    if (command === "advance") {
      if ((argument !== undefined && argument !== "tasks") || !/^[0-9]+$/.test(selector)) {
        usage(`${where}: \`advance\` takes a number of milliseconds and at most \`tasks\``);
      }
      s.ms = Number(selector);
      s.tasks = argument === "tasks";
    } else if (command === "frame") {
      const f = (argument ?? "").match(/^([0-9]+)?(?:(?:^|\s+)(tasks))?$/);
      if (!/^[1-9][0-9]*$/.test(selector) || f === null) {
        usage(`${where}: \`frame\` takes a number of frames, at most a number of milliseconds between two, and at most \`tasks\``);
      }
      s.count = Number(selector);
      s.ms = f[1] === undefined ? 16 : Number(f[1]);
      s.tasks = f[2] === "tasks";
    } else if (command === "frames") {
      usage(`${where}: \`frames\` takes nothing`);
    } else if (command === "element") {
      if (argument !== undefined || !/^"[A-Za-z][A-Za-z0-9-]*"$/.test(selector)) usage(`${where}: \`element\` takes one id as a JSON string`);
      s.text = JSON.parse(selector);
    } else if (command === "inject") {
      try {
        s.text = JSON.parse(argument ?? "");
      } catch {
        s.text = undefined;
      }
      if (typeof s.text !== "string") usage(`${where}: \`inject\` takes a selector and its HTML as a JSON string`);
    } else if (command === "retext") {
      try {
        s.text = JSON.parse(argument ?? "");
      } catch {
        s.text = undefined;
      }
      if (typeof s.text !== "string") usage(`${where}: \`retext\` takes a selector and its text as a JSON string`);
    } else if (command === "remove") {
      if (argument !== undefined) usage(`${where}: \`remove\` takes a selector alone`);
    } else if (command === "retag") {
      if (argument === undefined || !/^[a-z][a-z0-9-]*$/.test(argument)) usage(`${where}: \`retag\` takes a selector and an element name`);
      s.text = argument;
    } else if (command === "url" || command === "hash") {
      try {
        s.text = JSON.parse(argument === undefined ? selector : "");
      } catch {
        s.text = undefined;
      }
      if (typeof s.text !== "string" || (command === "hash" && !s.text.startsWith("#"))) {
        usage(`${where}: \`${command}\` takes one JSON string${command === "hash" ? " that starts with `#`" : ""}`);
      }
    } else if (command === "store") {
      const kv = (argument ?? "").match(/^("(?:[^"\\]|\\.)*")\s+("(?:[^"\\]|\\.)*")$/);
      if ((selector !== "local" && selector !== "session") || kv === null) usage(`${where}: \`store\` takes \`local\` or \`session\` and two JSON strings`);
      s.key = JSON.parse(kv[1]);
      s.value = JSON.parse(kv[2]);
    } else if (command === "fullscreen") {
      if (!["allow", "refuse", "unsupported", "inactive", "escape"].includes(selector) || argument !== undefined) {
        usage(`${where}: \`fullscreen\` takes \`allow\`, \`refuse\`, \`unsupported\`, \`inactive\` or \`escape\``);
      }
    } else if (command === "storage") {
      if ((selector !== "local" && selector !== "session") || argument !== undefined) usage(`${where}: \`storage\` takes \`local\` or \`session\``);
    } else if (command === "timers") {
      usage(`${where}: \`timers\` takes nothing`);
    } else if (command === "posted") {
      usage(`${where}: \`posted\` takes nothing`);
    } else if (command === "listeners") {
      if ((selector !== "window" && selector !== "document") || (argument !== undefined && !/^[a-z]+$/.test(argument))) {
        usage(`${where}: \`listeners\` takes \`window\` or \`document\` and at most an event name`);
      }
      s.name = argument;
    } else if (command === "detail") {
      const d = (argument ?? "").match(/^([a-z][a-z0-9-]*)\s+(.+)$/);
      if (d === null) usage(`${where}: \`detail\` takes \`window\`, \`document\` or a selector, an event name and its detail as JSON`);
      s.name = d[1];
      try {
        s.detail = JSON.parse(d[2]);
      } catch (error) {
        if (!(error instanceof SyntaxError)) throw error;
        usage(`${where}: the detail of \`detail\` is one JSON value`);
      }
    } else if (command === "event") {
      const e = (argument ?? "").match(/^([a-z]+)(?:\s+([1-9][0-9]*))?$/);
      if (e === null) {
        usage(`${where}: \`event\` takes \`window\`, \`document\` or a selector, an event name and at most a count`);
      }
      s.name = e[1];
      s.count = e[2] === undefined ? 1 : Number(e[2]);
    } else if (command === "click" && argument !== undefined && /^[0-9]+$/.test(argument)) {
      if (!/^[1-9][0-9]*$/.test(argument)) usage(`${where}: \`click\` takes a selector and at most a count`);
      s.count = Number(argument);
    } else if (command === "click" && argument !== undefined) {
      s.modifiers = {};
      for (const w of argument.split(/\s+/)) {
        if (["ctrl", "shift", "alt", "meta"].includes(w)) s.modifiers[`${w}Key`] = true;
        else if (/^button:[0-4]$/.test(w)) s.button = Number(w.slice("button:".length));
        else usage(`${where}: \`click\` takes a count, or \`ctrl\`, \`shift\`, \`alt\`, \`meta\` and \`button:<n>\`, not \`${w}\``);
      }
    } else if (command === "respond" || command === "fail") {
      if (!/^[1-9][0-9]*$/.test(selector)) usage(`${where}: \`${command}\` takes the request's number first`);
      s.n = Number(selector);
      if (command === "fail") {
        if (argument !== undefined) usage(`${where}: \`fail\` takes a request's number only`);
      } else {
        const r = (argument ?? "").match(/^([1-5][0-9][0-9])\s+(.*)$/);
        if (r === null) usage(`${where}: \`respond\` takes a request's number, a status from 100 to 599, then a body or \`chunks\``);
        s.status = Number(r[1]);
        // JSON strings, one after another; `rest` is what follows them.
        const strings = (text) => {
          const found = [];
          let rest = text.trim();
          for (;;) {
            const q = rest.match(/^("(?:[^"\\]|\\.)*")\s*/);
            if (q === null) return { found, rest };
            found.push(JSON.parse(q[1]));
            rest = rest.slice(q[0].length);
          }
        };
        // `<name>: "<value>"` pairs, then, after chunks, `open` or nothing.
        const headers = (text) => {
          s.headers = [];
          let rest = text;
          while (rest !== "" && !(s.chunks !== undefined && rest === "open")) {
            const h = rest.match(/^([!#$%&'*+.^_`|~0-9A-Za-z-]+):\s*("(?:[^"\\]|\\.)*")\s*/);
            if (h === null) usage(`${where}: a header of \`respond\` is \`<name>: "<value>"\`, not \`${rest}\``);
            s.headers.push([h[1], JSON.parse(h[2])]);
            rest = rest.slice(h[0].length);
          }
          s.open = rest === "open";
        };
        if (/^chunks(\s|$)/.test(r[2])) {
          const { found, rest } = strings(r[2].slice("chunks".length));
          if (found.length === 0) usage(`${where}: \`respond … chunks\` takes one or more JSON strings`);
          s.chunks = found;
          headers(rest);
        } else {
          const body = r[2].match(/^("(?:[^"\\]|\\.)*")\s*(.*)$/);
          if (body === null) usage(`${where}: \`respond\` takes the body as a JSON string`);
          s.body = JSON.parse(body[1]);
          headers(body[2]);
        }
      }
    } else if (command === "socket") {
      if (selector === "blocked") {
        if (argument !== undefined) usage(`${where}: \`socket blocked\` takes nothing more`);
      } else {
        const a = (argument ?? "").match(/^(open|message|binary|buffered|close|fail|error-only|wait)(?:\s+(.*))?$/);
        if (!/^[1-9][0-9]*$/.test(selector) || a === null) {
          usage(`${where}: \`socket\` takes \`blocked\`, or a socket's number and \`open\`, \`message\`, \`binary\`, \`buffered\`, \`close\`, \`fail\` or \`error-only\``);
        }
        s.n = Number(selector);
        s.action = a[1];
        const rest = a[2];
        const json = (text) => {
          try {
            const value = JSON.parse(text ?? "");
            return typeof value === "string" ? value : undefined;
          } catch (error) {
            if (!(error instanceof SyntaxError)) throw error;
            return undefined;
          }
        };
        if (s.action === "open") {
          s.text = rest === undefined ? undefined : json(rest);
          if (rest !== undefined && s.text === undefined) usage(`${where}: \`socket <n> open\` takes at most the subprotocol as a JSON string`);
        } else if (s.action === "message") {
          s.text = json(rest);
          if (s.text === undefined) usage(`${where}: \`socket <n> message\` takes the text as a JSON string`);
        } else if (s.action === "binary" || s.action === "buffered") {
          if (!/^[0-9]+$/.test(rest ?? "")) usage(`${where}: \`socket <n> ${s.action}\` takes a number of bytes`);
          s.bytes = Number(rest);
        } else if (s.action === "close") {
          const c = (rest ?? "").match(/^([0-9]+)\s+("(?:[^"\\]|\\.)*")$/);
          if (c === null) usage(`${where}: \`socket <n> close\` takes a code and the reason as a JSON string`);
          s.code = Number(c[1]);
          s.text = JSON.parse(c[2]);
        } else if (s.action === "wait") {
          if (/^[0-9]+$/.test(rest ?? "")) s.count = Number(rest);
          else if (rest === "open" || rest === "closed") s.until = rest;
          else usage(`${where}: \`socket <n> wait\` takes a number of messages, \`open\` or \`closed\``);
        } else if (rest !== undefined) usage(`${where}: \`socket <n> ${s.action}\` takes nothing more`);
      }
    } else if (command === "click-wait") {
      const match = (argument ?? "").match(/^(\S+)\s+("(?:[^"\\]|\\.)*")$/);
      if (match === null) usage(`${where}: \`click-wait\` takes a click selector, a target selector and JSON text`);
      s.target = match[1];
      s.text = JSON.parse(match[2]);
    } else if (command === "flush") {
      s.more = argument === undefined ? [] : argument.split(/\s+/);
    } else if (command === "click" || command === "dblclick" || command === "focus" || command === "blur") {
      if (argument !== undefined) usage(`${where}: \`${command}\` takes a selector only`);
    } else if (command === "press") {
      if (argument !== undefined && argument !== "right") usage(`${where}: \`press\` takes a selector, and at most \`right\` after it`);
      s.right = argument === "right";
    } else if (command === "input" || command === "type" || command === "set" || command === "insert") {
      try {
        s.text = JSON.parse(argument ?? "");
      } catch {
        s.text = undefined;
      }
      if (typeof s.text !== "string") usage(`${where}: \`${command}\` takes a selector and a JSON string`);
      if (command === "type" && s.text === "") usage(`${where}: \`type\` takes at least one character`);
    } else if (command === "select") {
      const w = (argument ?? "").match(/^([0-9]+)(?:\s+([0-9]+))?$/);
      if (w === null) usage(`${where}: a select step takes a selector and one or two offsets`);
      s.start = Number(w[1]);
      s.end = w[2] === undefined ? undefined : Number(w[2]);
    } else if (command === "key") {
      const words = (argument ?? "").split(/\s+/).filter((w) => w !== "");
      if (words.length === 0) usage(`${where}: \`key\` takes a selector, one key name and at most its modifiers and \`code:<code>\``);
      s.key = words[0];
      s.code = "";
      s.modifiers = {};
      for (const w of words.slice(1)) {
        if (["ctrl", "shift", "alt", "meta", "repeat"].includes(w)) s.modifiers[w === "repeat" ? "repeat" : `${w}Key`] = true;
        else if (/^code:\S+$/.test(w)) s.code = w.slice("code:".length);
        else usage(`${where}: \`key\` takes \`ctrl\`, \`shift\`, \`alt\`, \`meta\`, \`repeat\` or \`code:<code>\` after the key, not \`${w}\``);
      }
    } else if (command === "mouse") {
      if (!/^(mouse[a-z]+|contextmenu)$/.test(argument ?? "")) usage(`${where}: \`mouse\` takes a selector and one mouse event name, such as \`mouseover\`, or \`contextmenu\``);
      s.name = argument;
    } else if (command === "pointer") {
      // `pointer <selector> <name> [<x> <y>] [id:<n>] [type:<t>] [button:<n>] [buttons:<n>] [secondary] [box:<selector>] [trusted]`;
      // `type:none` is a `pointerType` of "", a device the browser cannot name.
      // `button:` is the event's `button`, -1 to 5, and `buttons:` its
      // `buttons`, a sum from 0 to 63; each is 0 when the step does not
      // name it. `trusted` is a user's mouse move: Chrome sends one only as
      // its own mouse, `pointerId` 1 and primary, with no button down.
      const words = (argument ?? "").split(/\s+/).filter((w) => w !== "");
      const names = ["pointerdown", "pointermove", "pointerup", "pointercancel", "pointerenter", "pointerleave", "pointerover", "pointerout", "contextmenu"];
      if (!names.includes(words[0])) usage(`${where}: \`pointer\` takes a selector and one pointer event name, such as \`pointermove\`, or \`contextmenu\``);
      s.name = words[0];
      s.x = 0;
      s.y = 0;
      s.id = 1;
      s.type = "mouse";
      s.primary = true;
      let rest = words.slice(1);
      if (rest.length >= 2 && /^-?[0-9]+(\.[0-9]+)?$/.test(rest[0]) && /^-?[0-9]+(\.[0-9]+)?$/.test(rest[1])) {
        s.x = Number(rest[0]);
        s.y = Number(rest[1]);
        rest = rest.slice(2);
      }
      if (rest.length >= 1 && /^-?[0-9]+(\.[0-9]+)?$/.test(rest[0])) usage(`${where}: \`pointer\` takes the point as two numbers, \`<x> <y>\``);
      for (const w of rest) {
        if (/^id:-?[0-9]+$/.test(w)) s.id = Number(w.slice("id:".length));
        else if (/^type:(mouse|pen|touch|none)$/.test(w)) s.type = w === "type:none" ? "" : w.slice("type:".length);
        else if (/^button:(-1|[0-5])$/.test(w)) s.button = Number(w.slice("button:".length));
        else if (/^buttons:([0-9]|[1-5][0-9]|6[0-3])$/.test(w)) s.buttons = Number(w.slice("buttons:".length));
        else if (w === "secondary") s.primary = false;
        else if (/^box:\S+$/.test(w)) s.box = w.slice("box:".length);
        else if (w === "trusted") s.trusted = true;
        else usage(`${where}: \`pointer\` takes \`<x> <y>\`, \`id:<n>\`, \`type:<mouse|pen|touch|none>\`, \`button:<-1 to 5>\`, \`buttons:<0 to 63>\`, \`secondary\`, \`box:<selector>\` or \`trusted\` after the name, not \`${w}\``);
      }
      // A `contextmenu` is never primary: the standard gives it the default
      // of each pointer attribute but `pointerId` and `pointerType` (Pointer
      // Events level 3, §4.2.12.1), and Chrome 153 does, for the mouse too.
      if (s.name === "contextmenu") {
        if (!s.primary) usage(`${where}: a \`contextmenu\` is never primary: \`secondary\` does not go with it`);
        s.primary = false;
      }
      if (s.trusted && (s.name !== "pointermove" || s.type !== "mouse" || s.id !== 1 || !s.primary || s.button !== undefined || s.buttons !== undefined))
        usage(`${where}: \`trusted\` is a user's mouse move: it goes with \`pointermove\`, the mouse, \`id:1\`, a primary pointer and no \`button:\` or \`buttons:\``);
    } else if (command === "drag") {
      if (!["dragstart", "drag", "dragenter", "dragover", "dragleave", "drop", "dragend"].includes(argument ?? "")) usage(`${where}: \`drag\` takes a selector and one drag event name: \`dragstart\`, \`drag\`, \`dragenter\`, \`dragover\`, \`dragleave\`, \`drop\` or \`dragend\``);
      s.name = argument;
    } else usage(`${where}: unknown command \`${command}\``);
    steps.push(s);
  }
}

// The page the program runs in: an empty document whose address is
// `http://127.0.0.1:8000/_page.html` (`pageOrigin`), so that it is an
// `http` page as a deployed one is (`Url.fromString` reads no `file:`
// address) and its address is the same on every machine and in both DOMs:
// a fixture may show `location.href`. Chrome loads it, and the program's
// files, from a server the driver starts (`/fs/<absolute path>` serves a
// file); happy-dom only names the address and imports the program from
// disk. The server listens on a port it picks, so pages can run in
// parallel, and nothing listens on port 8000: each Chrome page is in a
// browser context of its own whose proxy is its server, and the server
// answers for `pageOrigin` (`chromePage`), and for the same port under the
// loopback's other names (`ownHost`): `localhost` is another origin, which
// a fixture reaches as one (`tests/platforms/gpu/GpuHost.js`'s "cross"
// image).
const pageOrigin = "127.0.0.1:8000";
const ownHost = (host) => ["127.0.0.1:8000", "localhost:8000", "[::1]:8000"].includes(host);
// Each page's, set before it is made (`runPage`).
let entryFile = "";
// `--webgpu`: the line `webgpuProbe` gave for the latest page.
let webgpuAdapter = null;
let pageUrl = "";
// Whether the page is opened from a file (the `file` step), as a page a user
// double-clicked is: its address is `file:`, not `http:`.
let fromFile = false;
let entryUrl = "";
const blank = "<!DOCTYPE html><html><head></head><body></body></html>";

async function serve() {
  const { createServer, request: onward } = await import("node:http");
  const { createHash } = await import("node:crypto");
  const { connect } = await import("node:net");
  const types = { ".mjs": "text/javascript", ".js": "text/javascript", ".html": "text/html", ".css": "text/css", ".json": "application/json" };
  const server = createServer((request, response) => {
    // Chrome sends the page's requests here as to its proxy, with the
    // address whole. One for another host goes on to that host, as it
    // would with no proxy; a failure there is the page's failed load.
    if (/^http:/.test(request.url) && !ownHost(request.headers.host)) {
      const next = onward(request.url, { method: request.method, headers: request.headers }, (answer) => {
        response.writeHead(answer.statusCode, answer.headers);
        answer.on("error", () => response.destroy());
        answer.pipe(response);
      });
      next.on("error", () => response.destroy());
      return void request.pipe(next);
    }
    const path = decodeURIComponent(new URL(request.url, "http://127.0.0.1").pathname);
    // The worker-network fixture resolves both transports relative to its entry.
    if (path.includes("/_workers/") && path.endsWith("/worker-network")) {
      response.writeHead(200, { "content-type": "text/plain" });
      return void response.end("worker-http");
    }
    // The WebGPU fixtures' images (tests/platforms/gpu/GpuHost.js `image`):
    // a 24-bit BMP of the opaque RGBA pixels `px` (hex), `w` wide, with
    // CORS only when asked; `delay` holds the answer back that many ms.
    if (path === "/_media/image.bmp") {
      const query = new URL(request.url, "http://127.0.0.1").searchParams;
      const pixels = Buffer.from(query.get("px") ?? "", "hex");
      const width = Number(query.get("w"));
      const height = pixels.length / 4 / width;
      const stride = (width * 3 + 3) & ~3;
      const bmp = Buffer.alloc(54 + stride * height);
      bmp.write("BM", 0, "latin1");
      bmp.writeUInt32LE(bmp.length, 2);
      bmp.writeUInt32LE(54, 10);
      bmp.writeUInt32LE(40, 14);
      bmp.writeInt32LE(width, 18);
      bmp.writeInt32LE(-height, 22);
      bmp.writeUInt16LE(1, 26);
      bmp.writeUInt16LE(24, 28);
      bmp.writeUInt32LE(stride * height, 34);
      for (let y = 0; y < height; y++)
        for (let x = 0; x < width; x++) {
          const at = (y * width + x) * 4;
          const to = 54 + y * stride + x * 3;
          bmp[to] = pixels[at + 2];
          bmp[to + 1] = pixels[at + 1];
          bmp[to + 2] = pixels[at];
        }
      const cors = query.has("cors") ? { "access-control-allow-origin": "*" } : {};
      const answer = () => {
        if (response.destroyed) return;
        response.writeHead(200, { "content-type": "image/bmp", "cache-control": "no-store", ...cors });
        response.end(bmp);
      };
      const delay = Number(query.get("delay") ?? "0");
      return void (delay > 0 ? setTimeout(answer, delay).unref() : answer());
    }
    if (path === "/_page.html") {
      response.writeHead(200, { "content-type": "text/html" });
      return void response.end(blank);
    }
    if (!path.startsWith("/fs/")) {
      response.writeHead(404);
      return void response.end();
    }
    const file = path.slice("/fs".length);
    let bytes;
    try {
      bytes = readFileSync(file);
    } catch (error) {
      if (error?.code !== "ENOENT" && error?.code !== "EISDIR") throw error;
      response.writeHead(404);
      return void response.end();
    }
    const dot = file.lastIndexOf(".");
    // A page opened from a file has the opaque origin, so its modules come
    // from this server across origins.
    const cors = fromFile ? { "access-control-allow-origin": "*" } : {};
    response.writeHead(200, { "content-type": types[dot === -1 ? "" : file.slice(dot)] ?? "application/octet-stream", ...cors });
    response.end(bytes);
  });
  // A bounded, short-text WebSocket echo for the real-worker network fixture.
  server.on("upgrade", (request, socket, head) => {
    const path = new URL(request.url, "http://127.0.0.1").pathname;
    if (!path.includes("/_workers/") || !path.endsWith("/worker-network")) return socket.destroy();
    const accept = createHash("sha1").update(request.headers["sec-websocket-key"] + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").digest("base64");
    socket.write("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: " + accept + "\r\n\r\n");
    let pending = head;
    const receive = (chunk) => {
      pending = Buffer.concat([pending, chunk]);
      while (pending.length >= 2) {
        const opcode = pending[0] & 15, size = pending[1] & 127;
        if (!(pending[1] & 128) || size > 125) return socket.destroy();
        if (pending.length < size + 6) return;
        const payload = Buffer.from(pending.subarray(6, size + 6));
        for (let i = 0; i < size; i++) payload[i] ^= pending[2 + i % 4];
        pending = pending.subarray(size + 6);
        if (opcode === 8) return socket.end(Buffer.concat([Buffer.from([136, size]), payload]));
        if (opcode !== 1) return socket.destroy();
        socket.write(Buffer.concat([Buffer.from([129, size]), payload]));
      }
    };
    socket.on("data", receive);
    // Chrome can reset the connection when it closes the page; with no
    // listener, Node throws that reset and the driver dies (#2527). Only the
    // reset is expected here: any other error still throws.
    socket.on("error", (error) => {
      if (error?.code !== "ECONNRESET") throw error;
    });
    if (head.length) receive(Buffer.alloc(0));
  });
  // A tunnel asked of the proxy: Chrome tunnels a `ws:` connection through
  // one. A tunnel to `ownHost` comes back to this server, where the
  // reset of a closing page is the one error expected (#2527); one to
  // another host goes there, as it would with no proxy, and a failure
  // there is the page's failed connection.
  server.on("connect", (request, client, head) => {
    const own = ownHost(request.url);
    const at = /^\[?(.*?)\]?:([0-9]+)$/.exec(request.url);
    if (!own && at === null) return void client.destroy();
    const tunnel = own ? connect(server.address().port, "127.0.0.1") : connect(Number(at[2]), at[1]);
    tunnel.on("connect", () => {
      client.write("HTTP/1.1 200 Connection Established\r\n\r\n");
      tunnel.write(head);
      tunnel.pipe(client);
      client.pipe(tunnel);
    });
    const failed = (other) => (error) => {
      if (own && error?.code !== "ECONNRESET") throw error;
      other.destroy();
    };
    tunnel.on("error", failed(client));
    client.on("error", failed(tunnel));
  });
  await new Promise((listening) => server.listen(0, "127.0.0.1", listening));
  const origin = `http://${pageOrigin}`;
  pageUrl = `${origin}/_page.html`;
  if (fromFile) {
    const dir = join(tmpdir(), "beni-browser-file");
    mkdirSync(dir, { recursive: true });
    writeFileSync(join(dir, "_page.html"), blank);
    pageUrl = pathToFileURL(join(dir, "_page.html")).href;
  }
  entryUrl = `${origin}/fs${entryFile.split("\\").join("/")}`;
  return server;
}

// A page: `run(fn, arg)` calls one page function with a JSON argument and
// resolves to its JSON result.
async function happyDomPage(domPath) {
  const { GlobalWindow } = await import(pathToFileURL(resolve(domPath)).href);
  // happy-dom reports a listener's exception on the console as well as to
  // the page's `error` listeners, which Chrome does not: its console is one
  // that writes nothing, and the page keeps Node's.
  const silent = new Console({ stdout: new Writable({ write: (_chunk, _encoding, done) => done() }) });
  // A new window's document is the empty page. It loads nothing from
  // anywhere: the driver imports the program, and no fixture has anything
  // else to fetch. A navigation it cannot make changes nothing either, not
  // even the address (the prelude logs one through `location`).
  const window = new GlobalWindow({
    url: pageUrl,
    console: silent,
    settings: {
      disableJavaScriptFileLoading: true,
      disableCSSFileLoading: true,
      disableIframePageLoading: true,
      navigation: { disableMainFrameNavigation: true, disableChildFrameNavigation: true, disableChildPageNavigation: true, disableFallbackToSetURL: true },
    },
  });
  // Node's global object becomes the page's: every property the window
  // has and Node lacks or holds differently is defined on it, the window's
  // references to itself become references to it, and its event methods
  // are the window's, so an `error` listener the page adds is on the window
  // happy-dom reports a listener's exception to. What Node has and the
  // window lacks — `MessageChannel`, `process` — stays.
  for (const [key, descriptor] of Object.entries(Object.getOwnPropertyDescriptors(window))) {
    if (["constructor", "undefined", "NaN", "global", "globalThis", "console"].includes(key)) continue;
    const own = Object.getOwnPropertyDescriptor(globalThis, key);
    if (own !== undefined && own.value !== undefined && own.value === descriptor.value) continue;
    if (descriptor.value === window) descriptor.value = globalThis;
    Object.defineProperty(globalThis, key, { ...descriptor, configurable: true });
  }
  for (const method of ["addEventListener", "removeEventListener", "dispatchEvent"]) {
    globalThis[method] = window[method].bind(window);
  }
  if (options.parser !== undefined) await standardParsing(options.parser);
  globalThis.__beniHostSocket = options.server === undefined ? undefined : window.WebSocket;
  // A page of this process before it may have been opened on what its build
  // wrote (`openPage`); this one has not, yet.
  globalThis.__beniPrerendered = false;
  globalThis.__beniMarks = null;
  // Node's global is every page's window here: the capture script's global
  // of a page before (docs/design/prerender.md §6.5) is not this one's.
  delete globalThis.$beni;
  prelude();
  // What escapes to Node rather than to the page's `error` event — a
  // microtask that threw — is an uncaught exception of the page all the
  // same, and a browser reports it to the page's `error` listeners: so does
  // this, which is also how the prelude records it. Installed once, for
  // whichever page is the current one.
  if (!happyDomPage.handled) {
    happyDomPage.handled = true;
    process.on("uncaughtException", (error) =>
      globalThis.dispatchEvent(new globalThis.ErrorEvent("error", { error, message: error instanceof Error ? error.message : String(error) })),
    );
    process.on("unhandledRejection", (error) => {
      const record = globalThis.__beniHarness;
      record.errors.push(record.describe(error));
    });
  }
  return {
    run: async (fn, arg) => fn(arg),
    // Nothing the page set going may run once the next page is up: its
    // timers, frames and fetches are cancelled, and what the prelude
    // replaced is Node's again.
    close: async () => {
      await window.happyDOM.abort();
      globalThis.setTimeout = nodeTimers.setTimeout;
      globalThis.clearTimeout = nodeTimers.clearTimeout;
      globalThis.setInterval = nodeTimers.setInterval;
      globalThis.clearInterval = nodeTimers.clearInterval;
      delete globalThis.performance.now;
      // Every page shares Node's global object, and a browser gives each
      // page a fresh one: so every global the page's own code set there —
      // a `--fuzz` build's `__beniFuzzSend` — goes with it. A program that
      // installs a global once, when it finds none, would otherwise find
      // the previous page's and use that page. Node's names and the
      // window's stay: the next page defines the window's again.
      for (const key of Reflect.ownKeys(globalThis)) {
        if (nodeGlobals.has(key) || Object.hasOwn(window, key)) continue;
        if (Object.getOwnPropertyDescriptor(globalThis, key)?.configurable) delete globalThis[key];
      }
    },
  };
}

// Node's timers, which the prelude replaces with the page's virtual clock.
const nodeTimers = { setTimeout: globalThis.setTimeout, clearTimeout: globalThis.clearTimeout, setInterval: globalThis.setInterval, clearInterval: globalThis.clearInterval };

// The names Node's global object has before any page: what a closing page
// leaves (`happyDomPage`'s `close`).
const nodeGlobals = new Set(Reflect.ownKeys(globalThis));

async function chromePage(endpoint) {
  const server = await serve();
  const socket = new WebSocket(endpoint);
  await new Promise((opened, failed) => {
    socket.onopen = opened;
    socket.onerror = () => failed(new Error(`cannot connect to Chrome at ${endpoint}`));
  });
  let next = 0;
  const waiting = new Map();
  const events = [];
  socket.onmessage = (message) => {
    const m = JSON.parse(message.data);
    const w = waiting.get(m.id);
    if (w === undefined) return void events.forEach((listen) => listen(m));
    waiting.delete(m.id);
    if (m.error) w.failed(new Error(`${w.method}: ${m.error.message}`));
    else w.done(m.result);
  };
  const send = (method, params = {}, sessionId = undefined) =>
    new Promise((done, failed) => {
      next += 1;
      waiting.set(next, { method, done, failed });
      socket.send(JSON.stringify({ id: next, method, params, sessionId }));
    });
  // The page's own browser context, whose proxy is the page's server with
  // no exception for the loopback interface (`<-loopback>`), so the page is
  // at `pageOrigin` while other pages run; its storage is its own too.
  const { browserContextId } = await send("Target.createBrowserContext", { disposeOnDetach: true, proxyServer: `http://127.0.0.1:${server.address().port}`, proxyBypassList: "<-loopback>" });
  const { targetId } = await send("Target.createTarget", { url: "about:blank", browserContextId });
  const { sessionId } = await send("Target.attachToTarget", { targetId, flatten: true });
  await send("Page.enable", {}, sessionId);
  // A headless target is never the focused window, so `focus()` would move
  // `document.activeElement` without firing `focus` and `blur`; emulated
  // focus makes it fire them, as happy-dom and a focused browser do.
  await send("Emulation.setFocusEmulationEnabled", { enabled: true }, sessionId);
  // `--webgpu`: the test platform's host uses Chrome's own WebGPU, not its
  // fake; it reads this before the program runs.
  if (options.webgpu) await send("Page.addScriptToEvaluateOnNewDocument", { source: "globalThis.__beniWebGpuNative = true;" }, sessionId);
  await send("Page.addScriptToEvaluateOnNewDocument", { source: `(${prelude})();` }, sessionId);
  // Helpers belong to the document, just like the prelude. Reuse their
  // compiled functions on every call; navigation installs a fresh set.
  const helpers = `const webgpuProbe = ${webgpuProbe}; const comments = ${comments}; const step = ${step}; const settle = ${settle}; const drain = ${drain}; const observe = ${observe}; const serialise = ${serialise}; const load = ${load}; const pendingRequests = ${pendingRequests}; const fiberSubscriptions = ${fiberSubscriptions}; const openPage = ${openPage}; const markPage = ${markPage}; const takenOver = ${takenOver}; const editPage = ${editPage}; const arrived = ${arrived};`;
  const pageHelpers = { webgpuProbe, step, settle, drain, observe, serialise, load, pendingRequests, fiberSubscriptions, openPage, markPage, takenOver, editPage, arrived };
  await send("Page.addScriptToEvaluateOnNewDocument", { source: `globalThis.__beniHelpers = (() => { ${helpers} return { webgpuProbe, step, settle, drain, observe, serialise, load, pendingRequests, fiberSubscriptions, openPage, markPage, takenOver, editPage, arrived }; })();` }, sessionId);
  const loaded = new Promise((done) => {
    events.push((m) => {
      if (m.sessionId === sessionId && m.method === "Page.loadEventFired") done();
    });
  });
  await send("Page.navigate", { url: pageUrl }, sessionId);
  await loaded;
  // The target opened at `about:blank`: its history begins at the page, as
  // happy-dom's does, so no traversal leaves the page's document.
  await send("Page.resetNavigationHistory", {}, sessionId);
  return {
    run: async (fn, arg) => {
      const argument = JSON.stringify(arg) ?? "";
      // The fuzzer also passes source expressions via inPage, rather than
      // one of the driver's own functions: those keep the original path.
      const expression = Object.hasOwn(pageHelpers, fn.name) && pageHelpers[fn.name] === fn
        ? `globalThis.__beniHelpers.${fn.name}(${argument})`
        : `(() => { ${helpers} return (${fn.name})(${argument}); })()`;
      const r = await send("Runtime.evaluate", { expression, awaitPromise: true, returnByValue: true }, sessionId);
      if (r.exceptionDetails) throw new Error(`${fn.name} failed in Chrome: ${r.exceptionDetails.exception?.description ?? r.exceptionDetails.text}`);
      return r.result.value;
    },
    // Half of a trusted click at a point of the page, as a user's: the
    // button (the left one, or with `right` the right one) pressed or
    // released, resolved once the renderer has handled it. Or a move to
    // the point with no button down (`mouseMoved`).
    mouse: async (type, x, y, right = false) => {
      const move = type === "mouseMoved";
      await send("Input.dispatchMouseEvent", { type, x, y, button: move ? "none" : right ? "right" : "left", buttons: type === "mousePressed" ? (right ? 2 : 1) : 0, clickCount: move ? 0 : 1 }, sessionId);
    },
    close: async () => {
      await send("Target.closeTarget", { targetId });
      await send("Target.disposeBrowserContext", { browserContextId });
      socket.close();
      server.close();
    },
  };
}

// The rest of a `press` whose first half `step` ran, `why` what it
// answered: the page settles and the button comes up — in Chrome at the
// point `step` named, as a user's would, under happy-dom as `step`
// dispatches it. Resolves to why the press failed, or null.
async function released(page, s, why) {
  if (why.up) {
    await page.run(settle);
    return page.run(step, { ...s, up: true });
  }
  await page.mouse("mousePressed", why.x, why.y, s.right);
  await page.run(settle);
  await page.mouse("mouseReleased", why.x, why.y, s.right);
  return null;
}

// One page: load `entry` into a fresh page, run the steps, and resolve to
// what a run of it alone would give — its exit code, its transcript (stdout)
// and why it failed (stderr).
async function runPage(entry, fiber, html = false) {
  entryFile = resolve(entry);
  const script = [...steps];
  const transcript = [];
  // A script that begins with `file` opens the page from a file.
  fromFile = script.length !== 0 && script[0].command === "file";
  if (fromFile) transcript.push(`-- ${script.shift().line}`);
  pageUrl = fromFile ? "file:///_page.html" : `http://${options.server ?? pageOrigin}/_page.html`;
  entryUrl = pathToFileURL(entryFile).href;
  const page = options.dom !== undefined ? await happyDomPage(options.dom) : await chromePage(options.chrome);
  // `--webgpu`: the adapter the page will have, asked for before anything
  // of the program runs. With none, no step runs, and the case is
  // `unsupported`, not failed.
  if (options.webgpu) {
    webgpuAdapter = await page.run(webgpuProbe);
    if (webgpuAdapter.startsWith("none")) {
      await page.close();
      return { code: 0, stdout: `(webgpu unsupported: ${webgpuAdapter})\n`, stderr: "", webgpu: webgpuAdapter };
    }
  }
  // The test hook goes in before anything of the program runs.
  if (fiber) await page.run(fiberSubscriptions);
  // The page the build wrote, before the setup steps and the program.
  if (html) {
    const at = script.find((s) => s.command === "url" && !s.throws);
    await page.run(openPage, readFileSync(join(dirname(entryFile), servedFile(dirname(entryFile), at === undefined ? "/" : at.text)), "utf8"));
  }

  let shown = null;
  let result = null;
  const finish = async (code, why) => {
    await page.close();
    result = {
      code,
      stdout: transcript.length === 0 ? "" : `${transcript.join("\n")}\n`,
      stderr: why === undefined ? "" : `${why}\n`,
    };
  };

  // One phase: act, let the page settle, then record what it logged and
  // what it now shows.
  const phase = async (title, act, throws = false) => {
    transcript.push(`-- ${title}`);
    const fault = await act();
    // happy-dom keeps its existing call sequence, including handshakes.
    const observed = options.chrome === undefined ? null : await page.run(observe, { throws, fault: fault !== null && fault !== undefined });
    let settled = observed === null ? await page.run(settle) : observed.settled;
    // `--wait-handshakes`: the host answers the handshake of every socket
    // before the snapshot, and the page settles again. The answer is held
    // all the same, so the page shows it only in a `socket <n> wait` step.
    if (settled && options.waitHandshakes) {
      await page.run(handshakes);
      settled = await page.run(settle);
    }
    const { log, errors } = observed ?? await page.run(drain);
    transcript.push(...log);
    // A page that did not settle fails its step, `throws` or not: the cap's
    // error is the driver's, never one the step was to make the page throw.
    if (!settled) {
      await finish(1, `${title}: the page did not settle:\n${errors.join("\n")}`);
      return false;
    }
    if (throws) {
      if (errors.length === 0) {
        await finish(1, `${title}: the step was to make the page throw, and it did not`);
        return false;
      }
      transcript.push(...errors.map((e) => `(threw: ${e.split("\n")[0]})`));
    } else if (errors.length !== 0) {
      await finish(1, `${title}: the page threw an uncaught exception:\n${errors.join("\n")}`);
      return false;
    }
    if (fault !== null && fault !== undefined) {
      await finish(1, fault);
      return false;
    }
    const dom = observed === null ? await page.run(serialise) : observed.dom;
    transcript.push(dom === shown ? "(the DOM did not change)" : dom);
    shown = dom;
    // With `--server`, the serve driver that started this page learns that
    // the step has run, from file descriptor 3, so that its next step
    // reaches the page only after this one (`tests/serve/driver.mjs`'s
    // `page-wait`).
    if (options.server !== undefined) writeSync(3, `${title}\n`);
    return true;
  };

  // The program runtime, as the entry file names it: `import { run } from
  // …`, or under `--release`, when `start` comes from the same file,
  // `import{run,start}from…`. A `--release` application is one
  // scope-hoisted file that imports no runtime (backend.md §9): the runtime
  // is inside it, and the file itself exports the runtime's `flush`.
  const runtimeImport = readFileSync(entryFile, "utf8").match(/^import ?\{ ?run ?(?:, ?start ?)?\} ?from ?"([^"]+)";$/m);
  const runtime = runtimeImport === null ? `./${basename(entry)}` : runtimeImport[1];

  // The steps before the first that is not `url` or `store` set the page
  // up: they run before the program loads, each a heading with nothing
  // under it.
  const setup = [];
  while (script.length !== 0 && (script[0].early || (setupCommands.includes(script[0].command) && script[0].command !== "file")) && !script[0].throws) setup.push(script.shift());
  let setupFault = null;
  // `fresh`: the page the build prerendered is to be mounted fresh, not
  // taken over (`takenOver`).
  let fresh = false;
  for (const s of setup) {
    transcript.push(`-- ${s.line}`);
    if (s.command === "fresh") {
      fresh = true;
      continue;
    }
    const why = await page.run(step, s);
    if (why !== null) {
      setupFault = `${s.where}: ${s.line}: ${why}`;
      break;
    }
  }
  // Every element of the page the build wrote, marked before the program
  // loads, and checked as soon as it has mounted.
  if (html) await page.run(markPage);

  // `throws load`: the program must throw while it loads.
  const loadThrows = script.length !== 0 && script[0].command === "load";
  if (loadThrows) script.shift();
  const loaded = async () => {
    const why = await page.run(load, { url: entryUrl, runtime });
    if (why !== null && why !== undefined) return why;
    return html && !loadThrows ? page.run(takenOver, fresh) : null;
  };

  if (setupFault !== null) await finish(1, setupFault);
  else if (await phase(loadThrows ? "throws load" : "load", loaded, loadThrows)) {
    let ok = true;
    for (const s of script) {
      ok = await phase(s.line, async () => {
        // A `type` step is one task per character, the page settling after
        // each but the last, which the phase settles.
        const tasks = s.command === "type" ? [...s.text].map((ch) => ({ ...s, text: ch })) : [s];
        for (const [i, t] of tasks.entries()) {
          if (i !== 0) await page.run(settle);
          let why = await page.run(step, t);
          // A `press`: the button goes down, the page settles, and it comes
          // up — in Chrome as a user's would, under happy-dom as the step
          // dispatches it.
          // A trusted move in Chrome: the mouse goes to the point, and the
          // step waits for the move's dispatch.
          if (why !== null && typeof why === "object" && why.move) {
            await page.mouse("mouseMoved", why.x, why.y);
            why = await page.run(arrived);
          } else if (why !== null && typeof why === "object") why = await released(page, t, why);
          if (why !== null) return `${s.where}: ${s.line}: ${why}`;
        }
        return null;
      }, s.throws);
      if (!ok) break;
    }
    if (ok) {
      const pending = await page.run(pendingRequests);
      if (pending.length === 0) await finish(0);
      else await finish(1, `the script ended with ${pending.length === 1 ? "request" : "requests"} ${pending.join(", ")} never answered`);
    }
  }
  return result;
}

const written = (stream, text) => new Promise((done) => (text === "" ? done() : stream.write(text, done)));

if (pages[0].report === null) {
  const r = await runPage(pages[0].entry, false);
  await written(process.stdout, r.stdout);
  await written(process.stderr, r.stderr);
  process.exit(r.code);
} else {
  for (const p of pages) {
    const r = p.fuzz ? await runFuzz(p.entry) : await runPage(p.entry, p.fiber, p.html);
    if (options.webgpu && webgpuAdapter !== null) r.webgpu = webgpuAdapter;
    writeFileSync(p.report, JSON.stringify(r));
  }
  process.exit(0);
}

// The page fuzzer on the spec at `specPath` (`fuzz.mjs`), its pages made
// here as `runPage` makes one, the program not yet loaded.
async function runFuzz(specPath) {
  const { fuzz } = await import("./fuzz.mjs");
  const open = async (entry) => {
    entryFile = resolve(entry);
    fromFile = false;
    pageUrl = `http://${pageOrigin}/_page.html`;
    entryUrl = pathToFileURL(entryFile).href;
    if (options.dom !== undefined) {
      const page = await happyDomPage(options.dom);
      // A function of the fuzzer's own is `{name, own}` (`fuzz.mjs`'s
      // `inPage`): happy-dom's page calls `own`, Chrome's reads `name`.
      return { run: (fn, arg) => page.run(fn.own ?? fn, arg), close: page.close, url: entryUrl };
    }
    const page = await chromePage(options.chrome);
    return { run: page.run, mouse: page.mouse, close: page.close, url: entryUrl };
  };
  // The steps of the fixture's script that set the page up before its
  // program loads, as `runPage` runs them: an element a program mounts at,
  // an address, a storage. A `file` page and a prerendered page's
  // `fresh` and `early` steps are the page the build wrote, which the
  // fuzzer does not open: it mounts on an empty body.
  const setup = [];
  const after = steps.slice(steps.length !== 0 && steps[0].command === "file" ? 1 : 0);
  while (after.length !== 0) {
    const s = after[0];
    if (s.early || s.throws || !setupCommands.includes(s.command)) break;
    after.shift();
    if (s.command !== "fresh" && s.command !== "file") setup.push(s);
  }
  // The steps after the setup, which an oracle's spec plays on both of its
  // builds as a sequence of their own (browser-reference.md §7.2).
  return fuzz(JSON.parse(readFileSync(specPath, "utf8")), { open, load, step, released, settle, drain, serialise, setup, script: after });
}

// `--parser=<parse5.mjs>`: under happy-dom, the tree an `insertAdjacentHTML`
// string makes, or one set as the `innerHTML` of an element other than a
// `<template>` (the box `browser-inline` parses a page's markup in), is the one the HTML standard's parser makes (§13.2.9's
// fragment parsing, by parse5, the algorithm as the standard writes it),
// built node by node into the page. happy-dom's own parser closes elements
// the standard leaves open — a `<p>` at an `</em>`'s end — so a string that a
// browser reads differently from what its compiler meant would pass under
// it: `browser-inline` leaves end tags out of its markup
// (docs/design/browser-inline.md §8.2), and the page then shows the tree a
// browser builds. Chrome needs none of this.
async function standardParsing(parserPath) {
  const { parseFragment, defaultTreeAdapter } = await import(pathToFileURL(resolve(parserPath)).href);
  const html = "http://www.w3.org/1999/xhtml";
  const build = (doc, node) => {
    if (node.nodeName === "#text") return doc.createTextNode(node.value);
    if (node.nodeName === "#comment") return doc.createComment(node.data);
    const el = doc.createElementNS(node.namespaceURI, node.tagName);
    for (const a of node.attrs) el.setAttribute(a.prefix ? `${a.prefix}:${a.name}` : a.name, a.value);
    const into = node.tagName === "template" && node.namespaceURI === html ? el.content : el;
    for (const c of (node.tagName === "template" ? node.content : node).childNodes) into.appendChild(build(doc, c));
    return el;
  };
  // `openPage`'s parser: the page's `<body>` element, its start tag to its
  // end tag, parsed where the standard parses it, below `<html>`.
  globalThis.__beniParseBody = (text) => {
    const root = parseFragment(defaultTreeAdapter.createElement("html", html, []), text);
    return build(globalThis.document, root.childNodes.find((n) => n.tagName === "body"));
  };
  // `text` parsed where `context` is, as a fragment of its document.
  const parsed = (context, text) => {
    const ctx = defaultTreeAdapter.createElement(context.localName, context.namespaceURI ?? html, []);
    const frag = context.ownerDocument.createDocumentFragment();
    for (const c of parseFragment(ctx, String(text)).childNodes) frag.appendChild(build(context.ownerDocument, c));
    return frag;
  };
  const proto = globalThis.Element.prototype;
  const inner = Object.getOwnPropertyDescriptor(proto, "innerHTML");
  Object.defineProperty(proto, "innerHTML", {
    ...inner,
    set(text) {
      if (this.localName === "template") return inner.set.call(this, text);
      this.replaceChildren(parsed(this, text ?? ""));
    },
  });
  const own = proto.insertAdjacentHTML;
  proto.insertAdjacentHTML = function (position, text) {
    const where = String(position).toLowerCase();
    const context = where === "beforeend" || where === "afterbegin" ? this : this.parentNode;
    if (context === null || context.nodeType !== 1) return own.call(this, position, text);
    const frag = parsed(context, text);
    if (where === "beforeend") this.appendChild(frag);
    else if (where === "afterbegin") this.insertBefore(frag, this.firstChild);
    else if (where === "beforebegin") this.parentNode.insertBefore(frag, this);
    else if (where === "afterend") this.parentNode.insertBefore(frag, this.nextSibling);
    else return own.call(this, position, text);
  };
}
