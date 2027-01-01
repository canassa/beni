## 2027-01-01 00:57 CET — A function JavaScript calls cannot wait

**What I did.** Closed #3373 with the manager's split of the trusted `Js` surface. A `foreign`
whose type variable occurs once (`Js.from`, the argument lists of `Js.call` and `Js.apply`,
`Js.array`, a platform's own `foreign`) now demands `sync` of every function its argument is or
holds at the use. The new `Js.fromSuspending` is `from` for what the fiber runtime runs and makes
no demand; `Task`'s fiber work, stack frames and finalisers and `Hosted.job`/`tap` moved to it.
The cloudflare platform's two request entry points enter their scheduler with the new
`Task.withSchedulerFromHost`, which cannot suspend with no fiber running. Spec: `boundary.md` §4.2
*A function JavaScript calls cannot wait*, `transparent-effects-proposal.md` §15.2 item 8.
Fixture: `build/bad/JsFromSuspending` (on master it built and printed `0`, `0`, `0`).

**What I learned.**
- Lane cell467's spike put the demand on every erasure, marks included. A mark is how a beni
  declaration that erases its own parameter publishes the erasure, and core's `List.cons`,
  `Ref.make`, `Dict` and others erase their elements with `Js.from x` to store them. With the
  demand on marks, a list or `Ref` of functions that wait was refused (15 `run/` programs). So the
  demand reads only a `foreign`'s use, at its instantiated type; a mark carries none.
- The interface dump shows a demand only on a written function type, so a demand on a type
  variable is invisible there. Checking every `run/` program on both binaries found what the dump
  diff missed.
- `Js.maySuspend : f → bool` is an erasure too, so `Cmd.perform`'s question about its body was a
  demand on the body until it was exempted.
- The gates found one more fiber site: the cloudflare `Object.define` hands its handler record
  through `Js.from`, and the object's runtime runs `request` in a fiber. It is
  `Js.fromSuspending` now; `tick` keeps its written `sync`. And `Inline.loadRows`'s `rawOf`,
  called by `Array.prototype.map`, is `sync` now, which moved ten `emit/release/inline` goldens
  by one `return null`.
- The review found that a list or object a `Js` call writes in place (checker-v2.md §30) is
  typed against a variable of its own, so `Js.call xs "forEach" [ λv → … ]` escaped the demand;
  that variable gets it now. And `Worker.Object.define`'s `restore`, which §9.12 lets wait, went
  through `Js.from` beside the handlers: it is `Js.fromSuspending` too. A foreign bound to a local
  name, and a nominal type with no argument, still escape (#3533).
