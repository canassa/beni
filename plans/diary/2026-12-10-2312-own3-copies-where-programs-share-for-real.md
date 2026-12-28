## 2026-12-10 23:12 CET — own3: copies where programs share for real

**What I did**

- #2885, E4 of research 166: each v3 refusal of a real program or a positive fixture was judged
  against the program. Where the program writes a value that another holder still reads, it now
  takes the copy the message names, at the write; a top-level default record became a function
  (`ownership-checker.md` §30.7 O1).
- `cloudflare`'s `Worker.Object.none` is `none : ⊤ → Handlers state msg`; every
  `{ Object.none | … }` is `{ Object.none ⊤ | … }` (19 workers programs, the skill, `boundary.md`
  §9.12 with an amendment). The 21 `update Worker.Object.none` lines are gone.
- `bench/corpus` `NotesApp`: `Dict.copy` before `NewNote`'s insert and `Delete`'s remove, a
  `copyNotes` step between `pushHistory` and `TogglePin`'s `editNote`, and `Set.copy` of a note's
  `tags` in `AddTag`/`RemoveTag` (the reviewer's find: `Record.copy` is shallow, so the history and
  the notes hold the same `tags`). 4 refused lines became 1.
- Fixtures: `run/` `CoreDictRest`, `CoreSetRest`, `CoreListFractionalIndex`, `FamilyFunctionRun`,
  `JsonDerivedValues`, `LetValuePolymorphism` (2 of 4), `ListPersistence` (`Dict.copy` of the
  model's `items`), `MarkdownLimits` and `ChildProcessInputFaults` (default records as functions);
  `repkeys/TopLevel` (2 of 3), `emit/release/app/SpecRecordLambdaUpdate`,
  `check/good/AliasAcrossModules` (`origin ⊤`), `workers/ObjectWake` (its 404 arm hands the old
  state back).
- v3 dumps of all 3 100 roots: refused lines 3 958 → 3 861, roots with one 647 → 628, no line from
  accepted to refused (7 lines only moved columns). Ledger (`--roots=real`): v3 rejected 42 → 39.
  Every changed runnable program prints what it printed, plain and in place.

**What I learned**

- A line v3 refuses is often real sharing that the message does not quite name: `NotesApp`'s
  undo history shares each note's `tags` through two shallow copies, and v3 refused only the one
  call where the shared `Set` reached a writing callee. Read the program's whole lifetime of the
  value, not only the line.
- `Record.copy` hides an alias in an inferred type (`{ x : Int, y : Int }`, not `Point`); where a
  golden shows the alias, a function (`origin ⊤`) keeps it.
- A bare `Object.none` passed as an argument becomes `(Object.none ⊤)`: with no currying a missing
  pair of parentheses is a TOO MANY ARGS error, which the dump's exit code caught.
- Left refused on purpose, each listed in #2885: imprecisions (NotesApp 116:19, the workers
  handlers given to `Object.define`, v3's missing hoists in `RecordHoistValues`/`RecordInPlaceValues`,
  the designed-safe twins), fixtures that show a refusal, single reads of a top-level value, and
  `browser-base`'s default records (#2888).
