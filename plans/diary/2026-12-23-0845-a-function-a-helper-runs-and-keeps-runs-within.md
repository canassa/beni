## 2026-12-23 08:45 CET — A function a helper runs and keeps runs within the call

**What I did**

Issue #3108 asked why the `Err` runs of `Http.Server.open` give
`listenWith` a `runs-on` that the whole-body walk does not. The `runs-on`
in the dump is the contract's bit, not the bit of a function. It comes from
the pessimistic rule for held functions. In the `Err` runs, `handler` and
`upgrade` are not touched, so the walk counts them as run within `open`'s
call. In the whole body they escape into the fiber that `serve` runs, so no
bit is correct there. This is a precision cost of the arm, and #3093 lists
it now.

Under the question there was a real hole. `runsWithin` returns null where a
holder loses or keeps the function. But such a holder can also run the
function within the call: `both g = (g ⊤; Task.spawn g)`. So
`both masker` revoked no writer and set no `Contract.runs_on`. A writer that
a frame started before the call was accepted, and in a mask its throw would
leave the frame reading a half-written cell.

The fix adds a new fact to a contract's `Fn`, `within`: the owner runs the
function within the call. Its body calls it, or every holder on the way
runs it within (`runWithin`). A caller reads it in `ranWithin`, which is
`runsWithin` with one change: a holder that loses or keeps the function
still counts where its `within` says so. That reading replaces
`runsWithin` where a run within the call matters: `flowCode`,
`flowUnknown`, `defaultParams`, and `flowDraft`'s window bits. Kernel §13
item 12 (d), *In the frame*, is amended. A block is version 12.

**What I learned**

- On a shipped page platform the entry rule (#2695) hides the hole. A
  writer that the call does not revoke makes the frame host a writer, and
  every entry refuses a hosting function. On `node`, a throw in a fiber ends
  the process. So the evidence is the verdict and the contract, not a trap.
  `ownership/RunsWithinKept` pins the contract and `run/CellRunsWithinKept`
  pins the verdict.
- The first form of `within` was "`ranWithin` is not null", and it
  counted a function the body does not touch, because a holder that does
  nothing with it is not one that loses it. That gave a recursive
  declaration `within` in its first round (`loop` in `Http.Server`, which
  only runs `handler` under `Task.spawnIn`), and `listen` got `within`
  from `open`'s `Err` arm. `Server.listen`'s callers then got a false
  `runs-on`. The published fact must ask for a run: each holder has
  `within`, or calls the function and neither loses nor keeps it.
- The first round also missed a helper that only hands the function on
  (`callTwice g = callSpawn g`). Its draft is lost there, and `flowDraft`
  returns before the facts of a kept draft. `within` goes above that
  return.
