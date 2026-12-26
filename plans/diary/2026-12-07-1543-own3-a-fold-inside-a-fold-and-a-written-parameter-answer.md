## 2026-12-07 15:43 CET — own3: a fold inside a fold, and a write of a function parameter's answer (#2570, #2550)

**What I did**

- Took the two E3 rows of research 166 §5.1 that are in `bench/corpus/NotesApp`.
- **NotesApp 261:11** (#2570), `allTags`: a `Dict.update` in a `Set.foldl` in a `List.foldl`.
  The callback answers the answer of its captured `count`, which the inner `Set.foldl` hands
  back to `count`. `passesOn` refused any hand-off of that answer to a function. The program is
  safe: each run consumes what it is handed. New rule (kernel §6 rule 8, *A fold inside the
  function*): the hand-off back to the same function passes, where that function's own contract
  keeps the parameter nowhere (`keepsParam`: no escape, no cell, not handed on). Commit
  3b8690b3ec.
- **NotesApp 199:58** (#2550), `editNote`: `{ edited | updatedAt = model.now }` of
  `edited = f (Record.copy note)`. A write of the answer of a function parameter was always
  refused `call`. The program is safe: every function handed there answers the copy it gets.
  New rule (kernel §6 rule 8, *A write of what a function parameter answers*, and §5 test 1):
  the write sets the draft's `ans_own`, so the caller that knows the function judges that its
  answer is its own, as for a fold's callback (`asksOwnAnswer`). This is v1's `need owned`
  (`ownership-checker.md` §31.5) in v3's terms. Commit 9709328bf3.
- Fixtures: `run/FoldInsideCallback` + `Live`, `run/ParamAnswerWritten` + `Live` (five
  other holders), `browser/inline/RecordParamAnswerWritten` + `Live`.
- Filed what stays: #2819 (`List.foldl` in a fold through a captured function, `nonlinear`
  through the fold's type variable), #2820 (a call's answer read later when the call wrote a
  cell it made through the caller's function), #2821 (`ans_own` asks every entry, not the
  written ones).

**Evidence**

- `zig build gates`: exit 0 (no filter; the first run failed on three `check/bad/inline` `.diag` goldens whose refusal moved from the write to the caller that hands the function; each program is still refused, re-blessed).
- v3 dumps of 3008 roots, before and after: no line went from accepted to refused. Real
  roots: only `bench/corpus` changed. 199:58 is accepted, 261:11 has no refused line, and 32
  new lines at the callers of `editSelected`/`editNote` are accepted. One new refused line,
  115:19 `…notes[*].tags#Set.0` (`disjoint`), is at a position that was already refused for
  the history's real sharing (E4); it comes from #2821.
- Ledger (`--checkers=v1,v3 --roots=real`): 310 of v1's 319 list writes accepted, unchanged;
  v3 refusals with no v1 line 13 → 12.
- `run.mjs --mode=both`: `folds-callbacks` 30 300 (6 421 SAME, 23 879 REFUSED), `handed-back` 2 592 (all REFUSED), `dicts` 7 164 (971 SAME, 6 193 REFUSED), every `browser/inline` page 464 (436 SAME, 28 REFUSED). 0 faults.
- v3 time of `bench/corpus` (LLVM ReleaseSafe, best of 5): 84.4 ms → 84.1 ms.
- One adversarial Opus reviewer, about 215 programs as live/dead twins through the oracle:
  no hole. Precision losses it found: a function held in a value that answers its parameter
  (its call is unknown code's), #2820's later read, composition of two function parameters,
  and the conflation of `g`'s runs into one answer source.

**What I learned**

- The fold rule and the new write rule are one question: "is the function's answer its own?"
  `Fn.ans_own` already carried it to the caller; the write only had to ask it.
- A ground is not only a label: `finishDemands` reads `g != .param` for a send's command
  site. Changing `ownGround` for every answer atom moved send lines' grounds; the ground is
  now set only for a non-supply write of an answer.
- The lock queue, not the compiler, was most of the wall time (each gates run waited 10 to
  20 minutes).
