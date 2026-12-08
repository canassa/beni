## 2026-12-03 13:20 CET — a `For` needs a key unless its items are simple values

**What I did**

- Built the owner's decision on #2504 (2026-12-03): `keyed` is mandatory on a `For` whose items
  are not `String`, `Int`, `Float`, `Char`, `Bool` or `Order`. With no `keyed` it is `unkeyed_for`,
  promoted from `warning` to `error`; with bare `keyed` or `keyed={True}` it is the new
  `for_keyed_by_reference` (appended). By key and by position are what is left, and both messages
  name them in plain words and keep the `keyed={.id}` hint. The rule holds in every package and on
  every platform: it is the checker's `item` obligation, no longer gated by the root package or by
  `informational`.
- Why two codes, not one: `unkeyed_for` already says "no `keyed`" exactly, and a tool that routes
  on it keeps working; "by reference" over records needs another sentence, so it has its own code.
- Specified first: `language.md` §11.9 (table, rule, the paragraph that made it a warning, the
  catalogue lines), `checker-v2.md` §25.4/§25.7/§25.9, `boundary.md` §9.4.4 and the known-breach
  list, `backend.md` §15, `browser-inline.md`, `frontend.md` §9.7; `skills/beni/references/markup.md`.
- Corpus: `run/MarkupFor` keyed its rows `keyed={.id}` (SSR output is the same in every mode);
  `check/good/markup/UnkeyedFor` now shows what is accepted; `UnkeyedForHint` became
  `check/bad/markup/UnkeyedFor*` and `KeyedTrue*`. `cache_test` replays the
  `raw_markup_attribute` warning now, and `iface_test` dumps a `for key` form.
- The by-reference runtime paths stay: they serve `String`, `Int` and the other simple items. Over a
  record or a list they are unreachable now.

**What I learned**

- Only one corpus program (`run/MarkupFor`) keyed by reference over records: the pages were already
  written by key or by position. The interim refusal of #2732 is not on master, so there was
  nothing to turn into this rule.
- A type variable that is not `number` is refused too: at a use it may be a record.
