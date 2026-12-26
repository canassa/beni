## 2026-12-09 02:01 CET — own3: a bit that an issue asked for refused safe programs

Worker `own3-speed`, PR #2846 (issue #2743). This entry adds to the entry of 00:57.

**What I did**

- Took the adversarial review. Its one finding was against the second part of the issue: with
  `runs_on` in the fallback of `Mod.edgeEffect` for a derived method with no published fact, a
  comparison of two values of a type whose module published no fact is refused. A platform module
  past the layout limit is such a module (no error is reported for it). The base accepted
  `Red < Green` on its type, and the head refused it; with the comparison in a platform module,
  each application of the platform failed, and none could correct it.
- Took the bit out again, wrote the reason into the kernel text and beside the line, and made the
  reviewer's program a test (a platform of four files and an application of one line). It fails
  with the bit and passes without it.

**What I learned**

- "Each other fallback sets both bits" is not a reason to set a bit. The fallback for a derived
  method differs for a cause: a derived method calls only `eq` and `compare`, and neither may
  suspend, so it cannot park a fiber. Ask what a bit means for the code in question before it is
  made the same as its neighbours.
- The dumps of all ownership roots were equal with the bit, and that proved nothing: no root has a
  platform module past a limit, so no root reached the fallback. Equal dumps say that the corpus
  does not reach a change, not that the change is safe. The reviewer injected a comparison of such
  a type into 1 901 corpus programs, and refused lines went from 9 219 to 33 338.
- A pessimistic bit is not free. "It can only refuse more" was my own sentence in the pull
  request, and the rule of this lane is that a safe program is never newly refused.
- A chain of `git add` and `git commit` with `&&` stops at the first commit that has nothing to
  commit. An earlier `git add` had staged all three files, so the first commit took them all and
  the rest of the chain did not run. Look at `git status` before a commit of a part.
