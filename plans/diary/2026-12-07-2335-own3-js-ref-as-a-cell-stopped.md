## 2026-12-07 23:35 CET — own3: Js.Ref as a cell for v3 (#969, stopped)

**What I did**

- Declared `Js.Ref` a cell for v3 alone, as the owner decided on #969: a type word `box`
  (`Bir.OwnKind.box`, read as a cell only where `Groups.Input.box_cells` is set, which only v3
  sets) and three v3-column words `boxnew`, `boxread`, `boxwrite` (`Ast.OwnWord3`) that v3 reads
  as `Ref.make`'s, `Ref.get`'s and `Ref.set`'s rows (`Check.v3Words`). v1 and v2 read nothing
  new. Kernel §13 item 14 drafted; a lowering check (`own_box_word`) with
  `check/bad/core/MisplacedBoxWord`; `run/JsRefCell` and `run/JsRefCellLive` on a probe platform.
- The target row is won: `Http` 1082:23 is accepted. Not pushed: two blockers, below. The patch
  is kept beside the lane's TIME.md for whoever resumes it.

**What I learned**

- **Blocker 1, a real regression.** `platforms/browser` `Browser` 270:13 (the `view` lambda of
  `host`) is newly refused: it stores `p.settle`'s answer in the `model` box and, after a switch
  point, hands the stored model to `p.settle` again, which may write it in place, and the lambda
  goes to JavaScript (`storesParked`, kernel §13 item 12). This is the runtime implementing the
  entry protocol (rule 13), safe by that protocol only. Its refusal is a platform `value` line
  of cause `call`, so `Enforce`'s `kept_writer` makes it stop every v3-enforced build on
  `browser`: real programs `examples/steer`, `examples/sternhalma` and `examples/chat/page`
  (browser-tea) build under `--ownership=v3 --ownership-everywhere` before and fail after, and
  the `browser/dom/*.sanitize-lists-v3` pages would fail the gates. Winning it needs a decision:
  narrow `kept_writer` to its stated case (a platform value that is or keeps a writer that runs
  in place), or teach v3 that `host`'s record is the entry's (a `platforms/browser` change, out
  of this lane's scope).
- **Blocker 2, a work limit.** With the `Js.Ref` fields of `core/Schema`'s cell records
  followed, `Schema.shapeOf` exceeds its work allowance (8 726 528 units). A limited module
  publishes no contract, so every import of `Schema` reads it as unknown code: that is all 12
  fixture lines that move (`Schema*`, `DecodedRunInPlace`, `PtsLiveSiteOrder`,
  `ShapeRecordNames`, and `SchemaViaWrites`' line). They are safe programs; the fix is the
  walk's cost on recursive types with cells, not a copy.
- v3 dumps of 3021 roots: 1 line refused → accepted (`Http` 1082:23), 12 accepted → refused
  (all blocker 2), one new refusal (blocker 1). Ledger (`--checkers=v1,v3 --roots=real`): 310 of
  319 before and after; `Http` 1082:23 leaves the list, `Browser` 270:13 joins it.
- The ownership-roots `core` root reads `core/` from the working tree: a "before" dump taken
  while `core/` is being edited is of the edited sources. Take it from a clean export.
