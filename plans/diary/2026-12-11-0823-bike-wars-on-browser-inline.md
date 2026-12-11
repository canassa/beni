## 2026-12-11 08:23 CET — Bike Wars on browser-inline (B5)

**What I did**

- Lifted the limits Bike Wars stopped at on `browser-inline`, each specified first:
  a markup `let` that code reads is an A1 markup value (`browser-inline.md` §8.2,
  `MarkupTree.findValueLets`); an `update` of another module is called with the whole
  message for a key of several steps (§8.4, `Lower.directArmFields`); and a tag fact on an
  argument that is an `Alt` is read off its alternatives under Γ, or replaced by the one
  alternative's facts (`write-sets.md` §4.2, `Writes.altFact`).
- Ported the example: `beni.json` names `browser-inline`, `browser/tea/BikeWars` copied to
  `browser/inline/BikeWars` with its goldens unchanged, ledger `moved`, `PORTING.md` and the
  skill's markup text updated.
- New pages `MarkupLetInList`, `MarkupLetOtherModule`, `UpdateOtherModule`,
  `WithDefaultOfMap`; `build/bad/inline/MarkupLetArgument` and `MarkupLetRead` withdrawn into
  pages. Each transcript was compared with `browser-tea`'s of the same source (temporary
  `tea/` copies, removed), and each source was refused by a master-equivalent binary.

**What I learned**

- The brief named two limits; lifting the `update` one exposed a third, in the write-set pass:
  `Maybe.withDefault (Maybe.map m f) model` lost precision for the `Nothing` key, but only when
  the `case` sat in a helper whose summary is computed before any key. Deciding the fact from
  the alternatives was not enough there; the summary has no key fact yet. Replacing it by the
  one satisfying alternative's facts carries the condition up to where the key's fact is known.
- Conduit's `{Article.link article summary}` was the same cause as `translucentRect`. Conduit
  still stops at its ownership refusals (v1, Q1) and, under v2, at `Tea.application`'s `init`
  command (class 4).
- The shared lock queue made each one-shot build wait 10 to 25 minutes; a `timeout 1500` on a
  queued build expired once with nothing built, which looked like a green build.
- The adversarial review found two defects the first version had, both now fixed with a page:
  `subst`'s memo is keyed by the instantiation alone, so a term narrowed under one
  alternative's facts leaked to the same term outside it and a key lost a write
  (`WriteSetAltMemo`; Conduit's write-set dump gains nine reads, loses none), and a
  markup-value `let` of a `view` ran as a statement in every binding function and handler
  (`MarkupLetLogOnce`), because `movedLets` skipped every markup `let`.
