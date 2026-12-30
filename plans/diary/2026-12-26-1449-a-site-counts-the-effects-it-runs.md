## 2026-12-26 14:49 CET — a site counts the effects it runs

**What I did.** I fixed two `browser-inline` faults from round set S (#3226, #3227).
- **#3226.** Another module's markup passed as a component's prop stopped the build with
  `missing_import`. Two walks of the markup decided one thing: `markConsumed` counted props,
  but `shownAsPieces` counted only holes. Both now read one walk, `Emit.markupCalls`.
- **A second disagreement.** I looked for others and found one: a `view` of several top-level
  nodes. `pageHoles` counted its holes as the page's level, but `topLevel` writes no pieces
  there, so the build was refused (`Emit.pageRootHoles`).
- **#3227, first attempt.** An effect that a site's term drops ran at the first pass only. An
  example is an unread nested `let` that may throw. My first fix counted the reads of each
  binding, scrutinee, argument and prop that may have an effect. It closed #3218's cases 5 and 6.
- **What the review found.** The adversarial review then found three effects that this still
  missed: a record field projected away, `Debug.log`'s message (its term is its value), and a
  `For`'s key.
- **The final rule.** I replaced the first fix with two rules that hold at the effect itself:
  - a call that the walk does not enter, and that the checker marks impure, counts all of its
    arguments;
  - a choice in front of an effect counts what it reads: a `case`, a `?`, and `&&` and `||`.
- **Two more reviews.** They found four call forms that the rule still did not reach: a choice of
  functions, a core function handed as a value, a recursive local closure, and a return-type
  dispatch. Each now counts. A `case` counts the reads of its patterns, not the whole scrutinee,
  so no emit golden moved. The pure version of the closure gap is #3234.

**What I learned.** Counting at the places where a term drops reads is a list that is never
complete: each review finds one more place. Counting at the effect is complete by
construction. Every effect is a call: either the walk enters it, so the body's effects count,
or it does not, and then its arguments count. The only other thing that decides whether an
effect runs is a choice in front of it. Pure code adds nothing, so no emit golden moved.
