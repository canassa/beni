## 2026-12-30 13:37 CET — Browser.WorkerGlobal, and entry records in the realm check

**What I did**

- Added the public module `Browser.WorkerGlobal` (#2221) to `platforms/browser-base`:
  `location` and `navigator`, each a new record for each call. The contract is `workers.md` §6,
  *A worker's own location and navigator*; the signatures were already in `workers-api.md` §5.
- Fixed #3390: on `browser-inline`, a page could call a worker-only native operation from
  `init`, `update` or a command body. `Realms.entries` now gives an `entry` record parameter
  the rule that a `foreign`'s parameter has.
- Fixtures: `browser/inline/WorkerGlobals` (Chrome), and `build/bad/inline/` `RealmUpdate`,
  `RealmCommand`, `WorkerLocationInPage` and `WorkerNavigatorInPage`.

**What I learned**

- A page has a `location` and a `navigator` too, so the allow-list of worker globals cannot
  refuse a page's use. Only the realm bound of a native operation can. The two functions call
  `WorkerGlobalScope.self` for that bound.
- The realm check read the body of `Tea.sandbox`, and on `browser-inline` that body only throws.
  The refused fixture found it: the program built. The older fixtures use a test platform whose
  `program` is a `foreign`, so they could not see it.
- `navigator.languages` is a frozen array. The module copies it with `List.copy`, so a caller may
  append to its own list. A copy with `Array.from` over `Js` was not enough: the ownership checker
  does not know that a `Js` answer is new, and it refused the append.
- `tests/corpus/workers/` is the Cloudflare corpus. A browser worker's page goes in
  `tests/corpus/browser/`, and only headless Chrome runs it.
