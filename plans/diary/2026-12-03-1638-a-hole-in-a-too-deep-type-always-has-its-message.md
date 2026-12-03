## 2026-12-03 16:38 CET — a hole in a too-deep type always has its message

**What I did**

- Continued the work on issue #2124 after the review of pull request #2722
  and after the owner's answer. The owner keeps the readable part of a
  too-deep type, with two conditions: the hole is `err`, so no message comes
  from it, and a type with a hole never reaches an interface or emitted code
  without its `nesting_too_deep`.
- Tested the two conditions, and they failed, on master and on the branch.
  The case is a private constructor that nothing calls, with an argument
  too deep to read (`type T = A (A256 Int) | B Int`). No reader reported
  its depth. With `pub one : T` and the body `B 1`, `check` gave no message
  and `build --library` wrote `Main.mjs`. With `a == b` on `T`, the one
  message was `not_equatable`, in the module and in an importer. That
  message is false: 250 levels deep, the same type supports `==`.
- Saw that #2723 (the type published `no_function`) is the same defect. A
  hole reached the record and no message said so. The gate change of the
  first review round removed one symptom only.
- Wrote the rule first (`checker-v2.md` §7.4, *Amended 2026-12-03*): P2
  reads the arguments of each constructor one time, and a reading that runs
  out of depth is `nesting_too_deep` at the declaration of the type
  (`Module.noteDeepCtors`). The derived contexts answer `poisoned` for such
  a type and not `absent_other`, so no `not_equatable` follows. §11.4's
  gate answers no, so the record has no `no_function`.
- Compared master with the change on 28 forms at 8 depths from 250 to 262.
  143 of the 224 runs are equal byte for byte. 45 lose the one mismatch of
  the first amendment. 51 gain the depth message at a declaration, and 26
  of those lose their `not_equatable`. No run loses a `nesting_too_deep`.
  At 300 and 600 levels each form ends.
- Moved `check/good/AliasDiamondTooDeepUnused` to `check/bad`. Added
  `check/bad/TooDeepCtorNoFollowOn`, 256 levels deep. Wrote the black-box
  scenario "a constructor too deep to read has one message, at its type,
  and nothing follows from the hole": two modules, the record and the
  build. Each test is red with its part of the fix set aside.
- Measured the cost of the new pass on `bench/corpus` (Debug,
  instructions): 1 496.0 M before and 1 495.7 M after.

**What I learned**

- A fixture that holds "the behaviour of today" can hold a defect.
  `check/good/AliasDiamondTooDeepUnused` held "no message for a private
  constructor that nothing calls", because the issue said so. The owner's
  rule showed that this was the defect. Before you pin a behaviour, ask
  which guarantee it gives.
- The question "who reports this hole?" finds the root. The question "who
  concludes wrongly from this hole?" finds one reader at a time. I fixed
  the gate first, and two more readers had the same hole.
- Three comments said that the depth message of a constructor "is P4's".
  P4 reports a constructor only where the program uses it. A comment that
  names a different phase as the reporter is a claim. Test it with the
  program where that phase does nothing.
- A clean `check` is not the last observation. The same program was built,
  and only `build` showed that a type with a hole reached JavaScript.
- A reader of one constructor runs out of depth where a reader of the
  whole type does, and in more places: the memo entries of the earlier
  constructors only remove expansions. So one pass with a reader for each
  constructor covers each later reader of the type.
- The constructor of a record alias is in `bir.ctors`. A public record
  alias too deep to read had the depth message at its declaration, from
  `Publish`. A pass over all constructors gives a private one the same
  message. The comparison of 224 runs showed it; I did not expect it.
- A status for this case was there: `Contexts.Status.poisoned`, made on
  2026-09-28 for a payload that is `err` with its message. Read the list of
  statuses before you choose `absent`.
- `Contexts.zig` was at 1 500 lines, the limit of `checker-v2.md` §19.1.
  Three new comment lines made the gates red (`rules_test.zig`). Look at
  `wc -l` before you add lines to a file of `src/check`.
