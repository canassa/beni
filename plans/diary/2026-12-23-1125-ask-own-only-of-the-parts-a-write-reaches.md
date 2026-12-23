## 2026-12-23 11:25 CET — ask own only of the parts a write reaches

**What I did.** Lane tri370, #2821. A frame that writes what one of its function values answers sets
`Fn.ans_own`, and the caller that knows the function judged every entry of its answer. The draft now
carries `ans_own_at`: the written entry, each entry above it, and each below a wide one; the caller
asks only those (`askOwn`, `askOwnFrom`, `askedAt` in `src/own/Frame.zig`; `Contract.Fn.ans_own_at`,
joined like `ans_escapes_at`; block version 13). Kernel §6 rule 8, *The entries the write reaches*.
`run/ParamAnswerWrittenEntry` (a push onto `items` and a write of `n`, each beside a `tags` the caller
still reads: accepted, SAME under the sanitiser) and its live twin (refused). Generator
`bench/ownership-sweeps/answer-entries.mjs`, 360 programs.

**What I learned.** Over every root of `bench/ownership-roots.mjs`, the only verdict that changes is
`bench/corpus`'s `NotesApp` 116:19, rejected → gone; the other changes are accepted lines of questions
no longer asked (the `tags` of `editSelected`'s notes, a `GZ` list in `SanitiserLevelCallerNeed`) and
`update`'s summary dropping its `notes[*].tags#Set.0 W`. The generator under `--records-in-place
--sanitize-records`: base 216 REFUSED / 144 SAME, fix 108 REFUSED / 252 SAME, 108 REFUSED → SAME, none
the other way, no TRAP, DIFF or CRASH. A read of the call's answer in the same body is still a later
read of the written cell (#2820), so the fixture's record case answers its call from a helper.
`ownership/RecordFieldSets` moves too, a field set one: `modOpen` writes the `x` of what its function
answers, so `readsOpen`'s later read of `y` no longer refuses the call, and its golden is blessed (a
node build of the three functions prints the same plain and under `--records-in-place
--sanitize-records`). The draft is a slice longer, so the table of what a walk holds counts it at 184
bytes.
