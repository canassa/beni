## 2026-12-06 22:39 CET — ask each part of a fold's answer, not only its entry

**What I did**

- Took #2770: v3 accepted a fold whose callback put one captured list at two places of its
  accumulator over two runs, split it with `[ u, v ]` and wrote one part; in place the other part
  changed too.
- Found the cause by tracing `answerOwn`: its memo (`Seen`) keyed a question by the holder's
  answer entry alone. A fold's accumulator is one wide entry (a type variable), so the question for
  `.0[*]`, asked when a run moved an item of `.0` to a written `.1`, read as in work once `.1`
  was asked, and was never checked. Neither of the issue's two directions was needed: the existing
  chain refuses the captured cell (and `dup` refuses a repeated input item) once it is asked.
- Kernel first: §6 rule 8, *A question in work is one part of the answer*, and a sentence in §4.4
  on a parameter the holder feeds back. Then the key: `(entry, part asked, deep)`.
- The manager asked for the record form: it was live in `browser-inline`'s shipped build, which
  writes records in place where v3 accepts (`5 5` against `5 0`). The same fix closes it.
- Fixtures: `run/FoldCaptureComesBackLive` (ten shapes: `List.foldl`, `foldr`, `Dict.foldl`,
  `Dict.foldr`, a fold the program writes, a constructor accumulator, input items `[ c, c, … ]`,
  a parameter, `List.repeat`, and no pattern at all) and its dead twin `run/FoldCaptureComesBack`;
  `browser/inline/RecordFoldCaptureLive` and its dead twin `RecordFoldCapture`.
- Evidence: gates exit 0. Dumps of 2966 roots: only the two new fixtures change. Ledger
  (v1,v3, real roots) identical: 310 of 319, 13. Verdicts of 42 345 sweep and corpus programs before
  and after: one change, the live fixture. `run.mjs --mode=both` on `folds-callbacks`,
  `handed-back`, `dicts` and the 448 `browser/inline` pages: 0 faults.
- One adversarial Opus reviewer, about 60 probes: no hole. Two unconfirmed leads went to #2771.

**What I learned**

- A memo of a greatest fixed point is sound only when its key is the whole question. A wide entry
  of the holder's layout hides many questions behind one key.
- Running `beni build` inside `tests/corpus/` leaves a `.beni-cache` there that the corpus then
  reads as a fixture and fails; build into a scratch directory.
