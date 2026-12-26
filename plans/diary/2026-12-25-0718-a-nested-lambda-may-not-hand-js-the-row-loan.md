## 2026-12-25 07:18 CET — a nested lambda may not hand JavaScript the row's loan

**What I did.** Lane fix386, #3178 (PR #3179 into `ownership-v2-design-review`, part of #2585). A
worded row handed `Js.finally`, `Js.pure` or `Js.each` a lambda that handed a wordless `foreign`
a lambda keeping a value of a cell's contents; the foreign ran it after the row's park, and the plain
and release builds printed `4;1,2,3,9` where the copying build traps. The lambda's own part dropped
all that its call of JavaScript did. Now, in the frame of a lambda, a local function or a wordless
declaration (not a worded row's own frame), at a call of a callee JavaScript can run past its words, at
a switch point, and not of a sync row of core's `Js`, what a function of the frame's own handed there
keeps of what it captured is the frame's own escape (`Frame.ownKeptFns`, `ownKeptCaps`); a value that
holds a function is that escape whole (`holdsFn`); a function the frame was handed or captured is lost.
Where such a function runs a function it captured, the row that runs it reads what it hands that
function as its own escape when the row's value there is JavaScript's or code the walk does not know
(`echoJsFnArg`). Where such a function hands `later`, or a function it was handed or captured, to a
function whose call of it the frame does not see (a local function of the row), what that function may
hand it escapes in the frame's walk (`ownKeptByFn`); where a callee hands a function of the frame's
own `later` read out of a value (`Maybe.map (Just later) λk → …`), what that function hands it is
read the same way (`readJsParams`); a function of the module whose own part keeps a parameter for
JavaScript (`λf → later f`, `later _`) counts as such a keeper, and where a beni callee runs one,
what it hands that parameter is kept (`readOwnParams`). Fixtures `run/WordedRowJsNestedLoan` (34 rows), `build/bad/WordedRowJsNestedLoan`,
seven safe twins in `run/WordedRowJsParksTrue`; kernel §6 rule 10 amended. Issues #3180 (a held
function is kept whole: precision) and #3181 (`Js.method`'s word, the owner's call) #3182 (a function the walk cannot name is read as
JavaScript's: precision) #3183 (the top-level rule misses a loan kept with no park after it) and #3184 (the wall below).
After the sixth review round I stopped patching routes and reported the wall; the PR is part of
#3178, not its close.

**What I learned.**
- The issue's rule, "keep as its own the captures of a closure it hands such a callee", is the whole
  fix only for a lambda written at the call. Two review rounds found the other routes: a function held
  in a captured record, list or tuple, or answered by a call (the frame sees no closure node), and a
  keeping callee the lambda captured (`k = later`: the frame sees a function parameter, no call of
  JavaScript at all). The second can only be read by the caller, which knows what `k` is.
- The own part of a frame is a cut of its whole contract: an extra escape cannot add a flag the whole
  contract lacks. Where a lambda hands its values to a function and not to JavaScript, the whole
  contract has no escape, so the escape has to be made in the walk itself (`f.escape`), of exactly the
  values the reading names, or a safe lambda that reads a handle when it runs is refused.
- Pessimism has to stop at the frame's own parameters. Reading every function a frame was handed
  as maybe JavaScript's refused `apply k h = k h`, the most basic higher-order helper, under any
  worded row that called it: the caller reads what a parameter is handed, so only captures need it.
- A function slot's supply lists what the function handed there captured, not the function: those
  values are what the callee keeps, so they escape whole, except a cell's handle.
- A frame sees a keeper only where the call is a JS site. A beni callee (`List.map`, a local `app`)
  that runs a closure keeping its parameter for JavaScript is a plain call through the whole
  contract, so each closure argument's own part has to be read against what the callee supplies.
- Five review rounds each found a new route for the same fact: which function value is a keeper.
  The walk does not carry that fact through values and contracts, so each route is a reading of its
  own, pessimistic where the frame cannot see. Carrying it would be one rule instead of six. The
  sixth round found three more routes (a keeper through a parameter's answer, a partial of a local
  keeper, an eta lambda over one): the route-by-route design does not converge (#3184).
- Reading such an escape as an escape of the contents (`false-word: lets parameter 1 at ◆ escape`)
  is more than a mark at a park: it refuses the row with no park too, which is right, because the
  caller can write the cell's list in place after the row returns and before the timer runs.
- A value at a type variable is not a function for this rule: counting `Place.Holds.any` refused
  `List.push`, `String.join` and fourteen other rows of core, whose helpers hand JavaScript values
  at type variables.
- A sweep that injects a nested lambda after each local binding of a generated row mostly lands in
  rows already refused for their own loan; injecting it at the body's start, over each parameter, is
  what turns a safe row into one that hands JavaScript a borrowed list.
- `gates` on azathoth hit a transient `OutOfMemory` in a value-fuzz build once (`browser/inline/
  ResearchS2`), as fix385 saw; the rerun passed.
