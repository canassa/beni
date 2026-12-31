## 2026-12-30 15:54 CET — thunk reads: their own file, and the review answered

**What I did.** On #3377 (draft, part of #2834), CI's `tests` job failed on
three rules of mine:
- `Effects.zig` went over the 1 500-line cap.
- The read index was a hash map keyed by a dense id.
- The iface test's "non-bit" word was bit 1, which is now `eval_impure`.

The thunk reads moved to `src/check/ThunkReads.zig`, in an instruction column
that is allocated at a module's first read. The check rules list the file,
and checker-v2's cap note records the move. The local gates then found four
fixture files that were not formatted, and a `.beni-cache` that my probe
builds had left under `tests/corpus/run/`. With those fixed, the gates pass
on `f1aa05fd4d`. I answered all ten review findings on the PR. #3374 (rule
3's fixing of a thunk) still blocks the draft.

**What I learned.** A probe built inside the worktree's corpus leaves a
`.beni-cache` there, and the corpus then takes it for a fixture. Build
probes into scratch only. The Chrome job's `ImportFinally` failure on this
branch is not from the change: its release build is byte-identical to the
base's.
