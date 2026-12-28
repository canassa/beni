## 2026-12-19 04:44 CET — own3: a captured generic's draft at one reading

**What I did**

Fixed #3030 and #3031 on the v3 review branch.

#3030 (blind round JB): a closure that calls a captured local generic at
two types (`idL [ 0 ]`, then `idL c` with `c : Ref (List Int)`) made the
draft of the capture at the first call's type (`Frame.draftOf` keyed drafts
by root and took the first callee's type). The second call read its argument
and gave its answer the first call's places. A cell's handle and contents had
no location there: the safe beni stopped in `checkPlaced` (via `callDraft`,
`pairedLeaves` and `ownSupply`), and the release beni dropped them and
printed `1,9` for `1`. The code came with the step 0 prototype (2cdaac2079,
2026-11-11); it is older than the #3005 redesign and is present at
f08539ac7a.

The fix: `scanPoly` walks the code's text once (its body and every code
inside it), follows `g = idL` bindings, and finds the locals named at two
readings (`sameReading`: layouts of other entries, or other places where a
function's location is in them; `List Int` and `List String` are one
reading). The draft of such a capture is made at the local's own type. Every
other draft stays at its first use's type. A use that still meets a draft of
one instance at another reading (`otherType`, in `callParam` and `flowOwn`)
gives the declaration up in every build. Kernel §6 rule 2, *A draft is made
at one type*, and a §9 row.

#3031 (my blind tester): a function held in a captured tuple or record and
called in a lambda handed to `List.map` or `Ref.update` was never flowed.
`flowCaptures` judged only the answers of held functions, and `captureCells`
flows only whole function captures, so the frame's held draft was handed
nothing and `List.push (p.0 k) 9` printed `1,9`. It was present at the head
too, and it has nothing to do with generics. `flowCaptures` now flows them
as `applyAt` does. Kernel §6 rule 2, *A function held below a capture of a
code handed on*.

Fixtures: `run/PolyLocalInClosure{,Live}`, `browser/inline/PolyLocalInClosure{,Live}`
and `run/HeldCaptureRunByCallee{,Live}`, with 53 `ownership-v2-known.txt` lines
of the usual cell-operation classes.

**What I learned**

- A draft has one layout per parameter. A generalised capture is the one root
  whose uses can be at two instances, and the old code silently assumed they
  could not.
- A draft at the generic type is sound but imprecise. Its answer is read at a
  type variable, which readers take for a cast, and one escaped answer is
  every answer's escape. That is why the generic draft is used only where the
  text needs it (#3032 is the precision debt).
- Layout ids are per place, not per content. Two places with equal entries
  have two ids, so the readings are compared by entries.
- The flow of held functions below a capture runs outside the code's plays.
  This is covered today only by their conservative escape (#3033).
