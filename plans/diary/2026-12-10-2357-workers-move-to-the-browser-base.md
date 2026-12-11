## 2026-12-10 23:57 CET — Workers move to the browser base (A9, #2794)

**What I did**

- Moved `Browser.Worker`, `Browser.WorkerStream`, `Browser.WorkerRuntime`, `Browser.WorkerWire`
  and the `entryKinds` row from `platforms/browser/` to `platforms/browser-base/`. `browser` and
  `browser-inline` re-export the two public modules; `browser-tea` gets them through `browser`.
  Spec first: dated amendments of `workers.md` §1, `workers-api.md` §1 and
  `browser-capability-base.md` §3.
- `Worker.options` is now `Worker.options ⊤`. On `browser-inline` records are written in place,
  and every worker page was refused with `top_level_record_changed`: the programs update the
  top-level record, and `open` itself updated the record it was handed. The decided rule for a
  top-level record is a function; `open` now builds a record of its own.
- Copied 51 of the 54 `browser/managed/` pages to `browser/inline/Worker*`, `Browser.hosted`
  written `Tea.element` with a `Cmd.perform` body. Three stay blocked: `LayeredDefectHook` (C3,
  a platform that hosts a program through `Rt.run`), `PolicyMarkupPage` (A8, Trusted Types),
  `MixedWire` (C3, a v1 refusal that v2 and v3 do not make).
- Re-based the four `build/bad/dedicated/` projects and `RealmHostedHostSafe` where they are; the
  ledger's `moved` may now name the item itself, and the check holds that it names no old
  platform.

**What I learned**

- The happy-dom gates cannot see a worker page: they build both builds and fuzz them, and only
  Chrome runs the page. The Chrome run found the one real loss of the move: the emitter's
  bridge handed `Browser.Worker` the runtime's `stop`, which on `browser-inline` is the unmount.
  A worker's defect emptied the page. The bridge now names `workerStop`/`workerStopped`.
- The gates lock was the long pole of the session: most of the wall time was waiting for it.
