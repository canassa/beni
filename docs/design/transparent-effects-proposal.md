# Proposal 2: transparent effects — two inferred bits, a fiber runtime, no surface syntax

**Status:** proposal, 2026-09-15. The surface is not decided; **the lowering is.** Supersedes most
of `typed-effects-proposal.md` (2026-09-14), which this document calls **P1**. Written after a
review of P1 recorded in `typed-effects-review.md`; the review's later sections argue for a
call-site marker this proposal abandons, and where the two disagree, this document is the later
position.

**Decided 2026-09-15, on the evidence of `research/16-fibers-and-concurrency.md`: the lowering is a
CPS pass onto a fiber runtime this language owns, not native `async`/`await`.** The deciding
measurement is `research/16` §2.4. A fiber parked on an uncooperative primitive, cancelled at 51 ms,
unwinds at **56 ms** under Effect and at **301 ms** under native `async` plus an `AbortController` —
"when the work settled, not when you cancelled." Effect-TS-grade concurrency is meant to be a
headline feature of this language, which makes that latency unacceptable rather than something to
design around. `research/16` §5.6 prices the alternative: prompt cancellation is free when the
runtime owns the resume callback and costs ~1 µs per suspension point, roughly 10×, when it does
not.

**This reverses §7 of this document's own earlier draft**, which chose `async`/`await`, argued it at
length, and called it "the cheapest reversible decision in the document". It is being reversed. §7
below is the replacement; the old §7.2's "the cost, stated plainly" is deleted rather than softened,
because the cost it accepted no longer exists.

**What does not change: the marker and the effect names stay rejected.** The surface of the language
is untouched by this decision. §3, §4, §5, §8, §9.3 and §12 stand as written, and §1's derivation —
the target cannot suspend a stack, separate compilation forces the bit into the interface, a bit in
the interface is a type — holds regardless of which lowering is chosen.

**The one-line difference from P1.** P1 puts effects in the source: named sets in every signature,
a mandatory `!` at every call site, and a CPS lowering. This proposal puts nothing in the source.
The compiler infers two booleans per function, uses them to decide which functions are emitted in a
suspendable form, and shows them to the reader through the editor rather than through syntax. Since
2026-09-15 the lowering is P1's; the surface is not.

**Both blockers cleared, 2026-09-18.** The no-currying change landed (§10 item 1) and the tail-call
loop landed with `List.foldl`/`foldr` leaving `foreign` (§7.3). What landed in between and this
document never considered is **static dispatch**
([`static-dispatch-spike.md`](static-dispatch-spike.md), normative since 2026-09-18): hidden leading
evidence parameters, method constraints on type variables, derived `eq`/`compare`, and
`boundary.md` §4's check 4. Every correction below is dated and marked as one; the implementation
plan, the new interactions and the decisions still owed are in
[`plans/effects-plan.md`](../../plans/effects-plan.md).

**The owner's decisions, 2026-09-30.** The eight questions of
[`plans/effects-plan.md`](../../plans/effects-plan.md) §5 are decided, each recorded there: `sync`
ships in the first cut (§3.2's postponement is withdrawn); the work interleaves with the backend now;
the runtime spike builds `spawn`/`join`/`scope`/`bracket` and the adoption all fifteen primitives;
both bits are inferred and only `suspends` is used in v1 (§11 Q6); `main : Program` stays with a
`sync` body; a well-known `eq`/`compare` must not suspend; the `sync` chain stops at one hop per
module; and library traversals get source order (§5), landing with the pending decision on
whether `List` becomes an array-backed sequence. The first slice, inference, is §14; the second,
the `sync` check, is §15.

**The owner's decisions, 2026-10-02.** The eighteen choices of
[`research/48`](research/48-effect-parity-ledger.md) §5 — the road to feature and quality parity
with Effect v4 — are taken as recommended, except the tenth: `Ref.update`'s atomicity is a `sync`
mark in core's own beni signature, not a JavaScript `foreign`. §17 is the contract for the APIs
they settle (slices P1–P5, and the logging and tracing of P7–P8, of
[`plans/effects-plan.md`](../../plans/effects-plan.md) §8); §6.5's list is superseded by it.

**What it assumes, already decided elsewhere.** No automatic currying, `_` placeholder, pipe-first
`|>`, n-ary types `Int, Int -> Int`, and a rest-of-block bind `let x <- e` (`fast-compiler.md`
§9.3). JavaScript is the target, and a modern one. Errors are `Result` values and `?` unwraps them
(`language.md` §6.6, §3). Platform packages are the only writers of `foreign` (`boundary.md` §2).

**What it reverses, and P1 did not say it was reversing.** `fast-compiler.md` §3.1 records
"a pure language, one function arrow, effects as values interpreted by a platform" as **Decided
2026-09-13**, with the consequence "§7's unifier is unchanged". Both halves go. `boundary.md` §4
admits a `foreign` at shape (b) `Task e a` / `Cmd msg` / `Sub msg`; `Task e a` is replaced by an
ordinary function type. `research/15` §0's "the unifier stays simple, so a syntax change that adds
a constraint kind is far more expensive than one that lives in the desugarer" is the standing
objection to this whole family, and §9.1 below is the answer to it.

---

## 1. Why effects exist in this language at all

Not for ergonomics. P1 §1 leads with the `andThen` pyramid, and the research commissioned to test
that claim came back negative: across six large Elm codebases, twelve declarations out of 765
containing an `andThen` reach depth three, none reaches five, zero of 22 Discourse "nesting"
threads concern it, and four companies with 300k lines between them name no effect-ergonomics cost
(`14/elm` §0.1, §5). That is the weakest available argument and it should not be the headline.

The real reason is a property of the target.

**JavaScript cannot suspend a stack.** There is no continuation capture, no stack copying, no
parking. Whether a function can suspend is therefore not a runtime property — it is a property of
how the function was *emitted*. A plain `function` has no way to stop in the middle and be resumed
later; a function emitted in §7's suspendable form does, because the rest of it is a closure the
scheduler holds. That choice is made once, per function, at code-generation time, and every
lowering in the survey pays it — `async function`, a generator, a state machine or CPS — which is
why the argument below does not depend on which one you pick.

So the compiler must know, for every function it emits, whether that function can suspend —
including functions defined in other modules. The only thing that crosses a module boundary is the
interface. **A bit that must live in every function's published interface and be checked against
uses of it is a type.** That is the entire derivation, and it is the only part of this proposal
that is forced rather than chosen.

The alternative is to work it out globally, which is js_of_ocaml's `partial_cps_analysis.ml`
(`14/ocaml5` §2.3). It is a whole-program dataflow fixpoint: you cannot compile a file until you
have analysed everything it transitively reaches. That ends per-file parallelism, incrementality,
and `fast-compiler.md` §2's budget of >250k LOC/s and an 800ms cold build for 100k lines.

Go, Loom, BEAM and OCaml 5 are all blind at the call site because their runtimes own the stack and
can park any frame. That option is not on the table here. Everything else in this document is a
choice; this is not.

---

## 2. The design on one page

- **Two booleans per function, both inferred, neither written in ordinary code.**
  - `suspends` — this function may yield to the scheduler. It decides whether the function is
    emitted as an ordinary `function` or in the suspendable form of §7. It is the colouring bit.
  - `impure` — this function transitively reaches any `foreign` primitive. It decides whether the
    optimiser may duplicate, drop, reorder or memoise a call. It does **not** colour anything.

  They are independent. `console.log` is `impure` and not `suspends`. A random number generator is
  `impure` and not `suspends`. `Http.get` is both. Arithmetic is neither. Collapsing them into one
  bit is what makes effect systems saturate — in a banking application everything logs, so a single
  purity bit is set everywhere and carries no information, while the `suspends` bit stays sparse.

- **There is no effect syntax.** No `!`, no `{Net}`, no `effect` declaration, no aliases, no
  `Task` type. `getUser id` is a call. It performs.

- **Effectful calls look like ordinary calls.** `let user = getUser id` performs a network request
  and binds its result.

- **Higher-order functions are bit-polymorphic by inference.** `List.map : List a, (a -> b) ->
  List b` serves a pure callback and an effectful one. One definition, no signature change, no
  `Task.traverse`, no `List.walk!` twin. This is the single largest thing the design buys and it
  is what Roc gave up (`14/roc` §3.2).

- **`foreign` declarations state their bits**, because there is no body to infer from. This is the
  only place the language spells them, and only platform packages may write `foreign`
  (`boundary.md` §2).

- **`sync` is an optional, deferrable check for boundaries that must not suspend**, and §3.2
  postpones it. It is the inverse of a colouring keyword: the author asserts the rare requirement
  at one root, and the compiler checks the entire call tree below it with nothing written anywhere
  in that tree. Nothing else in this proposal depends on it landing.

- **Deferral is a thunk.** `λ() -> fetchSummary id` is a value of type `() -> Summary` that runs
  nothing until called. Retry, timeout, racing, parallel composition and cancellation scopes are
  ordinary higher-order functions over thunks. This is what replaces `Task e a`.

- **Lowering is a CPS pass onto a fiber runtime this language owns.** A function with `suspends` is
  emitted in a suspendable form — L1, closures with join points — and a primitive that completes
  synchronously resumes inline on the same stack in the same tick. Everything else emits exactly
  what it emits today. Decided 2026-09-15 on `research/16` §2.4 and §5.6; §7.

- **The reader gets colouring from the editor, not from the text.** This is Kotlin's arrangement:
  `suspend` on the declaration, unmarked call sites, a gutter marker in the IDE — at a scale no
  effect system in the research reaches.

What P1's example becomes:

```elm
fetchSummary : UserId → Summary
fetchSummary id =
    user = getUser id
    perms = getPermissions user
    if perms.isAdmin then
        Summary user perms (Just (getAuditLog user))
    else
        Summary user perms Nothing

fetchAll : List UserId → List User
fetchAll ids =
    List.map ids λid → getUser id
```

Both are ordinary beni. Note that `fetchAll` is the line P1 could not actually write: under P1's
own rule the application is itself effectful and needs a second marker,
`List.map ids (λid -> getUser id!)!`.

---

## 3. Surface syntax

Almost none, which is the point.

### 3.1 `foreign` declarations

**Why anything is written here at all.** The compiler infers both bits for an ordinary function by
looking at what it calls. A `foreign` has nothing to look at, because its implementation is
JavaScript. It is the base case of the whole inference, and it is the only place in the language
where anyone writes a bit down — which only platform authors ever do. Elm needs no equivalent
because its effects live in types (`Http.get : … -> Task Error Response` declares itself), and a
kernel primitive is an ordinary annotated value whose body is `Elm.Kernel.String.length`. This
design took effects out of types, so the information has to go somewhere else.

```
ForeignDecl := 'foreign' Effect lower_ident ':' Type
Effect      := 'pure' | 'impure' | 'suspends'
```

```elm
foreign pure     cons     : a, List a → List a
foreign impure   now      : ⊤ → Time
foreign impure   random   : Seed → Int × Seed
foreign suspends httpSend : Request → Response
```

**One keyword with three values, not two independent flags, and never omitted.** The states are a
ladder — nothing suspends without being impure — so a pair like `suspends impure` would be
redundant and a pair like `pure suspends` contradictory; a single word can be neither. Omitting it
is not allowed: a default of `pure` would let `foreign now : () -> Time` silently claim that
duplicating a clock read is safe, which is the exact class of bug the second bit exists to catch.
`pure` is `boundary.md` §4's shape (a), unchanged. The checker still carries two bits internally,
because inference joins them independently up the call graph; that is representation, not syntax.

**Sub-decision, and it turns on a fact nobody has checked.** A keyword describes the *declaration*,
so it cannot say anything about a function type nested inside the signature: "suspends when its
callback does", or "the function I return suspends", are not expressible. Only a marker in the type
can say those, and the checker already carries and prints those bits internally, so declining to
let anyone write what diagnostics already render is a thin line to draw. The bet is that it never
comes up, because the foreign surface is the leaves — clock, random, HTTP send, console, timers,
DOM reads — and those are first-order, while everything higher-order in this design is written in
beni over thunks rather than declared `foreign`. **Enumerate the platform's primitives before
committing to this** (§10 item 0, and it is needed anyway to know how much of a program gets
coloured). If they are all first-order, the keyword is strictly simpler and the type grammar stays
untouched. If even one is higher-order, the bits belong in the type and the grammar has to grow —
and §3.2's `sync` turns on the same fact, which is why §10 item 0 answers both at once.

**Corrected 2026-09-18, on `research/17-platform-primitives.md` and on static dispatch.** The bet on
the leaves **wins**: report 17 §6.5 item 1 says freeze this keyword, because nothing in 71 projected
primitives needs `suspends` or `impure` inside a signature. Two things this paragraph did not
anticipate. First, a `foreign` may now carry a **`where` clause** — `core/List.beni:100` and `:114`
are `foreign eq`/`compare` over `where a.eq` / `where a.compare` — so a declaration keyword does
describe a signature with a function type in it after all, in the *evidence* position rather than in
a parameter's; the keyword says nothing about the evidence's bits. Second, the `random` example
above is wrong in a way report 17 §4.9 asks to be fixed: a *seeded* step `nextInt : Seed -> (Int,
Seed)` is a hash and is `pure`; what is `impure` is obtaining the first `Seed`. §2's argument is
unaffected, but as written a reader concludes a deterministic PRNG step cannot be memoised.

### 3.2 `sync` — optional, and postponed

*Superseded 2026-09-30 by §15, which specifies `sync` in the type position of a `foreign` and at
the language's own boundaries; the declaration modifier below is not built.*

**Status: not part of v1. Deferred, and nothing else in this document depends on it.** It is
written up here because the requirement it serves is real and the design should not be re-derived
later, not because it has to ship with the rest. Everything below stands whether or not it lands.

```
Decl := 'sync'? lower_ident ...
```

`sync f = …` asserts that `f` does not suspend, and is a compile error if it does. It propagates
*as a check, not as an obligation to write anything*: a `sync` function may only call functions
that do not suspend, and those callees are checked without carrying the keyword themselves. One
mark at a root covers the whole tree beneath it, and the diagnostic is §8's chain. Nothing else
changes about it — it is not a different type, and a `sync` function unifies with an ordinary one.

`sync` exists because some requirements come from outside a body rather than from inside it: a
`view` called by the virtual DOM, a comparator called inside `sort`, a decoder called inside a JSON
walk, a port handler whose caller needs a value now.

**Two positions, and only one of them works as a declaration modifier.**

- **At a root the author writes.** `sync view = …`, `sync compareRows = …`. This is the whole of
  what the keyword can do, it is cheap — one token per boundary, none in the tree below — and it
  is what makes postponing it safe: it adds a check, it does not change what compiles otherwise.
- **At an argument the platform demands.** A `view` handed to `Browser.element`, a comparator
  handed to `sort`, a decoder handed into a JSON walk. Here the requirement lives in the
  *callee's parameter type*, and a keyword on a declaration cannot reach it: `Browser.element`
  has no way to reject a suspending `view` unless its record field says so, and a field that says
  so has put the bit in the type language. §8's `sync_boundary` is by definition an
  argument-position error and is therefore not expressible under this rule either.

  So the earlier claim that "the platform writes the keyword and users do not" was backwards, and
  is withdrawn: under a declaration modifier only the *user* can write it, at their own roots,
  and the platform cannot impose it at all.

**This is the same open question as §3.1's**, from the other side: can a platform-facing signature
constrain a function type nested inside it? If every platform primitive is first-order, neither
§3.1's keyword nor `sync` ever needs the type position, and both stay cheap. If even one is
higher-order, both need the bits in the type, and they should be designed together rather than
separately. That is the reason to postpone: **enumerate the platform's primitives first** (§10),
then decide once.

**Corrected 2026-09-18 — the enumeration exists and it answers no.** `research/17` §5.1 lists seven
imposed signatures whose callback the host calls synchronously (`view`, `update`, `subscriptions`,
`init`, a DOM event handler, a `Html.map`/`Sub.map` tagger, an incoming port's tagger, a `Cmd`'s
tagger), and `boundary.md` §5.4 has already committed in writing to checking the first two. So the
sentence below — *"it is not a different type, and a `sync` function unifies with an ordinary one"* —
is **withdrawn**: `sync` needs an argument position, which means one bit on a function type. The
enumeration also narrows the price to far less than this section budgeted: one bool, one
`Interface.Term.Tag` value, one `Solve.Obligation.Kind` value, and a witness in the interface for
§8's chain. Costed against today's code in
[`plans/effects-plan.md`](../../plans/effects-plan.md) §2.5 and §3.

**What postponing costs.** The boundary question — "may this function suspend?" — is the one §1
calls load-bearing, and without `sync` v1 has no way to *assert* it. In practice a suspending
function reaching a synchronous JavaScript caller is a runtime failure rather than a compile
error until this lands. That is a real gap and it is recorded here rather than hidden; it is
acceptable for v1 only because the same information is already in the checker (§4) and the check
can be added later without changing anything that compiles today.

### 3.3 Bare items in a `let` block

Direct-style effects create calls with no result worth naming — a log line, an audit write, a
metric. beni is an expression language, so today those have to be bound, and the only spellings
are `let _ = Log.info "x"` or `let () = Log.info "x"`. The second already works: `()` is an
irrefutable `LetPattern` (`language.md` §3, §7), so the type-directed check this section wants is
*already in the language*. What follows is shorthand for it.

**Grammar delta.** One alternative:

```
LetBinding := Annotation? Definition | LetPattern '=' Expr | Expr
```

**Rule.** A bare item must have type `()`. That is the whole restriction, and it is what keeps
this from being the statements change:

- `Log.info "fetching"` is `()`. Accepted.
- `1 + 1` is `Int`. Rejected as `discarded_value`: "this expression has type `Int`, so its value
  is thrown away — bind it with `=`, or remove it."
- A bare item that is pure computes nothing observable, so it warns (`no_effect`) rather than
  erroring, since a pure `()` is a no-op by definition.

`for`, `break` and `return` get no foothold from this, because none of them is an expression of
type `()` — the guard is the type, not the grammar, which is the difference between this and
admitting a statement sequence.

**Parsing.** No new ambiguity. A `Definition` and a `LetPattern` binding both contain a top-level
`=`, a bare expression cannot (there is no assignment operator and `==` is a distinct token), so
the parser makes the same decision it already makes to tell `f x y = body` from `f x y`.

**Everything written today still parses**, since every existing binding has an `=` or a `<-`.

```elm
fetchActive : List UserId → Result HttpError (List User)
fetchActive ids =
    let
        Log.info "fetching"
        users = Result.combine (List.map ids getUser)?
        Log.info ("got " ++ String.fromInt (List.length users))
    in
    List.filter users λu → u.isActive
```

**Separable.** This is useful without any of the rest of this document — it is what `Debug.log`
wants today — and it should be reviewable on its own. It is included here because direct-style
effects are what make the ceremony frequent enough to notice.

**What it is not.** Clojure's implicit `do` sequences the *body*; beni's sequencing site is the
binding list, which is why the Clojure shape does not transplant and why the change has to land
here. Gleam gets the same result by having made its block a statement sequence outright, and pays
for it with `for`-shaped pressure this rule declines.

### 3.4 Parallel bindings: `and`

Two effectful bindings that do not depend on each other run one after the other, because §5
promises source order. Nothing in the source can ask for them together, and the library answer
needs an arity family — `par2`, `par3`, `par4` — because the results have different types and so
cannot be a list. That family is `Task.map2` through `map5` in Elm today, and it is what
`01-solution-space.md` §1 identifies as the complaint people actually voice: *"when Elm users say
'callback hell' they mean parallelism wiring with `Task.map2`, not sequential binding."*

**Grammar delta.** One alternative on the `let` item, and one keyword:

```
LetBinding := Annotation? Definition | LetPattern '=' Expr | LetPattern '<-' Expr | Expr
            | 'and' LetPattern '=' Expr
            | 'and' Expr
```

```elm
let
    user     = getUser id
    and prefs    = getPrefs id
    and settings = getSettings id
in
    Profile user prefs settings
```

**Rules.**

- `and` joins the item immediately above it into one **group**. A group is two or more items, and
  they start together and all complete before the next item below the group runs.
- **Items in a group may not reference one another.** `and prefs = getPrefs user` where `user` is
  bound in the same group is `parallel_binding_depends`, naming both. This is the whole content of
  the form: independence is asserted by the author and checked by the compiler, never inferred.
- **Only `=` bindings and bare items join a group.** A `<-` bind cannot, because it consumes the
  rest of the block as a callback and two of those cannot both have it.
- **The group is a scope.** If the enclosing fiber is cancelled, every fiber in the group is
  cancelled and its finalisers run (§6.3). Relative order of effects *within* a group is
  unspecified — that is what the form buys — while the group's position among its neighbours is
  not.
- **A group whose items are all pure is a warning** (`no_parallel_effect`): there is nothing to
  overlap. This is the same shape as §3.3's `no_effect`.

**Desugaring** is to a compiler-known n-ary parallel start over the group's thunks, which the
compiler writes. It is not user-definable and it is fixed to one meaning.

**Why `and` and not OCaml's `and+`.** OCaml 4.08 added `let*`/`and*`/`let+`/`and+` as grammar whose
meaning each module supplies, and `14/ocaml-let-operators` records that the applicative half was
the one contested part of the design, carried on a correctness argument rather than a convenience
one, and that at least eight of roughly fifty commenters over five months objected to the *spelling*
— bluddy's version being *"it's very easy for the small `+` and `*` operators to blend in,
particularly because our minds don't expect anything of importance in the area of the `let`"* — an
objection that produced a documentation revision and no syntax change. A keyword does not blend in,
and that report's own ninth finding is that beni cannot take OCaml's user-definable operator family
but *could* take the applicative parallel bind as one fixed, compiler-known construct. That is what
this is.

**Not adopted: inferring it.** The compiler can see that `prefs` never mentions `user` and could
start both without being asked. It must not: §5 promises source order, silently reordering effects
is the thing TC39 refused eight times when asked for a parallel `await`
(`14/javascript` §3.3, §5), and the author who wrote the two lines is the one who knows whether
they are genuinely independent.

### 3.5 What does *not* change

`?` keeps its rules exactly (`language.md` §3, §6.6): postfix on an application, binding tighter
than every binary operator, `args_after_question` after it, forbidden in a lambda, desugared to a
`case` on a fresh local. `getUser id?` performs and then unwraps. Because there is no `Task`,
`?`'s ordered speculative shape resolution in `checker.md` §6.5 never gains a third candidate,
which is the hazard `research/15` finding 3 named.

`let x <- e` (`fast-compiler.md` §9.3) keeps `Result`, `Maybe` and `Decoder` and loses `Task`,
which no longer exists. That removal is half the reason `<-` was generalised on 2026-09-15
(`fast-compiler.md` §9.3, item 7): with `Task` gone and `?` already serving `Result` and `Maybe`,
the `andThen` table was left dispatching for roughly one type, and it could not reach
`Task.scope : (Scope -> a) -> a` or `Task.bracket` — the two constructs §6 leans on hardest.
`let x <- f a b` is now `f a b (λx -> rest)` for any callee taking its callback last, so a scope
and a resource bracket sit flat at the top of a block instead of indenting everything below them:

```elm
let
    scope ← Task.scope
    conn  ← Task.bracket (λ⊤ → Db.open url) Db.close
    (user, prefs) = Task.par2 (λ⊤ → getUser id) λ⊤ → getPrefs id
    Log.info "loaded"
in
Dashboard user prefs
```

---

## 4. Typing

### 4.1 What is added to the type language

Nothing visible, and as little as possible internally. Each function type carries two flags drawn
from a **two-point lattice** (`false ⊑ true`), and a flag may be a variable.

This is deliberately not P1 §4.1's set algebra. The choice matters:

| | P1 | this proposal |
|---|---|---|
| domain | finite sets over an open vocabulary | two independent booleans |
| solver | set unification, Flix's `SetUnification` | constraint propagation to a fixpoint |
| precedent's cost | successive variable elimination over Zhegalkin polynomials, worst-case exponential | join over a two-element lattice |
| what a diagnostic prints | a set expression the user never wrote | a call and a chain of calls |

Flix needs a real unifier because its universe is open and its algebra has complement and
subtraction (`14/flix` §1, §7.1). With two booleans and no complement, every constraint is
`b₁ ⊑ b₂`, the constraint graph is a lattice, and the least solution is a fixpoint. This is the
answer to `research/15` §0's "the unifier stays simple": the unifier *is* unchanged. The flags ride
alongside it as obligations of the kind `Solve.zig` already carries per rank, not as a new
structure inside unification.

**Narrowed 2026-09-18, not withdrawn.** `research/17` §6.3 prices the `sync` demand as *"one case,
no new solver"* — `unifyFlat` (`src/check/Solve.zig:881`) compares two `Func`s at equal arity, and a
bit mismatch records an obligation rather than failing — so the honest form of the claim is now *the
unifier gains one case and no new structure*. Static dispatch is the standing precedent that this is
survivable and the standing warning about what it costs: a per-variable constraint set rides beside
`kind` and `equatable` on `TypeStore.Flags` (`src/check/TypeStore.zig:149-169`) without touching
`Kind`, and it cost **20.3 % of check time on code that never uses the feature** (report 19 §2.1).
A flag variable is the same shape of addition and should be budgeted the same way.

### 4.2 Inference

1. Every function body gets two fresh flag variables.
2. A call to `g` adds `g.suspends ⊑ f.suspends` and `g.impure ⊑ f.impure`.
3. A call to a `foreign` contributes its declared bits.
4. A lambda gets its own flags; they join the enclosing function's only where the lambda is
   actually called there, not where it is passed along.
5. The least solution is the fixpoint. A body with no effectful calls gets `false, false`.
6. Mutual recursion is solved per binding group; `checker.md` §6.1 already SCC-decomposes them.
7. **Generalisation.** Top-level definitions generalise their flag variables along with their type
   variables. Local `let` bindings do not.

### 4.3 The extraction hazard, stated honestly

P1 §2 claims that not generalising at `let` means "there is no Koka-style extract-a-local hazard".
That is backwards. `14/koka` §4.3 identifies non-generalisation as the *cause*: "let-generalisation
**failing to generalise over the effect variable at a `val` binding**, so 'pull this out into a
local' — the most ordinary refactor there is — can break a program that type-checked."

The true position, which this proposal adopts knowingly:

- **Extraction to a top-level definition is fine.** Flags generalise there, so the extracted
  function serves every instantiation.
- **Extraction to a local `let` monomorphises the flags.** Binding an effect-polymorphic function
  to a local and then using it at two different instantiations fails.

Flix's answer is a mandatory annotation at the extraction point (`14/flix` §7.3). This language has
no annotation to write, so the fallback is a diagnostic that names the refactor: "`f` is used here
with an effectful callback and there with a pure one; a `let` binding fixes which. Move it to a
top-level definition, or inline it." That is a worse story than Flix's and it is the sharpest open
risk in the design (§11 Q2).

### 4.4 Sub-typing, not just unification

A pure function must be usable wherever an effectful one is expected, in *every* covariant
position, not only as a lambda argument. P1 §4.3 takes Flix's restriction to lambda arguments, and
it does not typecheck P1's own `Task.par2` when the two thunks are named rather than written
inline, nor a record field of function type holding a pure function. With a two-point lattice,
general subsumption is cheap: `false ⊑ true` everywhere a function type appears covariantly.

---

## 5. Semantics

- **Strict, left to right, in source order.** Arguments are evaluated left to right, `let`
  bindings in the order written. This must be specified because it becomes observable, and
  PureScript's MagicDo has had exactly this open since 2020 (`14/purescript` §3;
  `01-solution-space.md` §5, sub-decision 8).
  **2026-09-18: now normative in `language.md` §6, *Evaluation order*, construct by construct** —
  this bullet is no longer where the rule lives, and effects add only the next one to it.
- **A call with `impure` is never eliminated, duplicated, reordered across another `impure` call,
  or memoised**, even when its result is unused. A call with neither bit may be.
- **One-shot.** The runtime resumes a suspended call exactly once, or never.
- **Thunks are the deferral primitive.** `() -> t` is a value; calling it performs.
- **Loops are recursion and higher-order functions**, as today. Bit polymorphism is what makes
  that sufficient.

---

## 6. The platform

The runtime this section describes is the one `research/16` §5 specifies. Its shape T — *"the
runtime owns the resume callback, exactly as `_Scheduler_binding` and `OP_ASYNC` do"* (§5.1) — is
what 2026-09-15's decision buys, and everything below is a consequence of owning that callback.

### 6.1 Primitives

`foreign suspends impure httpSend : Request -> Response` is implemented by a JavaScript function
that returns **either a value or a suspension**. A value resumes inline (§7.2). A suspension is a
registration: the primitive is handed the fiber's resume callback and calls it exactly once, or
never. This is P1 §7.4's `Step` protocol, which the earlier draft deleted and which the decision
restores — Koka's runtime protocol in miniature (`14/koka` §0.2), without evidence vectors because
there is exactly one handler.

Holding the resume callback is the whole decision. Everything in §6.2 follows from it and from
nothing else.

### 6.2 Cancellation

**The scheduler holds the continuation of a parked fiber and resumes it with an interrupt, without
consulting the primitive.** `research/16` §2.4 reads Effect's mechanism and it is four lines
(`internal/fiberRuntime.js:709-717`): `OP_INTERRUPT_SIGNAL` calls `this._asyncInterruptor` with a
failure exit and clears it. `_asyncInterruptor` *is* the resume callback the `Async` op handed out,
and it is one-shot. The fiber unwinds through its finalisers at cancel time; the abandoned
primitive's later resume is dropped on the floor; the primitive is never asked to cooperate.

`research/16` §5.3 row 3 states the four obligations. All four are free under this lowering, and
none of them was dischargeable under the earlier one:

1. an interrupt delivered to a **parked** fiber resumes it, rather than waiting on the primitive;
2. finalisers run at cancel time, in LIFO order;
3. the abandoned primitive's later resume is dropped — the resume callback is one-shot;
4. descendants are signalled before the parent unwinds.

What this replaces is the earlier draft's *"cancellation is an `AbortController`… cancelling rejects
the pending `await`, which unwinds through `try`/`finally` in the emitted code — so finalizers
run."* `research/16` §5.6 records that as the one claim this document asserted without hedging and
that the report refutes: §2.4 measured the `finally` running at 301 ms for a cancel issued at 51 ms,
and §3.6 case (i) is worse — a primitive that never settles deletes the finaliser entirely, the
frame collected and nothing reported.

**Nobody interrupts a synchronous loop**, under any lowering. `research/16` §4.7 is unanimous across
six runtimes: cancellation is cooperative, delivered at a suspension point, never a forced unwind,
because a forcibly-unwound task either runs unbounded cleanup or corrupts invariants. §5.3 row 3
says not to propose otherwise. `Task.yield` compiles to a polled `scope.cancelled` check, measured
at **3 ns** (§3.5).

### 6.3 `bracket` is a finaliser list, not `try`/`finally`

`Task.bracket` pushes its release onto the fiber's `finalizers` and sets an uninterruptible flag
over the acquire and over the release. It is not emitted as `try`/`finally` in the body.
`research/16` §5.3 row 4: under shape T *"this is a push onto `finalizers` and a flag"*, where
under native `async` it is `try`/`finally` with `research/16` §3.6's three caveats — a
never-settling `await` that deletes the finaliser, a suspending `finally` that delays cancellation
without bound, and a `finally` that returns and discards the cancellation. ZIO and Cats Effect
state the uninterruptible release as a documented guarantee (`research/16` §4.1, §4.2); Cats Effect
enforces it with a `masks += 1` that is never popped.

**One consequence for §3.2, worth recording because it retires an open amendment.** `research/16`
§5.3 row 4 calls `sync` *"load-bearing"* for `bracket`'s release **under native `async`** — a
release that cannot suspend cannot delay a cancellation — and observes that a platform signature
demanding a non-suspending argument needs `sync` in a **type** position, which §3.2 explicitly
refuses ("it is not a different type, and a `sync` function unifies with an ordinary one"). Under
this lowering the release runs uninterruptibly by construction, and `research/16` §5.6's table
types `bracket` under T with no such condition. So the runtime removes `bracket`'s demand for a
non-suspending argument entirely, and that is one of the two reasons §3.2 can be postponed without
losing anything: no concurrency primitive needs it. The other argument-position demands — `view`,
a comparator, a decoder — are *not* retired by this and remain §3.2's open case. They are also the
only thing that could force the bits into the type language, so §4.1's "the unifier *is* unchanged"
holds for v1 and is re-opened by whatever answers §3.2. Where a
suspending release is genuinely required, take Trio's bounded shield
(`move_on_after(CLEANUP_TIMEOUT, shield=True)`) and not Kotlin's unbounded
`withContext(NonCancellable)` (`research/16` §4.7).

### 6.4 The fiber record

`research/16` §5.2 is the specification, field for field:

| field | why |
|---|---|
| `outcome : ?Exit a` | without it nothing can learn what a spawned task produced |
| `observers : ?[]fn(Exit a)` | join, race, scope-exit and `Queue.take` are one mechanism |
| `parent : ?*Fiber` | cancellation must reach descendants |
| `children : ?Set(*Fiber)` | the scope rule: the block cannot exit until these are empty |
| `finalizers : ?[]fn(Exit a)` | §6.3; without it "a killed process leaks whatever it held" |
| `interruptor : ?fn(Exit a)` | §6.2's resume callback — Effect's `_asyncInterruptor` |
| `opCount : u32` | §7.5's fairness, and the smaller half of it |

**Not on the fiber: the `AbortController`.** An `AbortController` plus one listener costs 753 B and
0.98 µs on its own, more than doubling a bare frame, and `AbortSignal.any` costs 384 ns per
derivation (`research/16` §3.8 row 2, §3.5). One signal goes on the **scope**, fibers read
`scope.cancelled` through the parent chain, and a real `AbortController` is minted only at the leaf
where a platform primitive demands one. With that, the measured record is **692 B and 0.89 µs per
fiber** — 1.4× a bare parked `async` frame and 0.2× an Effect fiber (§3.8).

The field the earlier lowering got for free and this one pays for is the continuation stack.
`research/16` §5.2: *"`_stack` is deliberately absent"* under native `async`, because V8's async
frame *is* the stack; *"under shape T it comes back, and CE3's split `conts: ByteStack` +
`objectState: ArrayStack` is the layout to copy."*

### 6.5 The primitives

Eleven, typed as `research/16` §5.3 types them, all bit-polymorphic over thunks:

```elm
Task.spawn       : (⊤ → a) → Fiber a
Fiber.join       : Fiber a → Result Cancelled a
Fiber.cancel     : Fiber a → ⊤
Task.scope       : (Scope → a) → a
Scope.spawn      : Scope, (⊤ → b) → Fiber b
Task.bracket     : (⊤ → r), (r → ⊤), (r → a) → a
Task.par2        : (⊤ → a), (⊤ → b) → a × b
Task.parAll      : Int, List (⊤ → a) → List a        -- bounded concurrency
Task.race        : List (⊤ → a) → a                  -- losers cancelled, finalisers run
Task.timeout     : Int, (⊤ → a) → Maybe a
Task.retry       : Int, (⊤ → Result x a) → Result x a
Semaphore.with   : Semaphore, (⊤ → a) → a
Queue.take       : Queue a → a
Queue.put        : Queue a, a → ⊤
RateLimiter.with : RateLimiter, (⊤ → a) → a
```

*Amended 2026-10-02 (the owner's adoption of research 48's decisions; §17 is the contract):* **the
signatures above are superseded** and are kept only so the argument below stays readable. What
replaces each:

| Above | Now | Why |
|---|---|---|
| `Fiber.join : Fiber a → Result Cancelled a` | `Task.join : Fiber a → a` (propagates) and `Task.wait : Fiber a → Exit a` (observes), as built (§16.5) | A1, A2: a defect is fatal and `Exit a = Done a \| Cancelled` |
| `Fiber.cancel`, `Scope.spawn` | `Task.cancel`, `Task.spawnIn`, as built | a nullary method cannot be dot-called (`static-dispatch-spike.md` §1.1), so these are qualified calls of `Task` |
| `Task.bracket : (() → r), (r → ()), (r → a) → a` | `Task.bracket : (() → r), (r, Exit a → ()), (r → a) → a`, as built | A3: the release sees the outcome |
| `Task.par2` | `Task.par`, `Task.par3`, `Task.parOk` (§17.7) | one name per arity; `parOk` is the fail-fast form research 48 §0 finding 4 forces |
| `Task.parAll : Int, List (() → a) → List a` | `Task.forEach : List a, Int, (a → b) → List b` and `Task.forEachOk` (§17.7) | subject first; the bound stays mandatory |
| `Task.race : List (() → a) → a` | `Task.race`, `Task.raceAll`, `Task.raceOk` (§17.7) | a first argument makes the list non-empty; `raceOk` is Effect's `race` on a `Result` |
| `Task.timeout : Int, …` | `Task.timeout : Duration, (() → a) → Maybe a` (§17.7) | A12 (3): `Duration`, not a bare `Int` |
| `Task.retry : Int, …` | `Task.retry : Schedule e, (() → Result e a) → Result e a` and `Task.repeat` (§17.8) | A4: a `Schedule`, not a count |
| `Semaphore.with` | `Semaphore.withPermit`, `Semaphore.withPermits` (§17.9) | Effect's names; FIFO (decision 8) |
| `Queue.take : Queue a → a`, `Queue.put` | `Queue.take : Queue a → Maybe a`, `Queue.offer : Queue a, a → Bool` (§17.9) | decision 9: `Nothing` once ended and drained; Effect's `offer` |
| `RateLimiter.with` | **not in this adoption** | Effect v4 keeps its rate limiter in `unstable/persistence` over a store; a `Semaphore` and `Task.sleep` write one, and it waits with `Pool` for the batteries slice (`plans/effects-plan.md` §8, P9) |

The three obligations below hold unchanged for the new signatures: the bound is mandatory, every
argument is a thunk, and a cancelled waiter is removed from every waiter list.

**All eleven are available, and that is the point of the decision.** `research/16` §5.6: seven of
the eleven — spawn/join, scope, bounded parallel, retry, semaphore, queue, rate limiter — are free
under both lowerings, *"in the strong sense: same type, same runtime obligations, no difference in
cost."* The four that differ are **cancel, bracket, race and timeout**, and all four are the same
thing: cancellation. Prompt cancel is *"not available"* under native `async` without §3.7's raced
suspension point at ~1 µs each. `bracket` carries §3.6's three caveats. `Task.race` *"must be built
on `Task.scope`, not on `Promise.race`"*, because `Promise.race` forgets its losers — a loser
holding a socket holds it until the process dies and no `finally` ever runs. `timeout` is a race
against a sleep and inherits row 6 exactly. Owning the resume callback makes all four free, which
is the whole of what was bought.

`bracket` and `race` are also the two primitives P1 §6's list does not have; `research/16` §5.6
says so and says this document's list "is the more complete one". `bracket` is the one
`14/effect-ts` §6 says the answer "must" be.

Three obligations `research/16` singles out that the implementation is held to:

- **The `Int` on `parAll` is mandatory, not defaulted.** Not because Effect defaults to unbounded —
  `research/16` §2.6 shows it does not — but because *"`'unbounded'` is one word away from a
  number, and 901 MiB is one word away from 78.6 KiB for the same 200,000 operations"*
  (`research/16` §3.4, §5.3 row 5). Cats Effect's `require(n >= 1, …)` is the model.
- **A thunk, never a started computation.** `retry` is free *"only because the argument is a
  thunk"*: a `Promise` is already running and cannot be restarted (§5.3 row 8, quoting Trio's
  Smith). No beni API may hand out a started computation in a thunk's place. P1 and this document
  agree here and §5.6 calls the agreement load-bearing.
- **A cancelled `Queue` taker is removed from the waiter list**, or the queue leaks a dead waiter
  per cancellation and eventually hands a value to nobody. This is why `finalizers` has to exist
  before `Queue` can be written correctly (§5.3 row 10).

**`Scope` escape cannot be typed away**, under either lowering. `research/16` §5.3 row 2: preventing
a `Scope` from outliving its block needs region or rank-2 typing, `checker.md` §6.3 says "nothing
else may be added to `Kind`", and §4.1's whole argument is that the flags ride *alongside*
unification rather than inside it. Take Trio's position — the `Scope` is an ordinary value and the
guarantee is the runtime's, not the type's — with Smith's defence that an explicitly passed nursery
is visible at every call site. `research/16` §6 lists a Haskell-`ST`-style rank-2 skolem on
`Task.scope`'s callback as the thing it did not cost against beni's checker; if it is cheap, row 2
is wrong and beni gets something Trio, Kotlin and Go do not have.

**The one row where the earlier lowering was better**, recorded rather than buried: bounded fan-out.
`research/16` §3.4 measured a worker pool over 200,000 tasks at 22 ms and 78.6 KiB against
`Promise.all`'s 92 ms and 901 MiB, and §5.3 row 5 notes that under native `async` `parAll` is *"`n`
async worker loops over a shared index — sixteen lines, no fiber runtime"*. Under this lowering it
allocates a fiber record per in-flight task. At 692 B each against a bound the caller is required to
supply, that is a bounded cost rather than an unbounded one, but it is a real one and §9 counts it.

### 6.6 What this does to The Elm Architecture, and where the rest of it lives

**One language-level claim, and it is the only thing about TEA this document makes.** Everything a
TEA program performs lives in thunks handed to the runtime, `update` stays a pure function of
message and model, and time-travel debugging is unaffected because a command is still an inert
value the runtime interprets. That is what Roc's users lost when `Task` was removed (`14/roc` §4)
and it is the property this design has to be shown not to break.

**What holds that property up, in v1 and later.** It is the shape of the platform's API: `update`
returns a `Cmd` rather than performing, and a `view` returns `Html`. Nothing in v1 *enforces* it —
with §3.2 postponed there is no way to say "this one must not suspend", so a `view` that reaches a
suspending call is a runtime failure at the JavaScript boundary rather than a compile error. When
`sync` lands, the author writes it on `update` and `view` and the compiler rejects the call,
naming the chain (§8). Until then the guarantee is conventional, not checked — and that is the
sharpest practical cost of postponing §3.2, listed there.

**Everything else about TEA is a platform package's API and is out of scope here.** The command
type, its cancellation vocabulary, the concurrency policy on a keyed command, key scoping, and
subscriptions are ordinary functions over thunks written in beni, needing no language support —
which is the point rather than an omission. They are specified in `boundary.md` §5.4, which
`boundary.md` §5.3 already names as the browser platform's shape. If any of them turned out to need
a language feature, that would be a finding against this proposal; none of them does.

*Amended 2026-10-22 (#597; the owner, Cesar, dashboard `node-log-q3`):* on a page, a command's body
now has the log context of the place where the command was made (`boundary.md` §9.8.16 (b),
amended the same day). To make a command therefore reads the calling fiber's log-context slot, and
17 functions that make one are now `impure`, `Cmd.perform`, `Cmd.log` and `Http.send` among them.
An `update` arm that makes such a command is `impure`, and the command that it returns depends on
the `Log.annotate`, `span`, `minimum` and `withSink` in force around it. So "`update` stays a pure
function of message and model" now holds except for the log context. `update` still performs
nothing, and the command is still an inert value that the runtime interprets, so the property
that this section protects, and time-travel debugging, stay.

---

## 7. Compilation

Decided 2026-09-15. This section replaces the `async`/`await` lowering the earlier draft chose, and
adopts P1 §7.2's, whose argument was right.

### 7.1 The rule

A function whose `suspends` bit is `false` compiles as today. A function whose `suspends` bit is
`true`, or still a variable, is lowered to a **suspendable form**: **L1, closures with join
points**. Each suspending call becomes "call the primitive; if it returned a value, continue
inline; if it returned a suspension, hand the rest of the function to the scheduler as a
continuation closure".
Lean's elaborator and Koka's monadic pass are this shape (`14/lean4` §0.1, `14/koka` §4.2).

**Why L1 and not a state machine.** P1 §7.2's reason is the one that holds: continuations are
functions, so the output stays ordinary closures and calls, which is what §9.5's code splitting, DCE
and renaming already handle, and locations stay exact without special discipline. L2 — a `switch`
on a state integer with locals hoisted to fields — is type-blind and backend-only, and its known
trap is that hoisted declarations must be unmapped or the debugger breaks; TypeScript shipped that
bug and is now deleting the whole transform for complexity (`14/regenerator` §0.1, §0.3, §3).

**Join points are mandatory.** A branch after a suspension must not duplicate the rest of the
function into every arm. Lean carries a `duplicable`/`nonDuplicable` flag on its continuation and
introduces a join point whenever `numRegularExits > 1`; `14/lean4` §6 states the consequence of
omitting it — "not slow code; it is exponential code size in nested branches". Xie and Leijen
measure the same shape from the other side: *"if we have a sequence of N statements, we may end up
with 2^N duplications"* (`14/koka` §4.2). Leijen's own unticked todo on the resulting bloat —
*"in effectful code we generate many join-points …, can we increase the sharing/reduce the extra
code"* — is the acknowledged cost of getting it right.

**Native generators (L3) stay rejected**, on the reason of P1 §7.2's four that survives contact with
this design: `yield` cannot cross a function boundary — it is a parse error inside an arrow
function, enforced by the grammar, not a runtime check (`14/javascript` §0.2) — so every effectful
lambda would have to be its own generator, and `14/effect-ts` §2.4 is what that costs when the
runtime abandons the iterator frame.

### 7.2 The synchronous fast path

This is the largest thing the decision buys, and it is a gain rather than a mitigation.

A `foreign suspends` primitive that completes synchronously — a cache hit, a `localStorage` read, a
lookup behind an async-shaped API — returns a value rather than a suspension, and the caller
continues **inline, on the same stack, in the same tick**. Koka emits exactly this: a call, an
`if (_yielding())` test, and two branches, with the non-yielding branch inlined straight-line *"so
the fast path reads like ordinary code"* (`14/koka` §4.2). **The microtask turn per effectful call
is gone entirely.**

Under native `async`/`await` that path does not exist, and the specification says it cannot. `Await`
wraps a non-promise with `PromiseResolve`, enqueues a reaction job with `PerformPromiseThen`, and
returns to the caller: *"there is no branch for 'the value was already there'"* (`research/16` §3.1,
quoting ECMA-262 §27.10.5.3). Measured:

| | ns/op | vs direct |
|---|---|---|
| direct call | **1.8** | 1× |
| `await` on a non-promise | 122–135 | ~70× |
| `await` on an `async function` returning a value | 117–129 | ~68× |

`research/16` §3.1 costs the earlier draft's own worked example: a memoising `getUser` that hits
cache 480 times in 500 pays 480 × ~120 ns ≈ 58 µs **and 480 event-loop turns** under
`async`/`await`, and neither under this lowering. **The old §7.2 — "the cost, stated plainly", and
the cache-hit argument that accepted it — is deleted, not softened. That cost no longer exists.**

### 7.3 A trampoline for tail calls

A deliverable, not a risk. CPS moves a recursive tail call inside a continuation closure, and beni
has no tail-call elimination: `core/List.beni` says `foldl` is `foreign` because "written in beni it
is a self tail call, which the code generator is not yet required to turn into a loop".

**Corrected 2026-09-18 — the loop landed and the folds left `foreign` with it** (`backend.md`
§8). Direct self-recursion lowers to `label: while (true)` with carried parameters in
`$in$<i>` slots and a per-iteration `const` prologue; `core/List.beni:68` and `:86` are ordinary beni
and there is no `foreign` value left in the repository with a function type in its signature. The
sentence above is kept because it was the argument for scheduling the loop first. What it costs the
lowering below is *not* nothing: a suspendable body that is also a looping body has to return a
continuation instead of executing `continue`, and the composition is worked in
[`plans/effects-plan.md`](../../plans/effects-plan.md) §2.2. The miscompile the ordering existed to
prevent has **moved rather than gone** — `core/List.js`'s `eq` and `compare` are JavaScript loops
that call a beni evidence function, which is the same hazard in the position static dispatch
created (plan §2.1).

Xie and
Leijen name the defect exactly — *"any direct tail-recursive calls are no longer directly
tail-recursive as they occur under a lambda now!"* — and Koka's backend answers it in the emitted
JavaScript with `{ tailcall: while(1) { … continue tailcall; } }`, carrying the same `_yielding()`
test at each suspension point and returning, on a yield, a continuation closed over the remaining
work (`14/koka` §4.2).

beni emits the same. A self tail call in a suspendable body becomes a `continue` in the trampoline.
A tail call between suspendable functions passes the caller's continuation along rather than
building a frame, so an effectful fold does not accumulate O(n) live frames either. Without the
trampoline an effectful fold over a long list overflows the JavaScript stack — which is
`typed-effects-review.md` §A4's first item, raised against P1's lowering and inherited here in
full, and which the earlier draft escaped only because the microtask queue resumed each
continuation on a fresh stack.

### 7.4 Stack traces and source maps

A deliverable, and this is what the decision is paid for with. Native `async` was giving V8's
zero-cost async stack traces and native debugger stepping for nothing (`14/javascript` §0.3); under
CPS they are bought.

- **Each continuation carries the source span of the call it resumes**, and the runtime keeps the
  chain of pending continuations, so a failure inside a suspended function reports a logical call
  stack rather than the scheduler's frame.
- **Each continuation is emitted at its original call's position**, and is named rather than
  anonymous. Koka's break after a suspension shows `_mlift_fetch_summary_10174`, a synthesised
  top-level function the user never wrote, with parameters reconstructed from the live set — and
  Koka has had no source maps at all since 2017 (`14/koka` §4.2). That is the outcome to avoid.
- **The hoisting hazard is documented in both implementations of the other transform.** TypeScript
  kept the original source-map range on a hoisted declaration and made it *"practically impossible"*
  to break after an `await` (`microsoft/TypeScript#14506`, fixed by `#16376`, which moves the
  mapping onto the assignment); regenerator's `hoist.js` records the same hazard from the other
  direction. `14/regenerator` §4.3's verdict applies to any lowering that moves code: *"not
  discoverable by testing that output runs; it is discoverable only by stepping in a debugger."*

`14/effect-ts` §7.6 is the warning against deferring this: the generator *"destroys the call stack
and the source location, and Effect paid for that twice"* — `Effect.fn`'s two synthetic `Error`s and
a rejected build-time AST transform. A fixture suite for traces and for stepping ships with the
lowering, as `?`'s did.

### 7.5 Two-tier scheduling

Now achievable, and it was not before.

**An operation counter alone does not fix fairness, and Effect is the proof.** `research/16` §2.3
measured an `Effect.sync` chain of 2,000,000 operations with a `setTimeout(…, 0)` armed at the
start: the fiber yields ~977 times, the counter works perfectly, and **the armed timer fires after
361 ms**. A microtask is not a yield — it does not reach rendering or timers — so the page is frozen
for the duration. `research/16` §3.3 measures the same thing without Effect: a tight `await` loop
starves an armed `setTimeout(0)` for its full 274 ms.

**The fix is a macrotask escape, and three JavaScript-targeting runtimes arrived at it
independently** (`research/16` §4.7): Effect's `MixedScheduler` escapes to `setTimeout(…, 0)` every
2048 nested microtask drains, Cats Effect's `BatchingMacrotaskExecutor` every 64 fibers, and
kotlinx.coroutines every 16 messages — using `window.postMessage` in the browser to dodge
`setTimeout` clamping, with the reason in its KDoc: *"not to starve animations and non-coroutines
macrotasks."*

**The budget.** Run continuations in microtasks for throughput; escape to a macrotask every **64**
resumptions. `research/16` §5.5: *"the constant should be closer to Cats Effect's 64 or Kotlin's 16
than to Effect's 2048"*, because §2.3 measured what 2048 buys — Effect's is two to three orders of
magnitude too large for a browser. §5.5 also says it is *"the one number in this report that should
be a `foreign`-configurable platform constant rather than a language decision, since a server
platform wants it large and a browser platform wants it small"*, so 64 is the browser platform's
default and the number is not in the language. The mechanism is a counter on the current scope,
incremented at each suspension point, and one `await`-shaped park on a macrotask when it trips: a
dozen lines, not a second runtime.

**What it costs, stated with the measurement's limits.** `research/16` §3.3 priced a macrotask
yield every 2048 suspension points at **5.0× throughput** for 1.1 ms timer latency instead of
274 ms. At 64 the throughput cost is larger and was not measured. Every figure in `research/16` is
from Node, and its §6 — its own list of what it could not settle — names the missing experiment as
the single most valuable thing absent from it: a
`requestAnimationFrame` latency histogram at budgets of 16, 64, 512 and 2048, in Chrome and Firefox.
64 is therefore a starting value with an experiment attached to it (§11 Q3a).

*Amended 2026-10-04* (`backend.md` §15.11, *A render at the end of a turn*; research 56 §6.1).
Two platform hooks of core's scheduler. **`Task.onTurn f`**: every later drain runs as `f(drain)`,
so a platform can do its own work when a drain ends — the browser renders what the drain's fibers
sent. **`Task.fromHost f`**: `f` is a callback the platform registered with its host — a timer's —
and the fibers it resumes are drained when it returns, in the same callback, instead of on the
microtask the resumption would have queued; when a drain is already queued or running it changes
nothing. Neither changes which fiber runs when relative to another: a drain at the end of a host
callback runs exactly the work, in exactly the order, of the microtask it replaces, since nothing
else can run between the two. `Task.sleep`'s timer uses `fromHost`; a promise reaction does not,
because a throw inside one would become a rejection rather than the uncaught exception a defect is.

### 7.6 Bit-polymorphic functions

`List.map` with a pure callback should be a plain loop; with an effectful one it must be
suspendable. **Double translation**: two compiled bodies per bit-polymorphic function, selected
statically at each call site from the instantiated flags, with the suspendable copy used whenever
the flag is still a variable. js_of_ocaml does this at run time because it cannot know statically,
and needed a lambda-lifting pass to make it tractable (`14/ocaml5` §2.3).

**The fallback is now cheap where it was not.** If double translation does not land, compile every
bit-polymorphic function once in the suspendable form with Koka's `if (_yielding())` test after each
callback invocation (`14/koka` §4.2). Pure callers then pay **a predictable branch**, not the
microtask turn the old §7.2 would have charged them on every `List.map` in pure code. The risk
reverses: under the earlier lowering the fallback was the shape most likely to hurt, and under this
one it is tolerable. What Koka's own history warns against is letting that cost leak upward — it
added `fun`/`val` tail-resumptive operations and `linear effect` to escape it, *"three keywords the
user must choose between"* (`14/koka` §4.2), and this design has nowhere to put such a keyword,
which is a reason to land double translation rather than to rely on the fallback.

---

## 8. Diagnostics

Three errors carry this feature, and **only one of them is a v1 error**, because the other two
belong to §3.2's postponed `sync`. There is no set expression to print, which is the failure mode
the research found in Koka and Flix (`14/koka` §4.3, `14/flix` §7.5).

| Code | v1 | When | Shape |
|---|---|---|---|
| `flag_monomorphised` | yes | §4.3's extraction hazard | "`f` is used here with an effectful callback and there with a pure one. A `let` binding fixes which one it is; move it to a top-level definition, or inline it." |
| `must_not_suspend` | with §3.2 | a `sync` function suspends | names the constraint, then the chain: "`view` is `sync`, but it suspends. `view` calls `renderRow` (View.beni:12), `renderRow` calls `iconFor` (View.beni:40), `iconFor` calls `fetchIcon` (Icon.beni:8), which suspends." |
| `sync_boundary` | needs the bits in the type | a suspending function is passed where a `sync` one is required | as above, at the argument |

`sync_boundary` is listed as *unimplementable under §3.2 as drafted*, not as scheduled work: it
fires at an argument, so the requirement lives in a parameter type, and a keyword on a declaration
cannot get there. It ships when §3.2's open question is answered, and its answer decides whether
the bits stay out of the type language.

**Corrected 2026-09-18.** §3.2's question is answered (`research/17` §6.1): `sync_boundary` is
**not droppable**, so the bits do not stay out of the type language, and the table's third row is
scheduled work rather than a hypothetical. Two additions the table does not have. A `must_not_suspend`
chain that crosses a module boundary needs a **witness in the interface** — `checker.md` §7 keeps
`Interface.Provenance` deliberately out of the record, so there is no call graph with spans to walk
— and `sync_boundary` now also fires at an **evidence** argument, which is a slot the source never
wrote (plan §2.1). Both are specified in
[`plans/effects-plan.md`](../../plans/effects-plan.md) §2.5.

**Specified 2026-09-30 in §15.4**: `must_not_suspend` is `main`'s and a well-known `eq`/`compare`'s,
`sync_boundary` every argument position, and the chain stops at one hop per module (decision 7a).
`flag_monomorphised` is not built.

The chain in `must_not_suspend` is the whole diagnostic budget of the boundary check, and it is
what replaces the marker: the compiler knows the path and prints it, rather than asking the author
to have written a character at every link. Note that this is the one place the argument for
inference-without-syntax is *paid for in errors* — until §3.2 lands there is no boundary check at
all, and once it does, the chain is where a reader first meets a concept the source never names
(§9.2).

---

## 9. What this costs, honestly

### 9.1 The accepted risk: silent interruption points

A maintainer adds a log line to a leaf function. If that primitive suspends, every caller becomes
suspendable. Nothing fails to compile anywhere — types still check, no signature changes, no
reviewer sees anything — and a new interruption point appears in the middle of someone else's
charge-then-reserve sequence three packages away.

**The 2026-09-15 decision makes this sharper, not milder, and the document should say so plainly.**
Under the earlier lowering an interruption point was a microtask boundary and not much else. Under
a fiber runtime it is where a cancellation is delivered, where a finaliser fires, where a sibling
fiber interleaves, and where the scheduler may take the frame back (§6.2, §6.3, §7.5). §6.2's four
obligations are all defined *at those points*. So the thing the source does not show has become the
thing the concurrency feature is built out of — a first-class, user-visible concern — and the source
still shows nothing. `research/16` §3.3 puts the same point the other way round: `suspends` is not
the same bit as "can be interrupted", because a suspension point is also a point at which nothing
else can run.

There is no annotation to catch it, because this proposal has none. `sync` would not catch it even
once it lands (§3.2), because the sequence was never meant to be synchronous, it was meant to be
uninterruptible, and those are different properties. `bracket`'s uninterruptible acquire and
release (§6.3) is the right answer for a *resource* and no answer at all for a *sequence*. Two
partial answers remain:

- A `beni diff` that computes the published interface, including both bits, and forces the semver
  bump. This is what Elm already does for types and it catches every other API change too.
- Editor colouring, which shows suspension points on demand.

**This is a decision, not an oversight.** P1 pays a mandatory marker on every effectful call in the
language to make this class of change visible. This proposal judges the trade the other way, and
since 2026-09-15 judges it knowing that the stakes went up. A reviewer who thinks that is wrong
should argue §11 Q1.

### 9.2 Transparency versus control — the central unresolved thing in this document

Interruption points and suspension points are the same points. A design that hides suspension hides
where a fiber can be cancelled, where a finaliser fires, and where another fiber interleaves. The
2026-09-15 decision does not resolve that tension; it sharpens it, because the author has chosen
**both horns**:

- **Full control.** §6 takes all eleven primitives and Effect's cancellation semantics, which is the
  entire reason for owning the resume callback.
- **Full transparency.** §3 keeps the surface at zero — no marker, no names, nothing at any call
  site.

Every other system `research/16` §4 surveys that has the first has some written form of the second:
Kotlin's `suspend`, Swift's `await`, ZIO's and Cats Effect's effect type, Trio's explicitly passed
nursery — which Smith defends in precisely these terms, *"since nursery objects have to be passed
around explicitly, you can immediately identify which functions violate normal flow control by
looking at their call sites"* (`research/16` §5.3 row 2).

This document takes both anyway, and records it as a **deliberate bet** rather than an oversight.
The precedent that it is survivable is Kotlin: the bit on the declaration, unmarked call sites, a
gutter marker in the IDE, and the structured-concurrency story the rest of the industry copies — at
a scale no effect system in the research reaches. Kotlin is one data point and it is the only one.
This is now the thing in the document most likely to be wrong, and it is no longer a footnote.

### 9.3 What is given up relative to P1

- **Named effects.** No signature says "this reaches the network but only logs". §1 item 3 of P1 is
  gone. The counter-evidence is on this side: PureScript removed effect rows as "enormous work for
  developers … for no more actual guarantee" and "anti-modular in that you need a canonical
  location for an effect like DOM" (`14/purescript` §3) — and a platform-owned vocabulary is
  *more* centralised than PureScript's, not less. Roc built platform-declared effect tags on
  `Task` and removed them, and its community converged on "granularity is the platform's job,
  expressed as capability values, not the compiler's job, expressed as effect names"
  (`14/roc-zulip-effect-granularity`). Restriction at a useful granularity is a capability record
  passed as an argument, which needs no language support:

  ```elm
  type alias Payments = { charge : Cents → Receipt, refund : ReceiptId → ⊤ }
  ```

- **Sandboxing.** Same as P1, which also disclaimed it.
- **User-defined effects and handlers.** Deferred, as in P1 — and note `14/effekt` §1's warning
  that first-class effectful thunks are safe here *only because nothing is ever discharged*. The
  moment a handler can discharge an effect, a thunk escaping its handler is Effekt's `leak`
  counterexample, which is why that language made blocks second-class. P1 §9.1 says the type side
  already accommodates handlers; it does not.
- **Multi-shot resumption.** Not wanted.

---

## 10. Prerequisites

0. **An enumeration of the platform's primitives and its imposed signatures**, which §3.1 and §3.2
   both defer to and which neither can be decided without. For each one: is it first-order, or does
   it take or return a function whose bits matter? If all first-order, §3.1's keyword is enough,
   `sync` stays a declaration modifier, §8's `sync_boundary` is dropped, and the type grammar is
   untouched. If even one is higher-order, the bits belong in the type and §4.1's "the unifier is
   unchanged" is withdrawn. This is cheap, it is needed anyway to know how much of a program gets
   coloured, and **no surface decision should be frozen before it exists.**

   **Discharged 2026-09-15 by [`research/17-platform-primitives.md`](research/17-platform-primitives.md),
   and the answer is neither branch.** 54 of 71 projected primitives are first-order, so §3.1's
   keyword is enough and nothing needs `suspends` *inside* a signature — but six primitives and
   seven imposed signatures are functions the **host** calls back into beni synchronously, so `sync`
   needs an argument position and §8's `sync_boundary` is not droppable (report 17 §6.1). One bit,
   in one direction, on function-typed parameters only.
1. **`TypeStore.Func` is `{ param: Var, result: Var }`** — the checker's function type is curried
   and built by `Constrain.funcChain`, and `checker.md` §6.1's application rule is still written
   curried. The n-ary decision of 2026-09-14 has not landed. Flags have nowhere to live on a
   curried chain, so this comes first and nothing can be prototyped before it.

   **Corrected 2026-09-18 — landed, and the cost estimate moved with it.**
   `TypeStore.Structure.Func` is `{ params: Range, result: Var }` (`src/check/TypeStore.zig:249`),
   `Constrain.funcChain` is `Constrain.func` (`src/check/Constrain.zig:516`), and
   `Interface.Term.func` spends `lhs` on an `extra` range and `rhs` on the result
   (`src/resolve/Interface.zig:180-184`). Flags now have somewhere to live. What also changed is the
   price: `Func` is **already** 12 bytes and already the widest `Structure` payload, so
   `research/17-platform-primitives.md` §6.3's "free in size" — written when `Func` was 8 bytes —
   no longer holds. Two constant bits on `Func` grow `Structure` 16 → 20, `Content` 20 → 24 and
   `Descriptor` 40 → 44; two flag *variables* grow them to 24 / 28 / 48. Zero-growth encodings exist
   and are costed in [`plans/effects-plan.md`](../../plans/effects-plan.md) §3.
2. **`checker.md` §6.3** says a generalised scheme records per quantified variable its kind and
   equatable flag, and that "nothing else may be added to `Kind`". Flag variables are exactly such
   an addition and that paragraph needs amending.
3. **`boundary.md` §4** shape (b) must be rewritten: a platform effect is a `foreign` with bits, not
   a `foreign` at type `Task e a`.
4. **`fast-compiler.md` §3.1**'s Decided-2026-09-13 bullet must be marked as reversed.
5. **The fiber runtime itself**, which the 2026-09-15 decision makes the largest single deliverable
   in this proposal and the one with no beni precedent: §6.4's record, §6.5's eleven primitives,
   §6.2's interrupt path, §6.3's finaliser list, and §7.5's two-tier scheduler. `research/16` §5 is
   no longer a survey of what such a runtime could be — it is this runtime's **specification**,
   field for field in §5.2, signature for signature in §5.3, and §5.3's "runtime must promise"
   paragraphs are the test list. `research/16` §6 is the list of what it does not settle and is
   therefore this deliverable's first open work: no figure anywhere was measured in a browser,
   `Queue` and `RateLimiter` were reasoned from the fiber record rather than read from Effect, the
   parent-chain cancellation check §6.4 recommends was reasoned about and not measured, and
   unhandled-rejection behaviour was checked only on Node.
6. **The formatter.** `01-solution-space.md` §5 sub-decision 9: "whatever beni adds, the formatter
   rule is part of the feature." This proposal adds two keywords and no expression syntax, which is
   the smallest formatter surface of any option considered — but the `<|`-plus-lambda rule that
   `14/elm` §0.2 identifies as Elm's actual binding constraint is worth doing regardless of this
   document, and is the only intervention the Elm evidence says is certainly worth it.

**What static dispatch, adopted 2026-09-18, did to this list**
([`static-dispatch-spike.md`](static-dispatch-spike.md)). Item 2 still stands and is unaffected:
`Kind` was *not* added to — a method constraint lives in a per-variable constraint set beside the
kind, and that set, with its interface encoding, is now the precedent for where a flag variable
could live. Item 0 gains a case it did not have: **evidence is a hidden function-typed leading
parameter**, so every constrained call passes a function whose bits would matter, and the
higher-order question item 0 asks about platform primitives now has an affirmative answer inside
`core` regardless of what the platform turns out to need. Item 3 is unchanged, and `boundary.md` §4
has meanwhile acquired a second unenforced rule of its own — a `foreign` with a `where` clause —
which any rewrite of shape (b) has to account for.

**Updated 2026-09-18.** That rule is now enforced, as `boundary.md` §4's **check 4**:
a sibling export takes evidence count + declared arity parameters. The check counts parameters; it
cannot see what the sibling *does* with them, and `core/List.js`'s `eq` and `compare` call `m0` from
inside a JavaScript `while` loop. That is report 17 §1's kind (i) — a host-called beni callback — in
the one place the report's own grep for a parenthesised arrow in a `foreign` signature cannot find
it, and it is `foldl`'s miscompile in a new position. [`plans/effects-plan.md`](../../plans/effects-plan.md)
is the work-up.

---

## 11. Questions for reviewers

1. **The accepted risk.** §9.1. Is invisible colouring the right trade, given that the failure mode
   is a silently-added interruption point rather than a compile error? Would `beni diff` plus
   editor colouring genuinely have caught the case you have in mind?
2. **Extraction.** §4.3 has no annotation to offer at the extraction point, which is what Flix uses
   to recover. Is a diagnostic enough, or does this force flag annotations back into the surface?
3. **The scheduler's constants, now that we own the scheduler.** The question this slot used to ask
   is answered: `research/16` §5.5 says the event loop suffices for ordering, for bounding in-flight
   work and for parking, and does **not** suffice for giving the frame back, and 2026-09-15 decided
   to own it. Three questions replace it.
   **(a) The budget.** §7.5 proposes 64 as the browser platform's default, from Cats Effect's 64
   and Kotlin's 16 against Effect's 2048. `research/16` §3.3's 5.0× throughput figure is measured
   at 2048, nothing was measured in a browser, and `research/16` §6 names the experiment that would
   settle it. What is the number, and who runs the histogram?
   **(b) Can the fiber record be lazy?** 692 B and 0.89 µs per fiber (§3.8) is cheap against an
   Effect fiber and expensive against a straight-line call. Most suspending calls never spawn, never
   join and never install a finaliser. Can §6.4's record be materialised only when something
   observes the fiber, so that a plain `httpSend` costs a continuation closure and nothing else —
   and does that survive `Task.scope`'s requirement that `children` be exact?
   **(c) What does a cancelled fiber's finaliser list cost?** §6.3 makes `bracket` a push and a
   flag, and an unwind walks the list LIFO with acquire and release uninterruptible. `research/16`
   measured the record and not the unwind, and `Queue`'s waiter-list removal (§5.3 row 10) runs on
   that path. What is the cost of cancelling a deep scope, and is LIFO-over-a-list the right
   structure?
4. **Parallel bindings.** §3.4 adopts `and`. Open within it: should a group's items be allowed to
   fail independently, so one failure cancels its siblings, or should the group collect every
   result? And is the ban on `<-` inside a group the right call, or should the last item of a group
   be allowed to bind the rest of the block?

5. **`?` in lambdas.** `language.md` §6.6 forbids it. Every realistic effect is fallible, so the
   callback people want is `λid -> getUser id?`, and it is banned. The lambda's own result is
   `Result`, so early return from it is exactly Rust's rule. Should the ban be narrowed?
6. **Two bits or one.** §2 splits `suspends` from `impure` because logging saturates a purity bit
   while a suspension bit stays sparse, and because a synchronous random generator breaks
   memoisation without colouring anything. Is `impure` worth tracking separately, or should the
   optimiser just be conservative about anything reaching a `foreign`?
7. **Double translation.** §7.6. Two compiled bodies per bit-polymorphic function, or one
   suspendable body with Koka's `if (_yielding())` test on every `List.map` in pure code? The
   2026-09-15 decision made the fallback much cheaper — a predictable branch, where under the
   earlier lowering it was a microtask turn — so the question is now whether double translation is
   worth building at all, and whether `research/16` §6's unanswered one (how a raced or bounded
   primitive interacts with a third compiled body) resurfaces under this lowering.
8. **`sync`, now that §3.2 postpones it.** The spreading worry this slot used to raise is
   withdrawn: `sync` propagates as a *check* down the call tree, not as an obligation to write the
   keyword, so the cost is one token per boundary and nothing in the tree below. Two questions
   replace it. **(a)** Is v1 shipping without any boundary check acceptable, given §1 calls the
   boundary question load-bearing — and what actually happens today when a suspending function is
   called from JavaScript expecting a value? **(b)** Enumerate the platform's primitives and its
   imposed signatures (§10 item 0). If any of them constrains a nested function type, `sync` and
   §3.1's `foreign` keyword both need the bits in the type, and §4.1's "the unifier is unchanged"
   goes with them. That one enumeration answers §3.1, §3.2 and §8's `sync_boundary` at once, and
   nothing about the surface should be frozen before it exists.
   **(b) is discharged, 2026-09-15**, by `research/17-platform-primitives.md`: the keyword is frozen,
   `sync` needs the type position, `sync_boundary` stays. **(a) is still open and is now the sharper
   half**, because `boundary.md` §5.4's promise that "`update` and `view` are `sync`" has no
   mechanism, and because check 4 counts a sibling's parameters without seeing what it does with
   them (§10). It is decision 1 of [`plans/effects-plan.md`](../../plans/effects-plan.md) §5.
9. **Bare `let` items.** §3.3. Is the type guard enough to keep this from becoming statements, or
   does the first request for `for` arrive the week after it ships? And should a pure bare item be
   a warning or an error?
10. **What is missing.** `01-solution-space.md` §5 lists ten recurring sub-decisions. This document
   answers evaluation order (8) and the formatter (9) and leaves parallel binds (6) open. What else
   in the seventeen reports does it ignore?
11. **Deterministic testing and fiber observability.** These are the two things owning the runtime
   buys that nothing else in this document claims, and that neither the earlier lowering nor P1
   could offer. A scheduler whose resumption order is ours can be made deterministic under a seed,
   which is a concurrency-testing story Elm has never had; a record carrying `outcome`, `observers`,
   `parent` and `children` (§6.4) is a supervision tree something could render, and `research/16`
   §1.4's complaint about Elm is exactly that `_Scheduler_spawn` has no outcome slot so nothing can
   learn what a spawned task produced. §6.6's honest claim today is only that `update` stays pure
   and `Cmd` stays opaque — Elm's story and no better. Are determinism and observability v1
   deliverables, and does committing to them constrain §7.5's budget or §6.5's primitives?

---

## 12. Alternatives

- **P1, `typed-effects-proposal.md`.** Named sets, mandatory `!`, CPS. Since 2026-09-15 the CPS is
  no longer a disagreement — §7 is P1's lowering — so what remains is the marker and the names, and
  §9.3 is the argument.
- **Do nothing but fix the formatter** (`01-solution-space.md` row A). Zero language cost, and the
  only row the Elm evidence certainly supports. Compatible with this proposal; do it either way.
- **Keep `Task` and the adopted `let x <- e`** (row B). Cheap, and gives up the bind in argument
  position and the single standard library.
- **P1 with the names removed but the marker kept.** The middle position, and the one the review
  argued for before Kotlin's precedent was weighed. If §9.1's accepted risk is judged unacceptable,
  this is where to retreat to: it is this document plus one character at each effectful call.
- **Full algebraic effects with handlers** (row G). Koka's let-generalisation hazard, no source maps
  after nine years, ~1,550 lines of Core passes, and Koka's own JavaScript Task library abandoned
  (`14/koka` §0.3, §4.1, §4.3).

---

## 13. Evidence index

`research/14-direct-style/01-solution-space.md` is the synthesis; per-subject reports cited above
are in the same directory. `research/15-flat-effect-syntax.md` is the cost measurement for
block-shaped versus anywhere-marker rewrites.

`research/16-fibers-and-concurrency.md` is complete as of 2026-09-15 and is the evidence base for
the lowering decision: §1 reads Elm's scheduler line by line, §2 reads Effect-TS 3.22.2, §3 is
original measurement on Node v24.19.0, §4 surveys six other systems, §5 is the primitive list, and
§6 is what it could not settle. §2.4 and §5.6 are the decision; §5.2 and §5.3 are §6's
specification; §2.3, §3.3, §4.7 and §5.5 are §7.5's. An earlier draft of this document described
report 16 as "§1 only and unfinished" and said its §5 "was never written"; that is out of date, and
P1 §6's claim to keep "the vocabulary research 16 says a `Task` runtime must have" now has a
section to be judged against — §5.6 finds it two primitives short, `bracket` and `race`.

`typed-effects-review.md` is the review of P1 this document came out of. Its §0.3 argued for the
native lowering that §7 has now reversed, and its §A4 raised the two costs §7.3 and §7.5 now
budget for — the de-tail-called effectful loop and the loop that never yields.

---

## 14. The inference step, as specified (2026-09-30)

**Status: normative** for the first slice of [`plans/effects-plan.md`](../../plans/effects-plan.md)
§4, the one the owner started on 2026-09-30 (decision 2): the checker infers both bits for every
function, joins them across calls, higher-order parameters, `where` evidence, recursion and
modules, publishes them in the interface and prints them in the dumps. **Nothing reads them yet.**
No diagnostic depends on them, and no emitted byte: every `emit/` golden and every run hash is
unchanged by this section. The `sync` check is the next slice and is not specified here. Where
this section and §3.1 or §4 disagree, this section is the later position; the Effect v4 evidence
it leans on is [`research/43`](research/43-effect-v4-and-the-inferred-bits.md).

### 14.1 The `foreign` keyword

```
Foreign := 'foreign' Rung lower_ident ':' Type WhereClause?
         | 'equatable'? 'foreign' 'type' upper_ident lower_ident*
Rung    := 'pure' | 'impure' | 'suspends'
```

- **The three words are contextual**, like `equatable` (`language.md` §2.4): a word is the rung
  only between `foreign` and the declared name, and stays an ordinary identifier everywhere else,
  so no existing program loses a name.
- **The rung is never omitted** (§3.1). `foreign name : T` is `foreign_effect_missing`, reported
  by the parser at the name; a word other than the three, `foreign pur name : T`, is
  `unknown_foreign_effect` at the word. Both are errors of the declaration, which is otherwise
  read as written, so the rest of the file still checks.
- **`pure` means total and non-throwing** (report 43 §9.3). A `foreign` that can throw or stop the
  program is at least `impure`, because an optimiser that drops an unused pure call must not be
  able to delete a crash. So `Debug.todo` is `impure`, with `Debug.log`.
- **What each existing `foreign` declares.** Everything in `core/` and the platforms is `pure`
  except `Debug.log` and `Debug.todo` (`impure`) and `Html.targetValue` and `Html.targetChecked`
  (`impure`: they read a live DOM node, whose answer can change between two reads). Nothing is
  `suspends` yet; the first `suspends` primitives arrive with the runtime.
- **The formatter** prints the word between `foreign` and the name. The AST needs no field (the
  word is the token before the name); the BIR declaration carries it (`Bir.Decl.rung`), so the
  frontend artifact's format moves.

### 14.2 What carries the bits

**One value on a three-point ladder, `pure ⊏ impure ⊏ suspends`.** §2's two bits enter the
inference only through a rung, and every rung is a point of this ladder (`suspends` implies
`impure`), so joining the two bits independently and joining the ladder compute the same thing.
The checker carries the ladder; the published record, the dumps and the later slices read the two
bits off it.

**A class is the union-find class of a type variable.** Every *function type* carries one — its
own class, so two function types that unify are one class, with no second structure beside the
store — and so does every *application of a nominal type* (§14.5). Records, tuples and type
variables carry none. Two classes are also joined, outside unification, where §14.3 says so.
This is §4.1's "the unifier is unchanged" made literal: nothing is added to `TypeStore` or to
`unify`, and the bits ride beside unification as a graph of `⊑` edges the checker solves after
every group of the module has been checked (§14.4).

### 14.3 The constraints

1. **A call joins its callee into its ambient.** `f a b`, `x.m a`, an operator's method, a type
   dispatch and a markup component each add `callee ⊑ ambient`. The *ambient* is the function
   whose body the call is in: a top-level or `let` definition's own arrow, a lambda's own arrow,
   and, for a top-level value with no parameters, its **evaluation class** — module-local, never
   published, printed by `dump --stage=types`, and what `sync` will read for `main` (decision 5).
   A lambda that is only passed along joins nothing (§4.2 rule 4). A dot-call answered by a
   record's field (`api.log s`, static-dispatch-spike.md §11) calls the field's function, so the
   field joins the dot-call's own arrow, which the call joined into its ambient.
   *Amended 2026-12-30 (#2834): **a read of a value whose body runs at its read is a call of its
   initialiser.*** A top-level value with a `where` clause, no parameters and a body that is no
   `lambda` runs that body at a read, with the evidence the read hands it, once per evidence
   (`Lower.memoArrow`; `language.md` §6's table; since #3415 only when its evaluation is pure and
   makes nothing, and otherwise at each read or call): a *thunk*, whose type is no function
   (checker-v2.md §12.5), and an *applied* function such as `h = compose h g` (`Convention`). So the
   read joins into its ambient the use's copy of each `where` method that the value's evaluation
   calls, and a class of its own at the level of the value's evaluation class. A method the body
   only hands on, in a lambda it returns or in a list, is called where that is called, through the
   read's type, so it is not joined (`run/ThunkReadHandsMethodsOn`). Which methods the evaluation
   calls is the set of generic method classes that reach the evaluation class in the last solve
   (`ThunkReads.calledMask`); an interface publishes the first 16, by evidence position
   (`Interface.Scheme.eval_methods`), and a read of an imported value joins every method past 16.
   The level is the one the last solve gave the class, and `Effects.run` solves again while a level
   rises or a method joins (`ThunkReads.seedOwn`). It is not the class
   itself: the class flows from the scheme's method classes, so a reader's demand would reach the
   scheme and every other reader. Another module's evaluation class is not published: its
   interface carries the level, pure, debug, impure or suspends (`Interface.Scheme.eval_level`), and
   whether a read of it does anything (`runs_at_read`): a level above `pure` or a method it calls.
   So `h = maxOf`, `h = λa b → maxOf a b` and `h =` a block that ends in `maxOf` publish the same
   interface, and a rewrite among them moves no importer. So a body that only calls `Debug` is `debug`
   in every module, which a pure function may call. The read is an effect site (§16.2), a binding the
   release optimiser keeps (`backend.md` §9 item 1); it was a switch point of the ownership walk
   too (`ownership-kernel.md` §13 item 12) until that item was withdrawn the same day (#3341). Before, the read joined nothing, so a helper `getZ ⊤ = zeroV` over an
   impure `make` was `pure`, a release build dropped an unread call of it, and the read of an
   impure thunk or applied function inside a pure function was accepted
   (`run/ThunkReadRunsEvidence`, `run/AppliedReadRunsEvidence`,
   `check/bad/ThunkReadInPureCallback`, `check/bad/AppliedReadInPureCallback`,
   `run/ThunkReadDebugInPureCallback`). For an `applied` function the body runs at the first call
   of what the read answers, so the class of the read's type, not the read's ambient, calls those
   methods: a direct call, a helper that answers the function, and a call of that answer are calls
   of the body, and a read that is never called runs nothing. A method the read
   runs must not suspend, because a read has no suspendable form: each read puts a `sync` demand of
   kind `read` on its copy of each method (§15.2 item 7), `must_not_suspend` at the read. Without
   it, a suspending method printed `NaN` in development and `[object Object]1` in release
   (`build/bad/ThunkReadSuspendingMethod`).
   *Amended 2026-12-31 (#3429, the manager's decision; the owner may reverse it): **an applied
   function's body runs at its read too.*** The sentences above about the first call of what the
   read answers are withdrawn. An applied function whose read can be seen is read through its read
   entry (`Convention.read`; `language.md` §6's table, amended 2026-12-31), and the closure the
   read answers runs none of the body. So a read of a thunk and a read of an applied function are
   one rule: the read joins the methods its evaluation calls, and a class at the level of its
   evaluation class, into its ambient, and not into the read's function type. A written call of
   the name is a read and then a call, so it joins the same into the code it is in. A method
   call, an operator, a derived `eq` or `compare` and evidence that name such a value also read
   and then call it, at each call, but no read is noted for them, so they join nothing: a hole
   older than this amendment, #3438. An applied function whose
   read cannot be seen is pure and calls no method, so the join is empty whichever reading is
   taken. `check/bad/AppliedReadInPureCallback` keeps `t1`, a read inside the pure function, and
   drops `t2` and `t3`, which read outside it and only call the closure inside: they check.
   *Amended 2026-12-31 (#3438): **a method answered by such a value reads it at each call.*** A
   wanted answered by a value whose body runs at its read — an own declaration, or an import that
   publishes `runs_at_read` — is noted as a read whose ambient is the wanted's method type, not
   the code around the use: a class at the body's level, and the answer's copies of the methods
   the body calls, each with the `read` demand above, are called by that type's class
   (`ThunkReads.answer`). Each call of the method then calls them. A method call and an
   operator call the method type where they are; a derived answer's argument flows into the
   derived method type (rule 7), and so into a derived row's bit; evidence is called where the
   callee calls its `where` method. So the hole of the amendment above is closed: inside a pure
   function each of these is `impure_callback`, as the written call is
   (`check/bad/AppliedMethodInPureCallback`), and `--release` keeps a call whose answer nothing
   reads (`run/AppliedMethodReleaseKept`, which printed `0` four times in release before). A method the body calls that suspends is `must_not_suspend` at the call, as at a written read (`build/bad/AppliedMethodSuspendingMethod`, which built before and dropped the rest of a suspending `mk`).
2. **Unification joins.** Two function types that unify are one class, and so are the expansions
   of one alias applied to one argument list when unification merges the two names without
   meeting their expansions (`Unify.throughAlias`).
3. **A reference to a top-level declaration instantiates its summary** (§14.4), own or imported:
   each class of the scheme gets a fresh class at the use, which gets the scheme class's rung and
   `d ⊑ c` for every scheme class `d` that `c` depends on. This is §4.2 rule 7 — top-level
   definitions generalise their bits — and it is what makes `List.map` serve a pure and a
   suspending callback with one definition. It is also §4.4's subsumption where it matters: a pure
   function passed where a suspending one is expected meets a fresh class, never its definition.
   *Amended 2026-11-06 (#1662): **a top-level value whose evaluation is not `pure` does not
   generalise its classes.*** A top-level value with no parameters is evaluated once, when its
   module is loaded, so each class of its scheme is the class of one value at run time. A fresh
   copy per use was unsound for a value that holds a cell: with `cellR = Ref.make λ⊤ → "initial"`,
   `Ref.set cellR slow` in one declaration and `(Ref.get cellR) ⊤` in another, the read checked as
   `impure`, and the value had two bodies (§16.2), `Main$cellR` and `Main$cellR$s`, so the write
   went into one cell and the read came from the other (`run/TopLevelRefSuspendingCallback`). This
   is checker-v2.md §8.4's value restriction applied to the bits, with the same argument: only an
   effect can make a cell, so a value whose evaluation class (rule 1) is `pure` made none, and rule
   3 stays sound for it. When the evaluation class is `impure` or `suspends`, every class of the
   value's scheme is **fixed**:
   - Every copy that a reference in the module makes of a fixed class is that class, as rule 4
     shares a local's classes, so a write through one use reaches every read. A class of another
     declaration's scheme that is one with a fixed class is fixed too (a setter's parameter), and
     its copies are shared the same way.
   - A scheme class that reaches a fixed class keeps that edge at every use: the use's copy flows
     into the fixed class (a setter that stores `λ⊤ → k ⊤`). A scheme class that a fixed class
     reaches gets the fixed class's final rung at every use (a reader's own arrow).
   - A fixed class is never sensitive (§16.2), so the value has one body and is evaluated once.
   - The precision lost is the module's. When one use hands the value a callback that suspends,
     every use reads the class as one that suspends, and a use in a `sync` position (§15) is
     refused, although each use had its own copy before (`check/bad/TopLevelFixedClassSync`).
     The refusal is reported once, where the demand is: a use of a fixed class adds no `sync`
     source of its own, because the copy is the class itself and reaches the demanded node.

   *Amended 2026-11-15 (#1788):* **a top-level value whose body may make something is fixed too,
   whatever its evaluation class.** A body makes nothing when it is a value by checker-v2.md
   §8.4's syntax, or a block with no statement whose every binding is a function or makes nothing
   and whose result makes nothing (`h =` a block `f = maxOf` then `f`). "Only an effect can make a cell"
   was false for core and the platforms: `Js.ref` is `pure` and makes one. With
   `slot = Js.ref λ⊤ → 0`, `Js.write slot sleeping` in one declaration and `(Js.read slot) ⊤` in
   another, the value had two bodies, `Main$slot` and `Main$slot$s`, the write went into one cell
   and the read came from the other, and the reader did not wait for the callback
   (`run/core/TopLevelJsRefSuspendingCallback`). §8.4's syntax is the one its top-level type rule
   reads: a value is a literal, a reference, a `λ`, or a tuple, list or record of values, and any
   other call and a constructor application are not. So a cell made by a helper
   (`slot = cellOf λ⊤ → 0`) and one that a block makes and closures capture are fixed with it, and
   a body that makes nothing made no cell. The precision lost is the same as above:
   a `pure` call whose result has a polymorphic callback in its scheme no longer gives each use its
   own copy. `Js.ref` stays `pure`: as `impure` it makes core's own `Schema.derivedInt32`, a
   polymorphic value over a monomorphic memo cell, an `impure_polymorphic_value`, and the type
   rule's hole of the same root is #2520.
   *Amended 2026-12-31 (#2520):* `Js.ref` is `impure` now (`boundary.md` §4.2), and
   `Schema.compiled` makes that memo cell under `Js.pure`. The rule of this amendment stays: a body
   under `Js.pure` is `pure` and may still make a cell, `Js.pure λ⊤ → Js.ref λ⊤ → 0`.

   *Amended 2026-12-30 (#3374, the manager's decision; the owner may reverse it): **a value whose
   body runs at its read is not fixed.*** The premise of the two amendments above is that a
   top-level value with no parameters is evaluated once, when its module is loaded. That is false
   for a value that takes evidence and whose body is no `lambda` (rule 1, amended 2026-12-30): it
   is evaluated at each read, once per evidence. So each read gets fresh copies of its classes, as a
   function's call does. Fixed, its classes were one class for every reader, and once rule 1 joined
   the read, one reader that handed an impure method made every reader impure: a read with a pure
   method inside a pure function was refused, in its own module and across modules
   (`run/ThunkReadersApart`, `run/ThunkReadersApartImported`). A thunk that makes a cell makes one
   each time its body runs, and its memo keeps one slot keyed on the identity of each evidence
   argument (`language.md` §6's table). Reads that pass the same evidence with no other read between
   share the cell and see each other's writes. A read that passes other evidence makes a cell of its
   own and evicts the slot, and evidence built at the read makes a new cell at each read
   (`run/ThunkCellPerEvidence`). Copying the classes per read stays sound for that cell for two
   reasons. First, checker-v2.md §8.4's value
   restriction keeps a cell's type one type. Second, a function read out of a cell is unknown code
   to a pure function, whatever its class. *Not closed:* the value restriction reads only the
   quantified variables at non-covariant positions. A method of a parameterised type is one
   function for every argument, `make : Int → Box x`, so `zeroV : a where a.make : Int → a` read at
   `Box Int` and at `Box String` passes the same evidence, and both reads get the one `Box` and the
   cell inside it: a write of `7` through the first is read through the second as a `String`
   (#3415). That hole is the type rule's and the memo's, not the classes'.
   *Amended 2026-12-30 (#3415, the manager's decision; the owner may reverse it): closed by the
   memo.* A value that takes evidence keeps its value only when its evaluation is pure and makes
   nothing (`language.md` §6's table, amended 2026-12-30). A thunk that makes a cell runs its body
   at each read, so each read makes a cell of its own and no two reads share one, whatever their
   evidence: `run/ThunkCellPerEvidence` prints 0, 0, 0, and `run/ThunkCellPerType` reads `Box Int`
   and `Box String` apart, in its own module and from another. The sentences above about reads
   that share a cell describe the memo before this amendment.

   The set of fixed values is read off the evaluation classes that the solve gives, so
   `Effects.run` solves again with that set until the set stops growing. It can only grow, because
   sharing only raises a rung. A module with no such value is solved once, as before, and emits the
   same bytes. The escape hatch is rule 3's own: a parameter (`mk ⊤ = Ref.make …` is a function and
   generalises its bits). *Not closed:* another module's use copies an imported value's classes
   fresh, so a write from another module into an exported cell, or through an exported setter,
   does not reach the reads of the module that defines the cell (#2126, the owner's decision).

   *Amended 2026-12-31 (#2126, the manager's decision; the owner may reverse it): **a write from
   another module may not raise a fixed class.*** The sentence above described a hole: with
   `pub cellR = Ref.make λ⊤ → "initial"` and a reader `callIt` in module `Cell`, a module that
   stored a function that suspends, `Ref.set Cell.cellR replacement`, was accepted, and `callIt`
   called it as one that cannot suspend: it printed the waiting task, and later stopped with a
   `TypeError` in `Task$deliverable`. The defining module's reads call a fixed class at its final
   rung, and another module's copy is fresh, so the rung is a demand on that copy: the interface
   publishes it on the class as a `sync` demand with the bit `cell`
   (`Interface.EffectBlock.cell_bit`), and none when the class suspends. A class of a scheme that a use's copy flows into a fixed class through (a
   setter's parameter, one with the cell's class or one whose copy a stored λ calls; the second
   bullet above) carries the lowest such rung the same way. An importer whose copy rises above it
   is refused with **`cell_rung_raised`**, at the write, naming the declaration it went through,
   the published rung and the chain that makes the copy rise (§15.4)
   (`check/bad/CellWriteFromAnotherModule`, `check/bad/CellWriteThroughSetter`). A use in the
   defining module is unchanged: its copy is the fixed class itself, which a write raises, so the
   demand is never applied there. The guarantee is §15's: no function that suspends reaches code
   that calls it as one that cannot. A registry still takes handlers from other modules that do
   not suspend (`run/CellHandlerFromAnotherModule`), and a module that wants handlers that suspend
   stores one itself, or its readers call the cell's class as one that may. *The precision lost:*
   a class is a class of a type, so the checker cannot tell a write from a read whose function an
   importer joins with another (`if c then (Ref.with Cell.cellR identity) else slow`). Such a join
   is refused too, although only a write breaks the guarantee; inside the defining module the same
   join raises the fixed class. A λ around the read is a class of its own and is accepted:
   `if c then (λ⊤ → (Ref.with Cell.cellR identity) ⊤) else slow`.

   **Only a class another module can write gets the demand** (`EffectsBlock.writable`): a class
   that is a function type or holds one (§14.5), at a place of the scheme that is below a
   function's parameter, which the function may store; below an argument of a type that holds a
   cell (`MutableTypes`' `holds_mutable`), a function, or is a `foreign type`, whose contents beni
   does not see; or that is an application of a type that holds a cell or a function, whose one
   class (§14.5) is the class of what the cell holds and of its functions' parameters
   (`type Registry = Registry (Ref (⊤ → String))`; `type P = P ((⊤ → String) → String)`, whose
   function an importer takes out by a pattern and calls with a callback that suspends,
   `check/bad/CellNominalFromAnotherModule`). A class reached only through record fields, tuple
   elements, results and the arguments of a type with no function and no cell is a value no write
   reaches, so a join there is a read and is accepted: the field `cb` of
   `pub cfg = { cell = Ref.make 0, cb = λ⊤ → "x" }` joined with another. A fixed parser value
   `pub loudParser = Parser λs → …` joined in an importer with a parser that suspends is refused,
   as a read join of a cell is (above). A type variable's class gets none either: it
   carries realms and erasures, no read calls it at a rung, and a worker value
   `Worker.program { … }` fixes the classes of its message type, which a sender in another module
   fills with whatever it sends. The other reading, publishing every writable fixed class as
   `suspends`, keeps such joins but refuses every reader of the cell in a `sync` position (a page's
   `update`), a wider refusal for the same guarantee (CLAUDE.md rule 7).

   **The demand is `sync`, never `pure`.** A copy that rises from `pure` to `impure` is not
   refused, though the defining module calls the class as pure, which lets `--release` drop a call
   whose value nothing reads. A `pure` demand refused a real page: a nominal type has one class
   (§14.5), so the fixed `Html Msg` of a top-level view value is also the class of every function
   that a value carried by `Msg` holds, and a page that handed its `view` a model with an impure
   machine in it was refused, though nothing in the view calls the machine
   (`browser/tea/BallMachine`). That narrower hole, an impure function in a cell its module calls
   as pure, is #3527. Interface format 29.

   *Amended 2027-01-01 (#3527): **a call through a class another module may make impure is
   kept.*** The hole above has a second half that no demand closes. A write from another module of
   an impure function into a fixed class leaves the class `pure` in the module that defines it,
   and `--release` dropped a call through it whose value nothing reads (§16.5): with a platform's
   `handler = Js.ref λ⊤ → 0`, a setter `register f = Js.write handler f` and a reader whose
   `n = (Js.read handler) ⊤` nothing reads, `Hook.register bump` in the program made the
   development build count each call and the release build none (`run/CellImpureFromAnotherModule`).
   A `pure` demand on the write would close it, but it refuses a page that only reads: a nominal
   type has one class (§14.5), so the fixed `Html Msg` of a top-level view value is also the class
   of every function a value carried by `Msg` holds (`browser/tea/BallMachine`). So the class is
   **held** instead, and a held class is no demand and keeps its rung: it refuses nothing. After
   the last solve, `EffectPlan.hold` marks every `pure` fixed class that a `pub` declaration's
   summary has or flows into (only those can another module write), and every `pure` class those
   reach. A call whose callee is held is one the release optimiser keeps, as it keeps a call that
   may be impure, and nothing else reads the mark (`Dispatch.EffectSite.held`, beside `impure`):
   a question that refuses, such as `prerender_impure` or a `view` `let` that may have an
   effect, reads `impure` as before. The interface publishes the mark on the class
   (`Interface.EffectBlock.held_bit`, bit 15 beside #2126's `cell` in bit 14; interface format
   30), and an importer's copy of a held class is held too, with every `pure` class it reaches.
   So a module that calls the function a getter of the cell answers, `h = Hook.current ⊤` then
   `n = h ⊤`, keeps that call as well. *The precision lost:* a call through a held class is kept
   where no write from another module happens, as any call that may be impure is.
4. **A reference to a generalised local `let` binding shares its classes** (§4.2 rule 7): its
   instance and its definition are one class, which is §4.3's extraction hazard, accepted.
5. **An annotation's arrows are inferred, never promised.** The annotation says nothing about
   bits, so the scheme callers instantiate and the reading the body is checked against are one:
   their classes are joined, position by position, the `where` clause's method types included —
   the body calls its evidence through the reading's givens, and callers see the scheme's.
6. **A `foreign`'s rung is its own arrow's.** Its `where` evidence joins its own arrow — evidence
   is handed over to be called during the call, as `core/List.js`'s `eq` loop does. A function
   type in a *positive* position of the signature (one the host makes and hands back: a returned
   function, a callback's own argument) gets the rung too. Every other function type in the
   signature — a beni function handed to the host, which may spawn it, store it or call it later
   — is independent of the call (report 43 §9.6). That is unsound for exactly one kind, a callback
   the host calls synchronously during the call; the `sync` step closes it, since such a callback
   must be `sync` (`plans/browser-decisions.md` W8). For `impure` alone the gap stays open until
   then, and nothing reads `impure` before it. *Amended 2026-09-30, when the release optimiser
   began reading `impure` (§16.5):* the gap is closed at the one `foreign` that calls a callback
   during the call and was declared `pure`, **`Task.andThen`, which is now `foreign impure`**
   (§16.1), so a hand-written `Task.andThen x k` is kept whatever `k` is. Joining every `sync`
   callback into its `foreign`'s own arrow was tried and withdrawn: most such callbacks are called
   later (a page's handler, `Task.start`'s observer), and the join carried a suspending callback's
   rung into the call too, so a `sync_boundary` error gained a second, cascading `must_not_suspend`
   at its caller.
   *Amended 2026-11-08 (#1697): erased types and `entry` records.* The rule above reads only the
   function types *written* in a signature. A function type can also reach the host through a type
   variable — `Js.from : a → Value` takes any value, `Js.to : Value → a` makes any value — and
   through a record the runtime calls with no beni call between. The checker did not see either,
   so a host-made `send` was `pure`, and the release optimiser removed a call to it: on
   `browser-inline`, `Sub.on K (λsend → …) Got` and `Cmd.perform λsend → …`, written in `main`,
   sent nothing under `--release`, with no diagnostic. Two additions close the class:

   - **A type variable that occurs once in a `foreign`'s signature is an erasure** (its `where`
     types not counted). It is on one side of the boundary: the host *receives* the value (the
     variable is in a negative position, as in `Js.from`) or *makes* it (a positive position, as in
     `Js.to`). Its class carries that side (§14.6, the `erased` bits). At each use, the checker
     walks the type the variable is instantiated with, once every class is final: each function
     type in a position the host makes is `impure` — the value itself when the host makes it, a
     parameter of a function the host receives, and so on, a parameter flipping the side — and so
     is each nominal application that holds a function in such a position (§14.5). A function the
     host receives keeps its own class: it is beni's, and the host calls it. A variable that occurs
     twice (`Js.same : a, a → Bool`, `Js.read : Ref a → a`) is not an erasure: the host hands back
     only the values beni gave it.
   - **When the erased value is itself a type variable, the use marks it**, so a beni declaration
     that erases its own parameter (`Schema.toHost : a → Js.Value`) publishes the same side to its
     callers. A variable that the erased value only holds is not marked: core's `List` erases a
     `List a` and a callback `a → b` to run them in the host's loops, which call the callback with
     the list's own elements, never with a value the host made. Marking those made a
     `Url.Parser.oneOf` impure and refused three prerendered pages (`prerender.md` §3.1).
   - **A nominal value the host receives is not raised.** Its one class (§14.5) holds its own arrows
     too, and core's `List` erases every element it stores, so raising it made every function-holding
     element of every list impure.
   - **An `entry` record parameter is an erasure that the host receives**
     (`boundary.md` §5.2, `ownership-checker.md` §30.3): the runtime receives the record and calls
     its functions. The same walk applies to the declaration's own scheme, and here a nominal value
     that the record's functions return is raised as well: the runtime runs what it holds — a
     command's body — with arguments it makes. So `Tea.element`'s `Cmd msg` is `impure`, and a body
     written where that class is monomorphic keeps every `send`.

   The rule gives `impure`, never the `foreign`'s own rung: the rung describes the erasure, which
   does nothing, and says nothing about what the host does with the value. It never gives
   `suspends`, so no `sync` demand and no second body changes. A generalised class needs none of
   this — the lowering keeps a call whose callee class is a scheme class — so the defect, and the
   rule, concern a monomorphic class: a lambda written in `main` or in another top-level value.
   Measured on the branch: the release output of every `examples/` application and of 340
   `browser/` pages is byte-identical to master's; only the two fixtures that pin the defect,
   `browser/inline/SubStartSends` and `browser/inline/PerformSends`, change.
7. **A derived `eq` or `compare` joins its context.** The derived function calls the evidence of
   each context entry, so each entry's method type `⊑` the method type it answers.
8. **Recursion needs nothing.** A binding group's members share their variables until the group is
   generalised, so the group is one graph; declarations that depend on each other only through
   their annotations are solved together to the least fixpoint (§14.4).

### 14.4 Summaries

A top-level declaration's **summary** is what rule 3 instantiates: the classes of its published
scheme — the body and its `where`-clause types, walked in the scheme's canonical order — and, per
class, the rung it reaches and the other classes of the same scheme that reach it. A `foreign`'s
summary is rule 6; every other declaration's is read off the graph of its body.

- **When.** After P5 (checker-v2.md §5), once every group, nested check and derived context has
  added its edges, and before P6 and P8. An own reference recorded during P4 is resolved then,
  through the summary of the declaration it names. Declarations are solved in dependency order,
  the order of their references; a set that depends on itself — two annotated declarations calling
  each other — is iterated until no summary changes.
- **Cost.** Linear in the edges per declaration for the rungs, and one pass per 64 scheme classes
  for the dependencies (a bit set per node), so a scheme of `k` classes costs `⌈k/64⌉` passes over
  its body. The plan's bound (§3 there: check ≤ +10 %, emit ± 0) is measured, not assumed.
- **Determinism.** Everything is indexed by store variable and declaration index, both input
  derived; no order depends on a hash or a thread (CLAUDE.md rule 5).

### 14.5 Nominal types carry one hidden class

A function type written in a **constructor field** of a `type` declaration is fixed at the
declaration; it is not an argument that unification can carry from the value that went in to the
function that comes out. `type Parser a = Parser (String -> Maybe ( a, String ))`, a decoder, a
generator, a capability record behind an opaque type all store functions that way. Report 43 §9.7
weighs three answers: a constant `suspends` saturates the standard library; a constant `pure`
checked at the constructor forbids the capability the type exists to hold; a hidden class per use
of the type is precise. **This step takes the third**, report 43's recommendation:

- **Every application of a nominal type is a class**, `Parser Int` included, like a function type.
- **A constructor joins its fields into its type.** Where a constructor's type is built for a use
  — a construction or a pattern — every function type and every nominal application written in its
  field types (through alias expansions, stopping at the declaration's type parameters) is joined
  with the application the constructor returns. So one class per use of the type, shared by all
  its arrows: `Parser (λs -> …)` and `case p of Parser run -> run s` meet in the class of
  `Parser a` there, and a summary that runs a parser depends on its parser argument's class.
- **Recursive types share it**: `type Stream = Stream (() -> ( Int, Stream ))` names `Stream` in
  its own field, and that application is joined too.
- **A type without a function in its fields** has classes nothing ever joins, which cost the
  checker a variable it already had and the record nothing (§14.6 writes only what carries
  information). A `foreign type` has no constructors: its values are the host's (`Html msg`,
  `Program`), and a function stored in one is the host's to call, which is the `sync` step's.

### 14.6 The interface

Interface format 8 → 9 (`iface_bytes.format_version`): **a scheme gains one word, `effects`**,
the `extra` offset of its effect block, or `no_terms` when every class of the scheme is pure and
independent (so most schemes cost the word and nothing else). The block, in words:

```
class_count
class_count × { rung, dep_count, dep_count × class }
site_count
site_count × { class, root, step_count, step_count × step }
```

- A **rung** is `0` pure, `1` impure, `2` suspends. A class's **deps** are classes of the same
  block, ascending.
- *Amended 2026-11-08 (§14.3 rule 6's amendment, #1697):* a class word also carries **`erased`**
  in bits 10–11: bit 10 when the class is a type variable that the host receives, bit 11 when the
  host makes it. A class with either bit is worth writing. Interface format 22 → 23.
- A **site** is one function type or nominal application of the scheme that belongs to a class
  worth writing — one with a rung, a dependency, a dependant, or multiple scheme
  variables joined to the same class. Pure shared classes retain their joins across
  module boundaries. Every store variable of such a
  class gets a site, so a class split across two variables (§14.3 rule 4, §14.5) arrives joined.
- A site is found by a **path**: `root` is `0` for the scheme's body and `k + 1` for its `k`th
  `where`-clause type (quantifiers in scheme order, each quantifier's constraints in the order the
  record writes them), and each **step** is `kind << 28 | index`: `0` parameter `i`, `1` result,
  `2` argument `i` of an application, `3` tuple element `i`, `4` record field `index` (a
  `SymbolIndex`, the field's name), `5` a record's extension, `6` an alias's expansion. The
  reader follows the path through the variables it has just built; an alias's expansion is walked,
  never its argument list.
- **Order.** Sites in a depth-first walk of the scheme, parameters before result, arguments and
  elements in order, fields by name text, the body before the `where` types, each variable once;
  classes in order of their first site. Nothing in the block depends on symbol ids or `--jobs`.
- **The firewall.** The block is hashed with the record (`fast-compiler.md` §8.1), so a
  dependency whose bits change moves its hash and its dependents are re-checked. `entry_bytes`
  6 → 7 embeds the record, and the frontend artifact 8 → 9 carries §14.1's word.

### 14.7 What the dumps print

`dump --stage=interface` and `dump --stage=types` print a class after the type it belongs to;
diagnostics never do, so no message's text moves:

- a function type prints its class after its result: `Request -> Response !suspends`; a nominal
  application, and an alias of a function type or a nominal application, after the name, in
  parentheses where it is an argument: `List (Parser a !e1)`;
- the class is the join of its rung, its own name if another class depends on it, and the names of
  the classes it depends on: `!impure`, `!e1`, `!(impure | e1 | e2)`; `suspends` absorbs the rest,
  and a pure class nothing depends on prints nothing;
- names are `e1`, `e2`, … in order of first print, one namer per declaration shared by its locals;
  a function-typed result is parenthesised when its own arrow prints a class, so
  `Int -> (Int -> Int !e1) !impure` cannot be misread. An effect-bearing named
  result is always parenthesised: `Int → (Cmd msg !impure)` constructs data
  purely; `Int → (Cmd msg !impure) !impure` also performs impure work while
  constructing it;

- `dump --stage=types` prints a top-level value's evaluation class, when it is not pure, as
  `  -- evaluates: impure` after its scheme.
- A class the printed type does not show — a function field inside a record alias, which prints
  by name — is still named where another class depends on it: `callApi : Api -> Int !e1` says
  the arrow depends on a function inside `Api`.

`List.map : List a, (a -> b !e1) -> List b !e1` is the whole feature on one line.

### 14.8 What this step does not do

- **No `sync`, no diagnostic about a bit, no lowering.** Those are the plan's next slices.
- **Library traversal order** (§5, decision 8) waits for the sequence decision.
- **A schema's generated parse and print** will join their `via` conversions' classes when they are
  generated; today `build` refuses a schema, and a published schema member has no block.
  *Amended 2026-10-02:* [`schema.md`](schema.md) §13 specifies this. `Schema` and `Conversion`
  applications carry two directional classes instead of §14.5's one, and `core/Schema`'s builders
  join through a compiler-known table.
- **Markup's host-called functions** — a handler, a `For` row, a `Show` body, an `Html.map`
  function — are the host's to call and independent of the element, as rule 6's parameters are;
  checker-v2.md §25.6 makes each one `sync` in the next slice. *Done 2026-09-30: §15.2.*

---

### 14.9 Declaration totality (owner, 2026-10-21; #618)

The effect rung and termination are distinct facts. The checker publishes a
**total bit per declaration**, beside its effect summary. Total means a
saturated invocation terminates, throws nothing and produces no observable
effect after its arguments have been evaluated. The bit is true only for a
pure declaration whose execution calls are all known and total, with no
recursion reachable through those callees. Self-recursion and mutually
recursive components are non-total, including callers that reach them.
Unresolved higher-order, local-function and evidence callees are not assumed
acyclic because no static edge was found. The analysis is conservative; false
means no proof, not a refusal of the program.

`foreign pure` declarations and execution inside `Js.pure` are total by their
existing trusted contracts. A `Js.pure` call still evaluates its argument
formation. Other function formation does not invoke its body; a declaration
whose body is a lambda describes invocation of that lambda. Ordinary callees
are checked from the resolved declaration graph, never a name whitelist.

The graph is computed after method elaboration, before publication, by iterative
dependency settling with no count or depth caps. Starting false, total(d) is the
least fixed point of eligible(d) and all total(callee). Eligible declarations
with no outstanding dependencies seed the worklist. Proven targets settle their
reverse edges once, with one decrement per edge even for duplicates. A recursive
cycle and its callers never drain; unknown and disqualified nodes never seed.
This takes O(V + E) work. Interface version
14 → 15 adds a 0/1 total word to each scheme (16 → 20 bytes). Entry version
13 → 14 embeds the new interface; dispatch version 14 → 15 carries the same
fact for private declarations in byte 2 of an effect declaration row. Loaders
validate the bit and reject old versions as cache misses. It is hashed with
the interface: a body edit that flips the bit propagates through the ordinary
interface firewall. No source syntax or frontend artifact changes.

Native operations use the single shared compiler operator contract: exact core
identity, saturated arity and no hidden evidence. Such a call executes the
primitive, not an apparent BIR self-call such as `add a b = a + b`. Partial
indexed reads and writes do not gain a total proof. A string-comparison
primitive follows its actual core String.compare declaration, using an own
declaration edge inside that module and the published fact elsewhere.
A `key_compare` primitive is the same call on a string key. Totality reads
only the interfaces of this module's transitive dependencies, which are final
when it starts; any other may still be being published. A module that does not
depend on `String` therefore has no String.compare proof, whatever order
modules finish in (`fast-compiler.md` §10).

A consumer may eagerly evaluate a saturated call only when the target's bit
is true **and each argument expression is pure-total**. Arguments retain source
order, including when one throws. Unknown calls and partial operations stay
in the selected arm. The markup classifier uses an uncapped iterative
worklist; it does not introduce another termination analysis or retain a
persistent memo. Unicode behavior and body-change invalidation are tested
through the compiled program and cache, as are hidden-arm effects and throws.

## 15. The `sync` step, as specified (2026-09-30)

**Status: normative** for the second slice of [`plans/effects-plan.md`](../../plans/effects-plan.md)
§4, decided by the owner on 2026-09-30 (decision 1: `sync` ships in the first cut). It is the first
reader of §14's bits: the checker refuses a function that may suspend wherever the program demands
one that does not. Still no lowering and no runtime: **no emitted byte and no run hash changes**.
Where this section and §3.2 or §8 disagree, this section is the later position; §3.2's declaration
modifier (`sync f = …`) is not built — the boundaries below are the platform's and the language's,
and a user who wants one of their own passes the function to a `sync` position.

*Amended 2026-10-03 by the owner:* **every package may write `sync`.** The restriction below —
`misplaced_sync`, *"only a platform package may write `sync`"* — is withdrawn: it bought no
guarantee (rule 7), since a `sync` mark only adds a check. A user package may mark a function
parameter `sync (A → B)` in an ordinary signature exactly as a platform does, so a library can
demand callbacks that do not suspend. `sync` stays out of `foreign`, which only platforms write.
Whether §3.2's declaration modifier (`sync f = …`) is also built is the specification's to
settle, before code; `misplaced_sync` keeps whatever role is left for it (a mark in a position
that cannot carry one).

### 15.1 What is refused, and what is not

**"May suspend", never "must"** (report 43 §9.5). A class whose rung is `suspends` — because it
calls something that can park its fiber, even rarely — is refused at a boundary. There is no
run-time check shaped like Effect's `runSync`, which fails only when a fiber *actually* parked and
so passes when a cache hits and crashes when it misses.

A **demand** says of one class, "this must not suspend". It is not a rung and not a type: nothing
is added to `TypeStore` or `unify`, and a `sync` function unifies with an ordinary one (§3.2's
sentence, withdrawn on 2026-09-18 for the type position, is true of the representation: the demand
rides beside unification, as §14.2's classes do). `impure` is never refused; the optimiser that
reads it does not exist yet. *Amended 2026-12-29 (#981; built the same day, slice R1, #3338):* except where
`pure` marks the function (§17.4, amended the same day; `language.md` §5.4's `sync` row): a `pure`
demand says "this must neither suspend nor be `impure`", travels as a `sync` demand does (§15.3), and a
class that reaches `impure` there is `impure_callback` (§15.4). *Amended again the same day (the
owner, on #3342):* **a `pure` demand does not count `Debug`.** Beside each class's `impure` bit the
checker infers a second, `effectful`: impure by something other than core `Debug`. Every source of
`impure` sets both, except a use of a value core's `Debug` module exports, which sets `impure` alone.
The two bits join alike, through calls, handed functions and a wrapper's parameter, as `impure` does
(§14.2 to §15.3), and `effectful` is written beside `impure` in a declaration's record, so a wrapper in
another module whose only impurity is `Debug` is pure to its callers' demand. A `pure` demand reads
`effectful` and `suspends`; everything else reads `impure` as before, so the release optimiser still
never moves or drops a `Debug.log` in such a function. The exception is sound because `Debug` reaches
no cell and runs no fiber, and it never ships because `--release` refuses a build that reaches
`Debug` (`debug_in_release`; `ownership-kernel.md` §13 item 14, (P)).

*As built (2026-12-29, #3338):* the checker carries the two bits as one four-point level, `pure`,
`debug` (impure through `Debug` alone), `impure` and `suspends` (`src/check/Effects.zig`, `Level`);
every reader but a `pure` demand reads `debug` as `impure`. A declaration's class word in the
interface record has bit 12 for `effectful` and bit 13 for a `pure` demand (interface format 25), and
a lowered module lists the function types its source marks `pure` (frontend artifact format 33). A
dump spells a `pure` demand `!pure` where it spells a `sync` one `!sync`; a class impure through
`Debug` alone still dumps `!impure`. A `pure` demand broken by a class that suspends says "may
suspend", one broken by impurity "may be impure"; both are `impure_callback`.

### 15.2 Where a demand comes from

Six places, each a boundary where a beni function is called by something that cannot wait for it
(and a seventh, added 2026-09-30, where a value is computed by something that cannot):

1. **A `sync` parameter of a `foreign`.** A platform writes `sync` before a function type the
   sibling may call synchronously — W8 of [`plans/browser-decisions.md`](../../plans/browser-decisions.md):
   a `foreign` that receives a beni function the sibling may invoke declares it `sync`:

   ```
   TypeAtom := … | 'sync' '(' Type ')'     -- a function type, in a `foreign` value's signature only
   ```

   ```elm
   pub foreign pure onInput : sync (String → msg) → Attribute msg
   pub foreign pure program : { init : model, update : sync (msg, model → model), view : sync (model → Html msg) } → Program
   ```

   The word is **contextual**, like the rung: it is the marker only in a `foreign` value's
   signature, directly before `(`, and an ordinary identifier (a type variable) everywhere else.
   It marks the one function type written inside the parentheses — a record field's, a list
   element's, a parameter's — and nothing nested inside it. It must mark a **function type written
   out**, and one the platform **receives**: an argument position of the declaration's own arrow,
   at any depth inside it, but not a parameter of a parameter (a function the platform itself hands
   back to beni). Anything else is `misplaced_sync`, reported by lowering at the word; the
   declaration is otherwise read without the mark. Like the rung, it is a promise the platform
   author makes about the sibling; `boundary.md` §4's checks do not read the JavaScript to test it.

   *Amended 2026-10-02 (the owner's decision R47-4, `plans/browser-decisions.md`):* **a platform
   package may write `sync` in the signature of any top-level declaration**, not only a `foreign`'s,
   so a runtime piece moved from JavaScript to beni keeps its "must not suspend" (`Browser.program`'s
   `update` and `view`, the effects host). The word is the marker in every top-level annotation, in
   every package, directly before `(`, and an ordinary type variable everywhere else (a `let`
   annotation, a type alias, a type's constructor); what it may mark is unchanged. The one spelling
   this takes from a top-level annotation is a type variable named `sync` written directly before a
   parenthesised type argument (`Pair sync (Int)`, two arguments until now), which is the mark
   there now — rename the variable. In a package that
   may not write `foreign` (`boundary.md` §2) it is `misplaced_sync` at the word, *"only a platform
   package may write `sync`"*, and the declaration is read without it — user code gets the same
   guarantee from any platform function it passes a function to, and a boundary of its own by
   passing to one. A mark on an ordinary declaration is a **demand in the declaration's own graph**,
   on the marked class, attributed to the word: so (§15.3) the summary publishes the class `sync`
   whatever the body does with it — every use, in any module, demands its copy — and a body that
   makes the class suspend itself (by unifying the parameter with a function that suspends) is
   `sync_boundary` at the word, *"`program`'s signature marks this function `sync`"*, with the
   chain. A mark on a `foreign` is read as before.

   *Amended 2026-10-02 (the owner's decision 10 of research 48):* **core is one of the packages
   this paragraph means.** `boundary.md` §2 gives core every privilege a platform package has, and
   lowering already admits the word in both (`core/Schema.beni`'s `mapping` and `recursive` use
   it). The owner took the rule as the way `Ref.update` and `Ref.modify` promise atomicity —
   beni over `Js`, with no `foreign` and no sibling — rather than research 48's two-line `foreign`.
   §17.2 says what the mark promises there and what it does not; nothing in this item, in §15.3–
   §15.5 or in the checker changes.
2. **A `foreign`'s `where` evidence.** §14.3 rule 6 already says the sibling calls its evidence
   during the call; it calls it from JavaScript, synchronously — `core/List.js`'s `eq` loop is the
   case (plan §2.1). So every `where` type of a `foreign` is `sync`, with nothing written.
3. **A markup primitive's function parameters.** `Html.map`'s `a -> b` is called by the page at
   dispatch (checker-v2.md §25.6). Every function type in an argument position of a `markup`
   primitive's signature is `sync`, with nothing written.
4. **Markup's host-called functions** (checker-v2.md §25.6): a handler in its function form, a
   `For`'s or `Show`'s row function and a `keyed` function are called by the page from an event or
   a render, so each is `sync` where it is written.
5. **`main`** (decision 5a): `main : Program` stays, and its evaluation class (§14.3 rule 1) is
   `sync` — `main` is evaluated once, when the program starts, outside any fiber. This is the
   top-level value named `main` in a module of the root package, where a build looks for it
   (`boundary.md` §5); `check` needs no platform to say so.
6. **A well-known `eq` or `compare`** (decision 6a, plan §2.1): a `pub eq` or `pub compare` that is
   a method of a type its module declares — one `==` or `<` would call — is `sync`. `core/List.js`
   calls `eq` and `compare` from JavaScript loops and derived comparisons are single-bodied, so
   `==` and `<` never suspend. A `where a.eq` of an ordinary declaration needs nothing: whatever
   answers it is a type's `eq` (checked here), a derived one (pure, over answers checked here) or a
   primitive.
7. **Every other top-level value** (*added 2026-09-30*, a manager's decision on the owner's
   delegation, reversible; it answers §15.6's open question): a top-level declaration with no
   parameters is evaluated once, when its module is loaded, outside any fiber — exactly as `main`
   is — so its evaluation class is `sync` too, in every package. A value whose body is a lambda
   (`f = λx -> …`) builds a closure and performs nothing, so it is never refused; what its lambda
   calls is checked where the lambda is called. The error is `must_not_suspend` at the value's
   name. *Why:* the alternative, a top-level constant that may perform, needs either a lazy,
   fiber-run initialiser per value (and an order for them) or a program whose `main` is a thunk,
   which decision 5a declined for `main`; neither has a use case today that `λ() -> …` does not
   serve. *Reversal:* drop the demand and give such values a runtime initialiser; nothing that
   checks today stops checking. *Amended 2026-12-30 (#2834, #3374):* a value that takes evidence
   runs its body at a read, not at load (§14.3 rule 1), and the classes of its methods are copied
   per read (rule 3), so the value's own demand no longer reaches them. Each read puts a `sync`
   demand of kind `read` on its copy of each method the evaluation calls instead: `must_not_suspend` at the read, which
   names the value (`build/bad/ThunkReadSuspendingMethod`).
8. **What an erasure hands the host** (*added 2027-01-01*, #3373; the manager's decision,
   reversible): a `foreign` whose type variable occurs once (§14.3 rule 6, `Erasure.zig`) demands
   `sync` of each function in a position the host receives at the use's instantiated type —
   `Js.from λv → …`, a record or list of functions — with the demand of item 1. Core's
   `Js.fromSuspending`, `Js.maySuspend` and the `foreign`s of core's other modules make none, nor
   does a beni declaration that erases its own parameter. `boundary.md` §4.2, *A function
   JavaScript calls cannot wait*, has the rule and why.

### 15.3 How a demand travels

A demand flows **against** §14.3's edges: if `c` must not suspend and `d ⊑ c`, then `d` must not
either. Within a declaration nothing more is needed — the check (§15.4) reads the solved rungs. A
declaration's **summary** carries it to other declarations and modules:

- A class of a summary is **`sync`** when, in its declaration's graph, it reaches a demand and does
  not itself suspend. So `onType f = Page.onInput f` publishes
  `onType : (String -> msg !sync) -> Attribute msg`, and so does anything built on it: `Tea.sandbox`
  inherits `Browser.program`'s demands with nothing written.
- **A class that already suspends publishes no demand.** Its declaration is where the error is
  (§15.4); a use repeating it would say the same thing twice.
- **The declaration's own root class publishes no demand.** A use gets a fresh copy of it whose
  rung is the summary's, so the copy can only come to suspend through the classes it depends on —
  which publish their own demands — or by being unified with some other function, which is that
  other function's class and not this declaration's. (`eq`'s own demand, §15.2 item 6, is checked
  at `eq`.)
- **A use instantiating a summary** (§14.3 rule 3) puts a demand on its copy of every `sync`
  class, attributed to the use: the reference, or the `==`/`<`/dot-call whose method it is.

### 15.4 The check

After §14.4's solve, in a module that has no error so far (a poisoned type says nothing about a
bit): every demand whose class reached `suspends` is an error, **one per class**, at its site. The
errors are reported in region order. A `sync_boundary` whose chain runs through a declaration
refused as `must_not_suspend` is not reported: `[ x ] == [ y ]` on a type whose `eq` suspends is
that `eq`'s error, said once at `eq`. Two codes (§8's table):

| Code | Demands | Region |
|---|---|---|
| `sync_boundary` | §15.2 items 1–4, and every demand a use instantiated (§15.3) | the argument that must not suspend — for a record literal, the field's value — when the use is the callee of a call and the demand is at a parameter of its arrow; otherwise the use itself. Markup: the handler, row function or key function |
| `must_not_suspend` | §15.2 items 5, 6 and 7 | the declaration's name |
| `impure_callback` | a `pure` demand (§15.1, amended 2026-12-29; built, #3338) whose class reached `effectful` (impure by anything but core `Debug`) or `suspends` | as `sync_boundary`'s, and its chain names the calls that make the class impure |

**The message names the boundary, then the chain.** The chain is decision 7a's: **one hop per
module**, read off this module's own graph and never an artifact. From the class that must not
suspend it follows the calls that carry `suspends` into it — through own declarations' bodies, and
through the functions a call was handed — to the first value that suspends by itself: an **imported
value**, which suspends because its module's record says so, or an own `foreign suspends`. It names
declarations, not lines — the checker holds the module's instructions, not its line table — so a
chain reads *"`main` calls `load`, and `load` calls `Net.get`, which suspends."* and a function
handed along reads *"`load` calls `List.map` with a function that calls `Net.get`, which suspends."*

```
-- SUSPENDING CALLBACK ---------------------------------------- Main.beni:14:18

This function must not suspend: `Page.onInput` hands it to the platform, which
calls it synchronously.

But it may suspend: it calls `Net.get`, which suspends.

Hint: a function called synchronously cannot wait for anything. Do the work that
suspends before handing this function over, and pass it what that work produced.

14|    Page.onInput (λs → Net.get s)
                    ^
```

### 15.5 The interface

Interface format 9 → 10: **a class word of §14.6's block carries the demand in bit 8** — `rung |
sync << 8`; any other bit set is a malformed record. A `sync` class is worth writing (§14.6) like
one with a rung. `entry_bytes` 7 → 8 embeds the record; the frontend artifact 9 → 10, because a
`type_fn` instruction's `main_token` is now the `sync` word when the type is marked (the BIR's
representation of the mark, which costs no column). The block is hashed with the record, so a
dependency whose demand appears or disappears moves its hash and its dependents are re-checked, and
a dependency whose rung flips re-checks the importer that hands its value to a `sync` position.

**The dumps** print a `sync` class's demand last in its suffix: `(String -> msg !sync)`,
`!(impure | sync)`, `!(e1 | sync)`.

### 15.6 What this step does not do

- **No lowering and no runtime**: a program that passes the check emits what it emitted before.
- **Top-level values other than `main`** are evaluated at import, as `main` is, and are not yet
  demanded: whether a top-level constant may perform is the owner's question, open.
  *Answered 2026-09-30: they are demanded, §15.2 item 7.*
- **The chain across modules** stops at the first import (decision 7a); a full chain needs the
  side artifact decision 7 declined.
- **§3.2's `sync f = …`**, a user-written root, and **`flag_monomorphised`** (§4.3) are not built.

---

## 16. The runtime spike, as specified (2026-09-30)

**Status: normative for the spike** — step 3 of [`plans/effects-plan.md`](../../plans/effects-plan.md)
§4 (its E3 and E4 together), decision 3(c): `spawn`, `join`, `scope` and `bracket`, plus the one
primitive a platform needs to suspend at all. It is the first reader of §14's bits in the backend:
a function that may suspend is emitted in the suspendable form of §7.1, and a fiber runtime this
language owns runs it. Where this section and §6 or §7 disagree, this section is the later
position. The measurements are [`research/44`](research/44-effects-runtime-spike.md).

**What must not move.** A program in which nothing may suspend is emitted exactly as before: every
`emit/` golden and every run hash is unchanged, because every decision below is keyed on a class
that reached `suspends` or on a class that depends on one that may.

### 16.1 The protocol: one sentinel, one pending suspension

The target cannot capture a stack (§1), so a suspension **unwinds** it, the way Koka's JavaScript
backend does (`14/koka` §4.2), and the fast path is a comparison:

- A call that parks returns the runtime's one sentinel, **`$Y`**, and leaves one **pending
  suspension** in the runtime: the registration to perform, and an empty list of continuations.
- A suspendable function that receives `$Y` from a call hands the runtime **the rest of itself** —
  one closure over its live values — to append to that list, and returns `$Y` in turn. The list
  therefore grows innermost first as the stack unwinds, and nothing is allocated unless a call
  really parked.
- When `$Y` reaches the fiber's run loop, the loop moves the list onto the fiber's continuation
  stack and performs the registration. A resumption pops one continuation at a time and calls it
  with the value, **from the run loop**, so a resumed stack is one frame deep however deep the
  suspended one was. A continuation that parks again appends to a fresh pending suspension, and the
  loop splices that list on top of what remains.
- A call whose callee answered with a value — the synchronous fast path of §7.2 — continues in
  place. **`$Y` is never a beni value**: it exists only between a `return` and the comparison that
  consumes it. *(Amended 2026-10-02:* with the kernel in beni (`plans/core-in-beni.md` step 2), the
  sentinel is returned by `core/Task.beni`'s `park` through `Js.suspending` (`boundary.md` §4.2);
  the module's other parking operations are beni over it.)

The code generator writes two operations of core's `Task` module and nothing else:

```elm
pub foreign pure andThen : a, sync (a → b) → b   -- `$Y`? hand `k` over and return `$Y`; else `k a`
pub foreign pure isWaiting : a → Bool              -- `a` is `$Y`
```

Both are `pub` because the emitted code of every module imports them as it imports any value; both
are harmless to call by hand — no beni value is `$Y`, so `andThen x k` is `k x`, and the `sync`
mark keeps a hand-written `k` from suspending under a caller that believes `andThen` pure.
*Amended 2026-09-30: `andThen` is `foreign impure`.* It calls `k` during the call, and §14.3 rule 6
makes a callback independent of the call, so declared `pure` it made `Task.andThen x k` pure however
impure `k` was — which the release optimiser, reading `impure` since that day (§16.5), would have
turned into a dropped call. The emitted code is unchanged: the generator's calls are JavaScript, not
beni, and no rung is read from them. The `sync` mark still does what the sentence above says.

### 16.2 What the checker hands the backend

The checker already knows, per class, the rung it reaches and which classes of its declaration's
scheme reach it (§14.4). The backend needs three answers, one per instruction, each **`no`, `yes`
or `poly`** — `poly` meaning *yes exactly when the enclosing declaration's scheme classes may
suspend*:

- **A call** (`call`, `method_call`, `type_dispatch`): may its callee suspend?
- **A function** (a lambda, a `let` definition, the declaration's own arrow): is it suspendable?
- **A reference to a declaration with two bodies** (below), and a method call's target: which body?

A class answers `yes` when its rung is `suspends`, `poly` when one of the enclosing declaration's
**sensitive** scheme classes reaches it, and `no` otherwise.

**Sensitive classes, and the second body.** A scheme class other than the declaration's own arrow is
*sensitive* when it reaches, in the declaration's graph, a class the lowering reads — a call's
callee, a function's own arrow, a sensitive class of a declaration it references — whose rung is
below `suspends`. A declaration with a sensitive class is emitted **twice** when both are reached
(§7.6's double translation): its **direct** body, under the name it has always had, where every
`poly` answer is `no`; and its **suspendable** body, `<name>$s`, where every `poly` answer is `yes`.
A use takes the `$s` body when the use's copy of some sensitive class reaches `suspends`, and
follows its own enclosing body when a copy is `poly`. `List.map` with a pure callback therefore
calls today's `List$map`, and with a suspending one `List$map$s`; a program that never suspends
reaches no `$s` body, and elimination (`backend.md` §9) writes none.

- **The interface.** A sensitive class is worth writing (§14.6) and its class word carries bit 9:
  `rung | sync << 8 | sensitive << 9` — interface format 10 → 11, `entry_bytes` 8 → 9. The dumps do
  not print it.
- **The table.** The answers ride in the dispatch table as two columns — one row per instruction
  with a `yes` or `poly` answer, or a call whose callee is `impure` whatever it is called with
  (§16.5's `let _ =`), and one byte per declaration (its own arrow's answer, and whether it has
  two bodies) — dispatch sidecar format 6 → 7. *Amended 2026-09-30:* a row's `impure` bit means
  **may be impure** — the callee's rung is `impure` or `suspends`, or its answer is `poly`, or a
  **`sync`** class of the declaration's scheme reaches it. The last is needed because a `sync` class
  cannot suspend, so it is never sensitive and never makes a call `poly`, yet it may be impure at a
  use: `k x` inside a function whose `k` also flows into `Task.andThen`'s callback is impure when
  the caller passes an impure `k`. The walk starts only at `sync` classes, which are few. No
  column or format moves; the release optimiser is the one reader (§16.5).
- **Evidence.** A declaration passed as `where` evidence takes the body the site's callee takes.
  The `where` types of an imported use are among the classes its choice is read off, and a
  declaration that calls its evidence has that evidence's class as a sensitive one, so a callee
  whose evidence may suspend is itself on its `$s` body there. The suspendable body of a function
  called with arguments that never suspend returns what the direct one does, so erring towards
  it costs only speed.
- *Amended 2026-10-02* (`backend.md` §4, *`Js.maySuspend` is the body's answer*; `boundary.md`
  §9.8.11): **the argument of a `Js.maySuspend` call is a class the lowering reads** too, so a
  declaration that asks about its argument has two bodies, and the call's answer rides in its
  instruction's choice-of-body column; and a use whose choice is `yes` keeps only the target's
  `$s` body, where it kept both.
- *Amended 2026-11-06* (#1662, §14.3 rule 3 amended the same day): **a top-level value is
  evaluated once; a second body never evaluates its initializer again.** A fixed class is never
  sensitive, so a top-level value whose evaluation is not `pure` has one body. Two bodies had
  evaluated the initializer twice: one `Ref` became two cells
  (`run/TopLevelRefSuspendingCallback`, `run/TopLevelRecordCellOnce`), and the statements of a
  block ran twice (`run/TopLevelBlockRunsOnce`). Where a use's copy may suspend, the one body is
  the suspendable form, because the shared class then reaches `suspends`. A value whose evaluation
  is `pure` keeps the two bodies this section gives it: to evaluate it twice makes nothing that a
  program can tell apart.
  *Amended 2026-11-15 (#1788):* that holds only for a value whose body makes nothing (§14.3 rule
  3, amended the same day: a value by checker-v2.md §8.4's syntax, or a block of such bindings). A
  `pure` call can make a cell (`Js.ref` then, a body under `Js.pure` since 2026-12-31), so any other
  value is fixed too and has one body.

### 16.3 The lowering

**A suspension point is a hoist, like `?`** (`backend.md` §4, *`?` is a test and a `return`*). A
call that may suspend, anywhere but in tail position, is bound to a temporary in the statement list
the expression is being lowered into, and everything that list later holds becomes the call's
continuation. `orderedExprs` already pins every value written before a hoist, so evaluation order
(`language.md` §6) needs nothing new: `f (log a) (fetch b)` evaluates `log a`, then `fetch b`,
then the call.

```js
// fetchSum a b = fetch a + fetch b
const Main$fetchSum = (a$1, b$2) =>
  Task$andThen(Main$fetch(a$1), ($t$1) =>
    Task$andThen(Main$fetch(b$2), ($t$2) => Basics$add($t$1, $t$2)));
```

- **A call in tail position** is returned as it is: `$Y` passes through, and the caller's own
  continuation is the one that runs. A continuation that only returns its argument is not written.
- **A non-tail `case` whose branches may suspend** gets a **join point** (§7.1's mandatory one): the
  rest of the function after the `case` is one named closure, `const $j = ($t) => …`, declared
  before the tree, and every leaf ends in `return $j(value)`. §7's labelled blocks are not join
  points (plan §2.3): a `break` cannot leave a closure. A `&&` or `||` whose right operand may
  suspend is the same `case`.
- **A tail-call loop** (`backend.md` §8) keeps its loop. At a suspension point in the loop's body
  the fast path continues **in place** — `const r = call; if (Task$isWaiting(r)) return
  Task$andThen(r, k);` then the rest of the iteration, `continue` included — and the slow path's
  continuation `k` is the same rest in which every `continue <label>` has become a call of the
  function with its slots, `return F($in$0, …)`: plan §2.2's finding that the loop's state *is* the
  parameter list. The continuation reads the iteration's `const`s, never a slot (§8's rule), since
  a slot is only read by the prologue. A join inside a loop is written into each leaf, not
  closed over, so the fast path never calls back into the function. A copy of the rest inside the first case's labelled blocks renames the labels it declares that are open there (`backend.md` §7), because the rest's `case` and the first one are siblings in the source and nested in the copy.
  *Effect-retention correction, 2026-11-05 (#1951):* substituting a join leaf
  must preserve evaluation of its value, including an impure unit-valued call
  whose result the rest ignores. The generated binding carries the release
  optimiser's keep mark when the value may do work; cloned bindings retain
  that mark. Literal values and function creation need no effect mark.
- **Tail recursion modulo cons** (`backend.md` §8) is **not applied** in a suspendable body: its
  destination is two locals a resumption would have to carry into a second entry of the loop, which
  the spike does not build. A `::` step there is an ordinary call, and its recursion is a real
  frame on the fast path, as it was before that rewrite. *Superseded 2026-09-30, when `core/List`'s
  `map` and its kin became cons steps and `List$map$s` overflowed at 100 000 elements on the fast
  path:* a suspendable body builds too. The fast path stays in the loop; the slow path's `continue`
  re-enters the function, which builds the rest of the list in a destination of its own, and the
  continuation links that list into `$last` and returns `$root.b` (`backend.md` §8, *What it owes
  the fiber lowering*). No second entry to the loop is needed.
  *Amended 2026-10-01, specified, not built (`backend.md` §4, *Lists are arrays*):* once lists are
  arrays the destination is one builder array, `$root`, and the continuation is
  `($built) => Basics$append($root, $built)` — one copy of the rest per park where linking was
  O(1) (`backend.md` §8, *Tail calls modulo cons, onto an array*). *Built 2026-10-01 as
  `($built) => List$close($root, $built)`, core-private: it pushes the rest onto `$root`, which
  the one-shot continuation owns, instead of concatenating both (`emit/SuspendShapes`).* A loop whose list slot is a
  scalar view (`backend.md` §8, *Scalar views*) re-enters with the slot **materialised**: the
  continuation's `F(…)` passes `List$view($s$<i>, o)`, a list, because the re-entered call computes
  its own base and offset. And `core/List`'s higher-order functions, now loops over indexes that
  thread a core-private builder, suspend exactly as any §8 loop does: the builder is one of the
  slots, and one-shot resumption (§16.1) is what makes sharing it with the continuation sound — a
  multi-shot continuation would have to copy it, as Koka copies a context.
- **A `let` function** a continuation's statements declare is hoisted in front of the suspension
  point when something before the point calls it, so `language.md` §7's "a function may be read
  anywhere" still holds.
  *Amended 2026-11-24 (#2663): a local a closure in front of the point names.* A lambda, a `let`
  function or a closure inside either may name a value written below it in its block (§7 refuses
  only a read that runs before the value: `let_forward_reference`), and a suspension point between
  the two used to put the value's `const` inside the continuation, where the closure cannot see it:
  a `ReferenceError` in development and, under `--release` renaming, a read of whatever else held
  the short name. The rule is the function rule's, for every split — a statement, a call in an item,
  a join, a loop's fast path and slow copy, at any depth: a declaration of the rest that the
  statements in front of the point, the call or the joined tree name (inside any function they
  make, and through any `let` function hoisted for them) is written as `let name;` in front of the
  point and `name = value;` where its `const` stood. The value is evaluated in the same place and
  turn, so evaluation order (`language.md` §6) is unchanged, and a closure reads the binding the
  assignment fills; it can only run after it (§7). A rest whose declarations nothing in front names
  is emitted byte for byte as before. A `--release` safety build also checks that every local the
  renamer spells is declared in its scope or one around it, so this class is a stopped build there
  rather than a silent wrong answer (`backend.md` §9 item 2).
- **Anything else that would hold a suspension point in a statement list that falls through** — a
  markup hole whose lowering nests statements, today — is refused at build with `not_implemented`,
  naming the call, rather than emitted wrongly.

### 16.4 The runtime

One file, core's `Task.js`, shared by every platform: nothing in it is Node's or a browser's
except the macrotask it escapes to, which it picks by feature (`setImmediate` where it exists, a
`MessageChannel` otherwise — never `setTimeout(0)`, which a browser clamps). *(Amended
2026-10-02: the runtime is `core/Task.beni`, written in beni over `Js` with no sibling
(`plans/core-in-beni.md` step 2, research 49); what this section says of `Task.js` it says of that
module, record for record. Its records are `Js.Value`s read by name, one literal each; every beni
function it runs is held as a `Js.Value` and called with `Js.apply`, so none of its functions has a
second body; it parks through `Js.suspending` (§16.1).)*

- **A fiber** is a record of `stack` (its continuations), `outcome`, `observers`, `parent`,
  `children`, `finalizers`, `masks`, `interrupted` and the `parked` registration: §6.4's list, with
  the continuation stack §6.4 says comes back under this lowering.
- **The scheduler** is a FIFO of ready fibers drained in a microtask; after **64** resumptions in
  one drain it continues in a macrotask (§7.5, `research/16` §5.5). The budget is counted per
  resumption, never per call, so code that does not suspend is never pre-empted.
- **Interruption** (§6.2): an interrupt delivered to a parked fiber resumes it at once — the
  registration's canceller is called, its later resume is dropped (one-shot), the continuations are
  discarded, the fiber's children are interrupted and awaited, and its finalisers run, last first.
  An interrupt delivered to a running or ready fiber, or to one inside `uninterruptible`, is latched
  and delivered at its next suspension point (report 43 §9.2's rule 2), never at the end of a
  region. Finalisers run uninterruptibly and may suspend (report 43 §9.4).
- **`Exit a = Done a | Cancelled`**: defects are fatal (the owner's A1) — a `foreign` that throws
  ends the program with the host's report and a non-zero exit — so a fiber ends in one of two ways.
- **Outside a fiber** — a top-level value, `main` — nothing can park (§15.2 items 5 and 7), and the
  runtime's impure operations (`spawn`, a finaliser's push) act on a root record.

### 16.5 The API

```elm
-- core/Task.beni
pub type Exit a = Done a | Cancelled
pub foreign type Fiber a
pub foreign type Scope
pub foreign type Resume a

pub foreign suspends callback : sync (Resume a → sync (⊤ → ⊤)) → a  -- the suspension primitive
pub foreign impure spawn : (⊤ → a) → Fiber a                     -- a child of the current fiber
pub foreign suspends join : Fiber a → a                            -- a cancelled child cancels the joiner
pub foreign suspends wait : Fiber a → Exit a                       -- observes, never propagates (`await` is reserved in JavaScript)
pub foreign suspends cancel : Fiber a → ⊤                         -- interrupts, then waits for cleanup
pub foreign suspends yieldNow : ⊤ → ⊤
pub scope : (Scope → a) → a                                       -- its children are cancelled when it ends
pub foreign impure spawnIn : Scope, (⊤ → a) → Fiber a
pub bracket : (⊤ → r), (r, Exit a → ⊤), (r → a) → a           -- the owner's A3: the release sees the outcome
pub uninterruptible : (⊤ → a) → a
pub foreign impure start : (⊤ → a), sync (Exit a → ⊤) → ⊤     -- a root fiber, for a platform's entry
```

`scope`, `bracket` and `uninterruptible` are beni over first-order kernel operations (report 43
§11 item 9), so their bits are inferred: `bracket` with a pure acquire, use and release is pure and
single-bodied, and its release is pushed onto the fiber's finalisers — run with `Cancelled` if the
fiber is interrupted, called with `Done a` on success, uninterruptible either way. A child spawned
with `spawn` belongs to the current fiber and is interrupted when that fiber ends (Effect's
`forkChild`); one spawned with `spawnIn` belongs to the scope, whose end interrupts it and waits.

A platform writes a suspending primitive in beni over `callback` and an `impure` `foreign` that
registers the host's callback and returns its canceller:

```elm
pub sleep : Int → ⊤
sleep ms =
    Task.callback λresume → startTimer ms resume

foreign impure startTimer : Int, Resume ⊤ → (⊤ → ⊤)
```

The `node` platform gains a module of its own, **`Io`**, so that no file an existing program is
built from changes by a byte: `Io.run : (() -> Program) -> Program`, whose evaluation — `main`'s —
starts a root fiber with `Task.start` (impure, so permitted where suspending is not, §15.2 item 5)
and returns the empty program, the fiber writing its own `Program`'s output and exit code when it
ends, 130 when it is cancelled; `Io.sleep : Int -> ()`; and a promise-backed
`Io.readFile : String -> Result String String`, cancelled through an `AbortSignal`. The `browser`
platform gains nothing yet: a browser program is The Elm Architecture's, whose effects are
commands, and the command type is the browser decisions' (W8–W10), not this spike's. The runtime
itself is platform-free and is exercised in a browser by the measurements (research 44).

*Amended 2026-10-01: the browser.* The owner's W46–W55 are specified in `boundary.md` §9.8: a
browser program's `update` returns `( model, Cmd msg )`, a `Cmd` naming direct-style bodies
`Send msg -> ()` that the platform runs in fibers of the program's root scope, with keys and four
policies written as fiber code over this API; `Sub.listen` runs one fiber per live key. `Task` gains
three `impure` operations for it: `running : Fiber a -> Bool`, and `openRoot : () -> Scope` /
`closeRoot : Scope -> ()`, a scope no function brackets, since a program's outlives every call; a
fiber spawned into a closed root scope is cancelled before it runs. `Time.sleep`, `Http.get` and
`Dom.rendered` are the browser's first suspending primitives, each beni over `callback`.

*Amended 2026-10-01: `Io.readFile`'s error is typed* (`CLAUDE.md` rule 9, `boundary.md` §4.1).
It is `Io.readFile : String -> Result FileError String`, and each failure Node documents for
`fs.promises.readFile` is one constructor of

```elm
pub type FileError
    = NotFound          -- ENOENT: no such file, or a directory on the path is missing
    | PermissionDenied  -- EACCES, EPERM
    | IsADirectory      -- EISDIR
    | NotADirectory     -- ENOTDIR: a component of the path is a file
    | TooManyOpenFiles  -- EMFILE, ENFILE
    | SymlinkLoop       -- ELOOP
    | NameTooLong       -- ENAMETOOLONG
    | InvalidPath       -- ERR_INVALID_ARG_VALUE: the path holds a NUL character
    | TooLarge          -- ERR_FS_FILE_TOO_LARGE, ERR_STRING_TOO_LONG: no string can hold it
```

The names are what a reader of the program would say, not the errno (Rust's `io::ErrorKind` names
the same set the same way). The `AbortError` of the primitive's own `AbortSignal` is not an answer:
the fiber was cancelled and the rejection is dropped. **Any other rejection is re-thrown** from the
handler, so it is a defect, below. *As built 2026-10-29:* the read's start, its rejection handler
and `Io.run`'s `finish` are beni over `Js` (`plans/runtime-in-beni.md` step 10), and `Io.js` is
gone. *As built 2026-11-03:* so is `readDir`'s start, `startReadDir` (step 14): its rejection handler
has the same three outcomes, with no abort, since `fs.promises.readdir` takes no signal.

*Amended 2026-10-29: `Io.readDir`* (#1210; `CLAUDE.md` rules 7 and 9). `Io` lists a directory in the
shape of `readFile`: a suspending read on the calling fiber, one constructor per failure Node
documents for `fs.promises.readdir`, any other error thrown again.

```elm
pub readDir : String → Result FileError (List Entry)

pub type alias Entry = { name : String, kind : EntryKind }

pub type EntryKind = File | Directory | Symlink | Other
```

The error is `FileError`, above: constructors of a module share one namespace, and the failures of
`readdir` are the same ones under the same names (ENOENT is `NotFound`, ENOTDIR `NotADirectory`, and
so on). `IsADirectory` and `TooLarge` are never the answer, because `readdir` cannot fail either way.

- **Entries are names, not paths.** `name` is the entry's own name, without the directory; the
  caller joins it (`"posts/${entry.name}"`). `.` and `..` are never listed.
- **The kind is the entry's own**, as `readdir` reports it, and a symbolic link is not followed:
  `File`, `Directory`, `Symlink` (whatever it points at, even a missing target), `Other` (a socket,
  a device, a pipe). A caller that wants the target reads the path with `readFile` or `readDir` and
  gets that call's own error.
- **The order is defined.** Entries are sorted by `name`, ascending, by the bytes of its UTF-8
  encoding, which is code point order (not JavaScript's UTF-16 order, which differs above U+FFFF),
  so a data program prints the same listing on every file system and every run. A name the host
  cannot decode as UTF-8 reaches the program with U+FFFD in place of each bad byte.
- Cancelling the fiber drops the answer; `fs.promises.readdir` takes no `AbortSignal`, so the
  listing finishes in the background and its result is ignored.

*Amended 2026-11-05: `ChildProcess.run`* (#2015; `boundary.md` §9.14; `CLAUDE.md` rules 7 and 9).
The `node` platform starts a program in a module of its own, `ChildProcess`, with the shape of
`readFile`: one suspending call on the calling fiber, `run : Command → Result RunError Output`,
one constructor per failure Node documents for `child_process.spawn`, any other error thrown
again. It is the first primitive whose host operation **outlives its canceller**: a timer stops
when it is cleared and a read when it is aborted, but a child process stops only when it exits,
some time after it is signalled. So `run` is a `bracket` (§16.5's `Task.bracket`) and not a bare
`callback`:

- **acquire** (uninterruptible) calls `spawn`, which starts the child inside the call or fails;
- **use** parks on `callback` until the child's `close` event; its canceller sends `SIGTERM` and
  arms a host timer of the command's `killAfter` that sends `SIGKILL` (the owner's kill policy,
  `node-process-spawn-q3`; `boundary.md` §9.14 (i));
- **release**, told `Cancelled`, sends the signals too when the canceller has not (an interrupt
  latched before the wait unwinds `callback` without calling its function, so there is no
  canceller), parks again until the child's `exit` event and then closes the pipes. A cleanup may wait (§9.8.14 (f) of `boundary.md`), so `Task.cancel`, a lost `race` and a
  `timeout` return only after the child is gone (§17.1 item 2's rule, held for a process as for a
  fiber). Past the teardown's deadline that wait is cut short, and the host timer, which is no
  fiber's, still sends `SIGKILL`: Node's handle on the child keeps the process alive until the
  child has exited.

**A defect on Node.** Nothing in `core/Task.js` or a Node primitive catches: a `foreign` that
throws inside a fiber throws out of the scheduler's drain, a microtask, and a primitive's handler that
re-throws rejects a promise no one handles. Node treats both alike under its default
`--unhandled-rejections=throw`: it prints the error and its stack to standard error and exits **1**,
so the program's own output so far stands and nothing after the defect runs. That is the whole crash
path on Node, and the smallest one: a fiber's defect is not delivered to its parent, no scope is
closed and no finaliser runs (W2's teardown, `boundary.md` §9.8.9, is still not built). `run/`
fixtures assert it with a `.crash` golden (`tests/corpus/README.md`). *(Amended 2026-10-02:
the browser's teardown is specified in `boundary.md` §9.8.14 — core's new `Task.shutdown` closes
every root scope and runs every finaliser once, with `Cancelled`, under a deadline — and Node keeps
this paragraph, by that section's (k): an uncaught exception ends the process before a teardown
could run.)*

**`let _ = e` is kept.** `backend.md` §9 item 1 drops a binding nothing reads, initialiser and
all; `let _ = Task.spawn work` is written for the spawn. A `let` whose pattern binds nothing (`_`,
`()`) over a call whose callee is `impure` or worse is kept by the release optimiser (the
`impure` answer of §16.2's table, which is the owner's A5 applied where it is load-bearing). A
*named* binding nothing reads is still dropped, as `run/ReleaseDeadDebug` pins.

*Amended 2026-09-30: **every** `let` whose right-hand side may be impure or may suspend is kept,
named or not, whatever its pattern binds, and wherever in the right-hand side the call sits
(outside a function it builds).* Dropping the named one made a release build skip what its
development build does — `let t = Task.spawnIn s work` with `t` unread started no fiber — which
`language.md` §6 forbids; that section's first bullet and `backend.md` §9 item 1 now carry the rule,
`Debug.log` included, and `run/ReleaseDeadDebug` prints the same lines in both builds.
`run/ReleaseKeepsNamedSpawn` and `run/ReleaseKeepsNamedForeign` are its fixtures.

### 16.6 Fixtures

`run/` programs, red first: sequencing through a suspension (`Debug.log` order across the fast and
the slow path); spawn/join results; a scope ending with children still running; `bracket`'s release
on success, on a cancelled use and when its fiber is cancelled from outside, with its outcome; a
cancelled child joined; a deep non-tail recursion that suspends at every level; a 1 000 000-step
loop through a suspending callback on the fast path; `List.map` with a pure and with a suspending
callback in one program; a join point; a continuation that closes over a loop's iteration. `emit/`
goldens of the lowered shapes: a sequence, a join, a loop and a twin body.

### 16.7 What the spike does not do

- **The other eleven primitives of §6.5** (decision 3: they come with the adoption).
- **The browser-side measurement of §7.5's constant** beyond one fan-out and one timer-latency run.
- **Source maps and logical stack traces** (§7.4): each continuation is a named arrow at its call's
  position, which is the property §7.4 asks the lowering not to foreclose, and no map is written.
- **A per-site choice of body for evidence**, and mutual recursion's stack on the fast path
  (`backend.md` §14 question 5).

### 16.8 As built (2026-09-30)

Built to §16.1–§16.6 with no departure a program can see. The sentinel is `Y`, an object
local to `core/Task.js`; the answers of §16.2 are `src/check/EffectPlan.zig`'s, computed after the
effect solve and handed to the backend in the dispatch sidecar; the lowering is `src/js/Lower.zig`
(hoists, joins, twin bodies) and `src/js/Suspend.zig` (the post-pass that turns each hoist into a
closure or a loop's fast path). The budget sweep of §7.5 was run in Chrome as well as Node, but not
in Firefox. Measurements, against Effect v4 in both hosts, are
[`research/44`](research/44-effects-runtime-spike.md): a suspension point on its fast path costs
2.4 ns against a plain call's 1.7 ns in Node, a real park 125 ns, 10 000 fibers fan out and join in
3.4 ms, and a release program using a scope, a bracket, a spawn, a join and a sleep is 2 114 bytes
brotli against Effect's 26 878 for the same program; the budget of 64 keeps
a page painting through a loop of pure yields. Everything in §16.7 remains undone.

---

## 17. The adoption: Effect parity, as specified (2026-10-02)

**Status: normative** for slices P1–P5 of [`plans/effects-plan.md`](../../plans/effects-plan.md) §8
(the kernel's last pieces, time, the structured combinators, schedules, coordination), for the
logging and tracing of P7–P8, and for the Node rule research 48's finding 3 asks for. It is slice
P0: specification, no code. Where this section and §6.5 disagree, this section wins (§6.5's
amendment of the same day lists what it supersedes); where it and §16 disagree about something §16
built, §16 stands and this section is wrong. The ledger and its evidence are
[`research/48`](research/48-effect-parity-ledger.md); the kernel's port to beni, which several of
the additions here ride on, is [`research/49`](research/49-task-kernel-in-beni.md) and
`plans/core-in-beni.md` step 2 (K1–K5).

**The owner's decisions (2026-10-02).** Research 48 §5's eighteen are taken as recommended, with one
change:

| # | Decided |
|---|---|
| 1 | `core/Duration` and one `Task.sleep : Duration → ()` over the fiber's clock; `Time.Duration` an alias; `Time.sleep` and `Io.sleep` calls of `Task.sleep` (§17.6) |
| 2 | a virtual clock in core — `Clock.virtual`, `adjust`, `run` — in a fiber slot (§17.5, §17.6) |
| 3 | programs may write coordination primitives: `Task.resume` and a public `Ref` (§17.3, §17.4) |
| 4 | `race`/`raceAll` = first to return; `raceOk` = first `Ok`, every `Err` when none (§17.7) |
| 5 | separate fail-fast `…Ok` forms, `forEachOk` and `parOk` (§17.7) |
| 6 | the concurrency bound of `forEach` is a mandatory `Int` (§17.7) |
| 7 | `Schedule` is a closure returning the next schedule, with a pure `step` handed the random draw; v4's names (§17.8) |
| 8 | `Semaphore` is FIFO (§17.9) |
| 9 | `Queue.end`, and `take : Queue a → Maybe a` (§17.9) |
| **10** | **changed by the owner:** `Ref.update` and `Ref.modify` are beni, their function parameter marked `sync` in core's own signature — not a JavaScript `foreign` (§17.2) |
| 11 | `Task.spawnDetached`, a root in the teardown's registry (§17.3) |
| 12 | `Task.uninterruptibleMask` with a `Restore` token (§17.3) |
| 13 | four fixed fiber slots: clock, scheduler, log context, random seed (§17.5) |
| 14 | core `Log` with levels, `annotate`, `span`, `minimum` and platform sinks; the browser's `Log` moves into core (§17.11) |
| 15 | `core/Trace` with `span` now; compiler-emitted spans later (§17.11) |
| 16 | a Node program that can never wake is reported and exits 1 (§17.10) |
| 17 | no `Stream` in v1 |
| 18 | no `startImmediately` knob unless a measurement asks for one (§17.7, *How a combinator starts its children*) |

**Conventions.** Signatures are in today's syntax (`λ`, `→`, `▷`, `…`, `×`; `language.md` §12.7).
Every function is subject first, saturated and uncurried; wherever Effect takes an `Effect` value
this takes a thunk `() → a`, never a started computation (§6.5's second obligation). Names are
Elm's where Elm has the concept, Effect's otherwise, with `wait` for Effect's `await` (a reserved
word of the target, the precedent `Task.wait` set). A nullary method cannot be dot-called, so these
are qualified calls: `Queue.take q`, `Task.join fiber`. Effects are inferred: no signature below
says `suspends`, and the rung each function publishes is what its body makes it. Where the rung
matters — an `impure` that `--release` must keep — it is stated (a `-- impure` comment, or "rung"
in the text), and a slice whose function infers otherwise has a defect. **Citations** are research 48's: `Effect.ts:N` is
`references/effect/packages/effect/src/Effect.ts` line N at `4.0.0-rc.116`, `effect.ts:N` is
`src/internal/effect.ts`, any other `Module.ts:N` is `src/Module.ts`.

**Where the code lives.** Every function here is beni. Those marked **K** change the fiber kernel
and land in `core/Task.beni` after the kernel's port (`plans/core-in-beni.md` K3, as its K5); the
rest is library code over the kernel's public operations and over `Js`, in its own core module.
No new `foreign` and no new sibling is introduced by this section.

### 17.1 What every API here owes

1. **Cancellation is prompt and leaves nothing behind.** Every function that parks does so through
   `Task.callback`, whose canceller **removes the waiter** from whatever list holds it — Effect's
   one mechanism for the same obligation (`Deferred.ts:174-187`, `Semaphore.ts:207-223`) and §6.5's
   third. A cancelled waiter is never handed a value, never counted, and never blocks a waiter
   behind it.
2. **A combinator returns only after the fibers it started have finished their cleanup** (A10).
   Every child a combinator starts lives in a `Task.scope` the combinator opens, so the scope's end
   cancels and awaits whatever is left, and a cancellation of the calling fiber reaches the
   children first (A11). *Amended 2026-11-05:* a platform primitive that starts a host resource
   which outlives its canceller — a child process (`boundary.md` §9.14 (d)) — holds the same
   rule: its release waits until the resource is gone, so a combinator that cancels it returns
   after that, not after the signal.
3. **One fiber runs at a time, and the runtime switches only at a suspension point** (§16.4). This
   is the fact `Ref.update`'s atomicity, every waiter list here and every "in order" below rest on:
   `Task.resume`, `Deferred.complete`, `Queue.offer` and the rest **queue** a woken fiber, never run
   it inside the call that woke it. The one piece of other code an `impure` operation may run
   inside itself is a wait's canceller (§6.2), which is `sync` and belongs to the primitive.
4. **No runtime error, and no catch (`CLAUDE.md` rule 9).** Nothing here calls a host API that
   documents a failure: the clock and timers are `Date.now`, `setTimeout` and `clearTimeout`, the
   log's sinks `console` and `process.stderr.write`. So nothing here catches anything, and a throw
   that reaches any of it is a defect, handled as every defect is (§16.5; `boundary.md` §9.8.14).
   An argument no meaning fits is given the nearest one that keeps the guarantee — each is listed
   where it arises — rather than a crash, as Elm's `List.take -1` is `[]`.
5. **Deterministic.** What a program observes — which waiter is served, which branch wins, the
   order of results, every id — depends on the program and the scheduler's FIFO alone, never on a
   hash, a timestamp or a host's timer resolution; on a virtual clock (§17.6), not on wall time
   either. That is what lets a `run/` fixture print an order (`plans/effects-plan.md` §8, *Timing
   fixtures never sleep for real*).
6. **Code that does not use a slice pays nothing for it**: every `emit/` golden and run hash outside
   the slice is unchanged, and `Reach.zig` keeps no function a program does not reach. The one
   exception is §17.5's slots, four fields on the fiber record, which every program that runs a
   fiber carries and K5 measures.

### 17.2 `sync` in core's own signatures (decision 10)

**What the owner changed.** Research 48 §3 put `Ref.update` and `Ref.modify` behind a two-line
`foreign` because, it said, `sync` could be written only in a `foreign` signature. That was already
out of date when it was written: R47-4 (§15.2 item 1, amended 2026-10-02) lets a package that may
write `foreign` mark `sync` in the signature of **any** top-level declaration, and core is such a
package (`boundary.md` §2: core may do what a platform may). Lowering admits the word when
`options.core or options.platform` (`src/bir/Lower.zig`, `.type_sync`), and `core/Schema.beni`
already marks `mapping`, `injection`, `recursive` and its conversions that way. So the decision
needs **no change to the language or the checker**; it is that rule, used where it was needed:

```elm
--| Replace the value with what `f` makes of it. `f` must not suspend: no other
--| fiber runs between the read and the write, so no update is lost.
pub update : Ref a, sync (a → a) → ⊤
update ref f = set ref (f (get ref))

--| Like `update`, and also return something computed from the old value.
pub modify : Ref a, sync (a → b × a) → b
modify ref f =
    ( result, next ) = f (get ref)
    _ = set ref next
    result
```

**What the mark means there, exactly.** Read as §15.2 item 1's amended paragraph reads it:

- It is a **demand in `update`'s own graph** on the class of `f`'s function type, attributed to the
  word. `update`'s summary therefore publishes that class `sync` whatever the body does with it
  (§15.3), and **every use of `Ref.update`, in any module, demands its copy**: a function that may
  suspend, passed there directly, through a `let`, through a record or through another function's
  parameter, is `sync_boundary` at the argument, with the one-hop chain (§15.4). A wrapper a
  program writes — `bump r = Ref.update r (λn → n + 1)`, or one that takes the function as a
  parameter — publishes the demand on, with nothing written (§15.3, first bullet).
- **A body that made the marked class suspend itself** would be `sync_boundary` at the word in
  `core/Ref.beni`, *"`update`'s signature marks this function `sync`"* — the mark is checked against
  core's own code, not trusted, which is the reason to prefer it to a `foreign` whose sibling no
  check reads.
- **It is not a type.** `sync (a → a)` unifies with any `a → a`; the demand rides beside
  unification (§15.1).

**What it buys, stated as a guarantee.** A function that cannot suspend runs from its first
instruction to its return without any other fiber running (§17.1 item 3), so between `get` and
`set` nothing else can write the cell, and **no update is lost**. Effect states the same of its
`Ref.update` (`Ref.ts:573`, whose body is `self.ref.current = f(self.ref.current)`), where it
holds because an `Effect`'s plain function argument cannot run effects.

**What it does not promise.** `sync` refuses suspension, not impurity. An `f` that is itself
`impure` may write the same `Ref` — an `f` that calls `Ref.set r 0` and then returns `n + 1` —
and then `update`'s own write, which comes last, wins. That is a deterministic consequence of the program's own code,
not a race, and it is what Effect's `update` does with a function that writes the cell; the doc
comment says so. A program that needs an update which itself waits — a read, a request, then the
write — uses `Ref.Locked` (P9), a `Ref` behind a one-permit `Semaphore`, exactly Effect's
`SynchronizedRef` (`SynchronizedRef.ts:307`).
*Amended 2026-12-29 (#981; built the same day, slice R1, #3338):* **withdrawn for `update` and `modify`.**
Their function is `pure` now (§17.4, amended), so an `f` that writes the same `Ref`, or any `Ref`, or
logs through `Log`, is refused (`impure_callback`; a call into core `Debug` is allowed, §15.1): with the contents edited in place, a write of the cell inside the
function would change the value the function is still reading. `check/good/RefUpdateImpure` becomes a
`check/bad/` fixture, and the old `sync_boundary` fixtures below now report `impure_callback`.

**Which other core signatures carry it.** Every function parameter in this section that core
calls synchronously, during the call: `Ref.update`'s and `modify`'s `f`, a log sink and a trace
exporter (§17.11). A thunk the runtime runs in a fiber — a spawned body, a combinator's branch,
the work `retry` repeats — is left unmarked (report 43 §9.6), because waiting is what a fiber is
for.

**Fixtures.** `check/bad/RefUpdateSuspends` (a function that calls `Task.sleep` handed to
`Ref.update`: `sync_boundary` at the argument, the chain naming `Task.sleep`);
`check/bad/RefUpdateWrapperSuspends` (the same through a program's own wrapper that takes the
function as a parameter: the demand published on, the error at the wrapper's caller);
`check/good/RefUpdateImpure` (an `impure` function, which `Log`s, is accepted).

### 17.3 The kernel's last pieces (P1)

```elm
-- core/Task.beni — additions
pub resume : Resume a, a → ⊤                                   -- K
pub never : ⊤ → a
pub poll : Fiber a → Maybe (Exit a)                             -- K
pub joinAll : List (Fiber a) → List a
pub cancelAll : List (Fiber a) → ⊤
pub spawnDetached : (⊤ → a) → Fiber a                          -- K
pub foreign type Restore                                        -- K: opaque, as `Fiber` is
pub uninterruptibleMask : (Restore → a) → a                     -- K
pub restore : Restore, (⊤ → b) → b                             -- K
pub onExit : (⊤ → a), (Exit a → ⊤) → a
pub defer : Scope, (Exit ⊤ → ⊤) → ⊤                          -- K
```

**`resume r value`** — rung `impure`. Hands `value` to the fiber waiting on `r` (the `Resume` a
`Task.callback` registration was given) and queues it; the waiting fiber runs at a later turn,
never inside `resume` (§17.1 item 3). One-shot: a second `resume` of the same `Resume`, a `resume`
after the waiting fiber was cancelled (its wait is done, §6.2 item 3), and a `resume` during the
teardown's *stopping* phase all do nothing (`boundary.md` §9.8.14 (d) step 6; research 48 §4.1). A
`resume` called while the registration function is still running answers the wait at once, with no
park, as a platform's synchronous callback does today (`Task.callback`'s documentation). It is the
one function that lets a program — not only a platform, through `Js` — finish a wait it started,
and with `Ref` it makes every primitive of §17.4 and §17.9 ordinary beni (research 48 §0 finding
2). **The `Y` sentinel cannot leak through it**: `resume` is `impure`, never `suspends`, and passes
a beni value to a JavaScript function the kernel made; no beni value is the sentinel (§16.1).
Effect: the `resume` its `callback` hands out (`effect.ts:1218`), which a program may hold and call.

**`never ()`** — parks forever: a `callback` whose registration keeps nothing and whose canceller
does nothing. Cancelling the fiber ends the wait like any other. Under Node a program whose every
fiber is in `never` is §17.10's case. Effect: `Effect.never` (`effect.ts:1227`,
`callback(constVoid)`).

**`poll fiber`** — rung `impure`. `Just` the fiber's `Exit` once it has ended, `Nothing` while it
runs, without waiting. A fiber that is cancelled but still running its cleanup is running, as
`Task.running` already says. Effect: `pollUnsafe` on the fiber (`Fiber.ts:86`).

**`joinAll fibers`** — waits for every fiber in the list, then: when any ended `Cancelled`, the
caller is cancelled (as `join` of that fiber would cancel it, A2); otherwise their values, in list
order. It waits for all before deciding, as Effect's `Fiber.joinAll` (`Fiber.ts:330`) awaits every
fiber before it fails; a list that names one fiber twice waits once and gives its value twice.
**`cancelAll fibers`** — interrupts every fiber in the list, in list order, then waits until all
have ended; Effect's `interruptAll` (`effect.ts:934`: interrupt each, then await all). Neither
takes ownership: a fiber that belongs to a scope still belongs to it.

**`spawnDetached work`** — rung `impure`. Starts `work` in a fiber that is **not** a child of the
current one: it is a root, kept in the registry of roots that `boundary.md` §9.8.14 (c) built, so
it outlives the fiber that started it, is not cancelled when that fiber ends, and is reached by
`Task.shutdown` with every other root. It inherits the four slots of §17.5 from the fiber (or the
outside-any-fiber record) that started it, as Effect's `forkDetach` keeps its parent's context
(`Effect.ts:8704`, `effect.ts:5477`). What ends it is its own end, `Task.cancel`, or a shutdown —
on a page the defect teardown, on Node the end of `Io.run` (§17.10). Its children are its own, as
any fiber's are.

**`uninterruptibleMask λrestore → …`** and **`restore token work`.** The mask runs its function
uninterruptibly, exactly as `uninterruptible` does, and hands it a `Restore` token. `restore token
work` runs `work` with the interruptibility that held **where the mask was entered** — so inside a
mask entered from interruptible code, `work` is interruptible, and inside a mask entered from an
uninterruptible region it is not — and puts the mask's back when `work` ends, either way. Effect:
`uninterruptibleMask(restore => …)` (`Effect.ts:7422`, `effect.ts:4550`), whose `restore` is a
function polymorphic in its effect; a token plus a function of it needs no rank-2 type (research 48
§2.2). An interrupt latched while masked is delivered at the next suspension point inside the
restored region, or after the mask at the next suspension point there — beni's rule (§16.4, report
43 §9.2 rule 2), not Effect's moment of unmasking, for the reason `boundary.md` §9.8.14 (a) gives.
**A token used where it cannot mean anything** — after its mask has returned, or by a fiber other
than the one that entered the mask — runs `work` with the interruptibility it already has: it
restores nothing, never unmasks someone else's region, and is not an error. `bracket` is unchanged;
`Semaphore.withPermits` (§17.9) is the first library user, as `Semaphore.ts:289` is Effect's.

**`onExit work finally`** — `bracket` with no resource: runs `work`, then `finally` with `Done
value` or `Cancelled`, uninterruptibly, and returns the value (or goes on being cancelled).
Effect's `onExit` (`Effect.ts:6987`); `ensuring` and `onInterrupt` are a `case` on the `Exit`.
`finally` may suspend, as every finaliser may (§16.4).

**`defer scope finally`** — a finaliser on a **scope** rather than on an expression: it runs when
the scope closes, after the scope's fibers have been cancelled and awaited (A11), **last added
first**, uninterruptibly, told `Done ()` when the scope's function returned and `Cancelled` when
the fiber running it was cancelled. Added to a scope that has already closed, it runs **at once**,
in the calling fiber, told `Cancelled` — Effect's rule for a finaliser added to a closed scope
(report 23 case 4.3; `Scope.ts:348`). A root scope's deferred finalisers run when `closeRoot`
closes it, in one fiber `closeRoot` starts for them (it does not wait, as it waits for nothing
else), and at a teardown with the root's other cleanup.

*Amended 2026-10-02, as K5 built it (`plans/core-in-beni.md` K5's note).* Two points the text above
left open. **What a root's deferred finalisers are told:** `Done ()` when `closeRoot` closes the
root — the root ended as its owner asked, which is a normal close, though its fibers were cancelled
— and `Cancelled` at a teardown, each root's after that root's fibers have ended, the roots in the
order they were listed. **When a scope counts as closed for `defer`:** from the moment it starts to
close — its fibers being cancelled — not only once it has, as Effect marks a scope `Closed` before
running its finalisers (`Scope.ts`); so a finaliser a child's release defers on its own closing
scope runs at once, told `Cancelled`. A `defer` on a root that has never run a fiber lists the root
in the registry, so the teardown finds it.

*Amended 2026-10-26 (#1040): `Task.forever`.*

```elm
-- core/Task.beni — addition
pub forever : (⊤ → a) → b
```

**`forever work`** runs `work` again and again, and ends only when its fiber is cancelled. Then the
cleanup of the run in progress runs, as for any cancelled work. It is a tail-recursive loop in
`core/Task.beni` with no runtime support, so a loop of any length uses no stack. **After each run
it yields, as `yieldNow` does.** A fiber switches only at a suspension point (§17.1 item 3), so a
`work` that never suspends would otherwise hold the scheduler for ever: no other fiber would run,
no timer would fire, and the cancel that should end the loop could not be delivered. The yield
is that suspension point. It also brings the drain's budget into play: after 64 resumptions the
rest runs in a macrotask, so a page renders and timers fire while the loop spins. The budget alone
would not help, because it counts resumptions, and a loop that never suspends is never resumed.
Effect's `forever` yields in the same place (`internal/effect.ts:2586`: `flatMap(self, (_) => yieldNow)`,
unless `disableYield`). beni offers no `disableYield`: it would buy only speed, and it would give
back the starvation. Fixtures: `run/TaskForeverCancelled` (a loop parked on a queue is cancelled,
and its run's release and the loop's `onExit` both run), `run/TaskForeverNoStack` (100 000 runs
that never wait, and 100 000 that wait on a `bounded 1` queue) and `run/TaskForeverYields` (another
fiber runs between two runs, and a real 1 ms timer fires while the loop spins).

### 17.4 `Ref` and `Deferred` (P1)

```elm
-- core/Ref.beni
pub opaque type Ref a
pub make : a → Ref a                     -- impure: a new cell
pub get : Ref a → a                      -- impure
pub set : Ref a, a → ⊤                  -- impure
pub update : Ref a, sync (a → a) → ⊤
pub modify : Ref a, sync (a → b × a) → b

-- core/Deferred.beni
pub opaque type Deferred a
pub make : ⊤ → Deferred a               -- impure
pub wait : Deferred a → a                -- parks until completed
pub complete : Deferred a, a → Bool      -- impure: True if this call completed it
pub poll : Deferred a → Maybe a          -- impure
pub isDone : Deferred a → Bool           -- impure
```

**`Ref`** is a mutable cell that any fiber may read and write — Effect's `Ref` (`Ref.ts:173`,
`:200`, `:236`, `:573`, `:461`) and the `Js.Ref` core and the platforms already have, offered to
every program (decision 3; rule 7: nothing withheld). **Every operation must infer `impure`**, the
owner's A5 where it is load-bearing: `make` because two cells made by two calls are two identities
and `--release` may not merge them, `get` because two reads around a `set` are two different values
and `--release` may not memoise one into the other (report 22 §4.1). `Js.ref` was `pure` until 2026-12-31 (#2520), so `make`
could not be a bare `Js.ref`; its body builds its cell with an operation that is `impure`, and the
fixtures below are what proves it. `update` and `modify` are §17.2's. There is no `getAndSet`,
`updateAndGet` and the like: each is a `modify` (`Ref.ts:59-747` has a dozen of them, every one a
`modify` with a fixed function).

**`Deferred`** is a value that is completed once and waited for by any number of fibers — Effect's
`Deferred` (`Deferred.ts:172`, `:174`, `:261`, `:701`, `:749`). **`wait d`** returns the value at once
when `d` is complete, and otherwise parks until it is; a cancelled waiter is removed from the
waiter list by its canceller (`Deferred.ts:179-186` is the model, line for line). **`complete d
value`** completes `d` and returns `True`, then queues every waiter, **in the order they began to
wait**; when `d` was already complete it changes nothing and returns `False` — the first completion
wins (report 23 case 6.1). `fail`, `die` and `interrupt` are not offered: a failure is a `Result`
carried in `a`, a defect is fatal (A1), and a waiter that should stop is cancelled. Both modules
are beni over `Js` and `Task.callback`/`Task.resume`; neither is a kernel change.

**Fixtures.** `run/RefModify` (`update`, `modify`, `set`, `get`; both builds);
`run/RefMakeDistinct` (two `Ref.make 0` in one function are two cells under `--release`);
`run/RefReadsKeptInRelease` (two `Ref.get`s around a `Ref.set` read two values in both builds);
`run/RefUpdateAcrossFibers` (two fibers each `update` the same cell 1 000 times, yielding between
updates: 2 000, every time); `run/DeferredWaitComplete` (three waiters woken in wait order, the
value read by `poll` and `isDone`); `run/DeferredSecondComplete` (`True`, then `False`, the first
value kept); `run/DeferredWaiterCancelled` (a cancelled waiter is removed: the next `complete`
reaches the live waiter and nothing else); `run/TaskShutdown` gains a `Deferred` waiter (research
48 §4.1). For §17.3: `run/ResumeOneShot` (report 23 row 3: the second `resume` does nothing),
`run/ResumeAfterCancel`, `run/CancelReentrant` (row 8), `run/UninterruptibleLatch` (row 11),
`run/UninterruptibleMaskRestore` (row 13: interruptible inside `restore`, not outside it),
`run/RestoreOutsideMask` (a token used after its mask, and by another fiber, restores nothing),
`run/SpawnDetached` (row 24: it still runs after its parent ends, and `Task.shutdown` reaches it),
`run/PollFiber`, `run/JoinAllCancelAll`, `run/OnExitSeesOutcome`, `run/ScopeDeferLifo`,
`run/ScopeDeferAfterClose` (runs at once, told `Cancelled`).

*Amended 2026-12-29 (#981, the owner's decision; specified, not built: [`ownership-kernel.md`](ownership-kernel.md)
§13 item 14, slices in [`plans/ref-with.md`](../../plans/ref-with.md)).* **`Ref.get` is replaced by a borrow.**
The surface is now:

```elm
pub make : a → Ref a                     -- impure: a new cell; the cell owns what it is given
pub with : Ref a, pure (a → b) → b       -- impure: the answer may hold no part of the contents
pub set : Ref a, a → ⊤                   -- impure; the cell owns what it is given
pub update : Ref a, pure (a → a) → ⊤
pub modify : Ref a, pure (a → b × a) → b
```

`with` hands its function the contents for the length of the call, and the answer may hold no part of
them: a scalar, a value built new and an explicit `List.copy` or `Record.copy` are fine, the contents
themselves are not (`borrow_escapes`). The three functions are marked `pure` where they were `sync`:
pure implies sync, so §17.2's guarantee that no update is lost stands, and a pure function also
reaches no `Ref` operation, of this cell or another, and runs no other fiber (`impure_callback`).
A call into core `Debug` does not make it impure for this (the owner, 2026-12-29; §15.1).
`make` and `set` move the value into the cell (`stored_still_used` where something else still holds
it). With no holder of the contents outside these calls, the ownership checker edits the contents in
place wherever `update` and `modify` write them, from any code, any fiber and any closure (kernel §13
item 14). An impure update is no longer offered: the work is done before or after the call. This is a
departure from Effect, whose `Ref.get` answers the value and whose `update` takes a plain function of
the value, which cannot run an effect but is not checked to be pure: an Effect value is never changed in place, and a beni value in a cell is (research 48, the
`Ref` row, amended the same day). `Deferred` is unchanged. Fixtures: `run/RefModify` and
`run/RefReadsKeptInRelease` move to `with` in slice R2; `run/RefUpdateAcrossFibers` stands as it is.

### 17.5 The fiber's four slots (decision 13)

A7 refused a general `Context` and allowed a few fixed per-fiber slots; Effect v4 made the same
move when it replaced `FiberRef` with `Context.Reference` (`Context.ts:1325`; research 48 §2.6).
The fiber record gains **four fields** — the one literal keeps one hidden class (research 49 §2) —
and the outside-any-fiber record the same four:

| Slot | Holds | Default | Read by |
|---|---|---|---|
| **clock** | the real clock, or a `Clock.Virtual` (§17.6) | the real clock | `Task.sleep`, `Clock.now`, `Clock.elapsed` (§17.6's amendment of 2026-11-05), `Log`'s time and spans, `Trace`'s times, `retry`/`repeat`'s elapsed time, `Time.now` |
| **scheduler** | the scheduler the fiber's resumptions are queued on | the one scheduler of §16.4 | the kernel. **No API in this section writes it**: it exists so that a deterministic scheduler for tests can be installed per subtree later without adding a field to every fiber (report 21 §8.4: retrofitting one means threading it through every primitive) |
| **log context** | the annotations, the log spans, the minimum level and a sink override (§17.11), and the current trace span | none, none, `Info`, none, none | `Log`, `Trace` |
| **random seed** | `Maybe` a seed of core's `Random.Pcg` | `Nothing` | `retry`/`repeat`'s jitter (§17.8); `Random.withSeed` and the platforms' `Random.value` (P9) |

*Amended 2026-10-21 (#551):* the log context's default minimum is none, not `Info`. A context with
no minimum of its own reads the program's minimum when a line is written. `Log.setMinimum` sets
it, and it is `Info` until a call (§17.11, amended the same day).

**Inheritance.** A fiber started by `spawn`, `spawnIn`, `spawnDetached` or a combinator of §17.7
copies its starter's four fields **by reference** at the start — Effect's fork copies the parent's
context the same way. A fiber `Task.start` makes (a platform's root) gets the defaults. Every slot
value is immutable, so sharing one is safe: a change makes a new value.

*Amended 2026-10-22 (#597; the owner, Cesar, dashboard `node-log-q3`):* a page program's command
is made in one place and run in another, after `update` has returned. Its body has the **log
context** of the place where the command was made: `Cmd.perform`, `Cmd.keyed` and
`Cmd.afterRender` read the log-context slot when they make the command, and the body runs inside
that context, in whatever fiber, or none, the page runs it in (`Task.keepLogContext`). The other
slots are the running fiber's. Which context the `update` of a message that a body sends has is
open (dashboard `node-log-q4`). `boundary.md` §9.8.16 (b), amended the same day, has the details.

*Amended 2026-10-23 (#818; the owner, Cesar, dashboard `node-log-q4`):* this decides the
sentence above that calls the question open. A message's `update` has the program's log context,
whoever sends the message: a context stops at the body. When the caller of the page's `send` has
a log context of its own, `send` runs `update` inside `Task.withoutLogContext`, which sets the
slot to the default and puts the old one back when `update` returns. When `update` throws and
leaves finalisers on the fiber, the old slots go back under them, so that each finaliser runs at
the teardown with the context that it was put on in, as an `onExit` finaliser would. So the
`annotate` around a body does not reach the `update` of a message that the body sends, or that
`update`'s commands. The other slots are the caller's. `boundary.md` §9.8.16 (b), amended the
same day, has the details.

*Amended 2026-11-06 (#1153):* `send` now puts the caller's slots back after every `update`, also
when the caller has no log context of its own, through `Task.beginUpdate` and `Task.endUpdate`,
which replace `withoutLogContext`. A body that goes on after a throw that the DOM reports thus
has its own context, also when it has none. `boundary.md` §9.8.16 (b), amended the same day, has
the details.

**Changing a slot** is only ever **scoped to a function**: `Clock.run`, `Log.annotate`, `Log.span`,
`Log.minimum`, `Log.withSink`, `Trace.span`, `Trace.withExporter` and (P9) `Random.withSeed` set
the field on the current fiber (or the outside record), run their function, and put the old value
back when it ends — returned or cancelled, as an `onExit` finaliser would. A fiber started inside
keeps what it copied, after the function has returned. There is no `set` for a slot.

**Cost.** Four fields written per fiber start, one read where a slot is used. K5 measures spawn and
join against research 49 §4.3's figures; a reproducible loss is a wall reported to the owner, never
a reason to drop a slot (`CLAUDE.md` rule 10).

*Amended 2026-10-02 (the owner, after K5's measurement).* **The four slots are one field, `slots`,
holding one immutable record** `{ clock, scheduler, logContext, seed }`, not four fields. K5 built
four and measured them: copying four fields on every start cost the release fan-out of research
49's workloads +3.5 % instructions per spawned fiber, the release cancellation +4.5 %, and every
fiber program 18–90 brotli bytes. One field copied by reference brought fan-out back but still cost
the cancellation about +1 %, and that remainder was the field itself: the same kernel without it
measured equal to the base. So **the field is not in the fiber literal**: `fork` adds it — copying
its starter's — only once some slot has been set anywhere in the program, behind a cell that only
the slot-setting functions write. A program that never sets a slot (every program on `master`)
folds that check away, and its fibers are byte for byte and instruction for instruction what they
were; this is §17.1 item 6 applied to the slots too, and the exception it names is withdrawn. A
program that sets one pays the copy on every start after the first set, and its fibers made before
it carry no field — which reads as every slot at its default, as an undefined record or field does.
Nothing else changes in meaning: inheritance is the copy of that one reference, a scoped change —
`Clock.run`, `Log.annotate` and the rest — sets the field to a **new** record with the one slot
changed and puts the old record back when its function ends, and reading a slot is two loads, paid
only where a slot is read.

*Amended 2026-10-22 (#596; `boundary.md` §9.12 (d), (e.5) and (f)): the scheduler slot gets its
writer.* **`Task.withScheduler`** sets the slot, and a fiber whose slot names a scheduler is queued
through that scheduler and never through the program's drain. The `cloudflare` platform needs one
scheduler per request and one per Durable Object instance, so that a fiber resumes only in the I/O
context it belongs to — the host refuses I/O "on behalf of a different request", and core's one
drain per isolate crosses that line (§9.12 (d), *measured*) — and so that a defect stops only its
own request or object.

*Amended 2026-11-05 (the owner's D8, `language.md` §13.6; #1994, built 2026-11-15 as the amendment
of that date in the list below says):* **only a
platform's scheduler contains a defect.** A scheduler made with `schedulerWith` for a request or an
object stops alone, because the platform defines that unit of failure. A scheduler a program makes
with `Task.scheduler` contains nothing: a defect under it stops that scheduler, and then the
program, as a defect in any fiber does. Every sentence of this section about a scheduler's defect,
and `core/Task.beni`'s doc comment on `Scheduler`, reads so; the comment changes with the fix.

```elm
-- core/Task.beni
pub foreign type Scheduler
pub scheduler : sync (⊤ → ⊤) → Scheduler                       -- drains in a microtask of its own; the defect hook; what a program uses
pub schedulerWith : sync ((⊤ → ⊤) → ⊤), sync ((⊤ → ⊤) → ⊤), sync (⊤ → ⊤) → Scheduler   -- for a platform: how a drain is queued, how a long drain goes on, and the defect hook (amended with the Worker slice)
pub withScheduler : Scheduler, (⊤ → a) → a                     -- the slot's writer, scoped to `work` as every slot change is
pub stopScheduler : Scheduler, Int, sync (Int → ⊤) → ⊤         -- `shutdown` for one scheduler
pub schedulerBusy : Scheduler → Bool                           -- whether a fiber of it still runs (the Worker slice, 2026-10-22)
pub onSchedulerIdle : Scheduler, sync (⊤ → ⊤) → ⊤              -- `f` once, the next time none does; at once when none does now
pub schedulersListed : ⊤ → Int                                 -- how many the kernel lists, for a platform's test hook
pub schedulerFibers : Scheduler → Int                          -- how many still run (the object slice, 2026-10-22)
pub onSchedulerCount : Scheduler, sync (Int → ⊤) → ⊤           -- `f` with the count each time one ends or leaves; one `f` watches
```

- **A scheduler is a queue of its own**: the ready work of its fibers, FIFO, drained as the
  program's queue is — 64 resumptions, then the rest in a later turn — but by a drain of its own,
  which `run` queues. The kernel calls `run` once per batch, when work arrives at an empty queue,
  with the drain as its argument; `run` must run the drain **later** — in a microtask, a promise
  reaction, a host callback — and never during the call, which would run a woken fiber inside
  the call that woke it (§17.1 item 3); a `run` that calls the drain during the call is a defect
  the drain names (*2026-10-22, P699-10*). `scheduler hook`'s `run` is `queueMicrotask`, and the
  rest of a drain that has used its 64 resumptions goes on in the program's macrotask, as the
  program's own drain does, so a timer, I/O or a render gets its turn while a fiber under it keeps
  yielding (*P699-4*). *Amended with the Worker slice (2026-10-22, P705-5):* `schedulerWith` takes
  its continuation as a second function, `more`, called with the rest of a drain that has used its
  64 resumptions, which must run it in a later turn of the host's event loop — on `cloudflare`, a
  timer of zero in the request's own context, so that a request that keeps yielding starves no
  other request of the isolate, where a reaction would run the next batch before the loop turned;
  `run` is where every drain starts, through a promise made in the request's own context, so that
  a continuation runs where its I/O is allowed (§9.12 (d)). `schedulersListed` answers how many
  schedulers the kernel lists, for a platform's test hook: a request's scheduler must leave the
  list once nothing of it runs.
- **The slot's writer.** `withScheduler s work` sets the calling fiber's scheduler slot to `s` for
  `work`, as `Clock.run` sets the clock: a new slot record with the one slot changed, and the old
  one back when `work` ends, returned or cancelled. While inside, the calling fiber is **lent** to
  `s`: its own resumptions go through `s`'s queue. The fibers `work` starts copy the slot
  (*Inheritance*) and **belong** to `s`: a fiber belongs to the scheduler its slot names when it
  starts — `spawn`, `spawnIn`, `spawnDetached`, a combinator's child — for its whole life, whatever
  its slot is set to later; and a root scope (`openRoot`) belongs to the scheduler of the first
  fiber it is given. A fiber inside `withScheduler` of one scheduler twice is lent once, for the
  whole of the outer call (*P699-2*). `start`'s root fiber belongs to the program's scheduler, as before: a platform
  that wants a request's fiber on a scheduler of its own writes `Task.start (λ⊤ → Task.withScheduler
  s body) report`, and the root is lent for the whole of `body`.
- **A defect under a scheduler stops that scheduler alone** — §9.8.14 (b)'s three phases, for one
  scheduler. A throw that leaves `s`'s drain: in the **stop**, `s` enters *stopping*, runs nothing
  more and calls its defect hook, `schedulerWith`'s second argument, the per-scheduler form of
  `onDefect` under the same rule — the hook is `sync`, the one piece of program code that runs
  there, and no finaliser and no canceller does; `scheduler hook` takes the same hook, `λ⊤ → ⊤`
  when nothing needs to know (*P699-6*); the throw then goes on to the **host** unchanged, out of whatever
  `run` queued the drain in, so a promise `run` used rejects with it; then the **teardown** of `s`
  runs, queued through `run` and not through the program's macrotask: every root scope of `s` is
  closed, every fiber that belongs to `s` and every fiber lent to it is interrupted, the culprit
  is unwound, their finalisers run under `s`'s deadline — the deferred finalisers of its root
  scopes (`Task.defer`) in a fiber of `s`'s own, under the same deadline and before `done`
  (*P699-3*) — and when the last has ended `s` is *stopped* for good. The program's scheduler and
  every other scheduler are not touched: their fibers run on and their queues drain as before. A
  throw that leaves the program's drain is what it was: the program stops, and every scheduler
  with it (below). *Amended 2026-11-05 by the owner's decision (#1994), built 2026-11-15:* **a
  scheduler a program makes contains nothing.** A defect under `scheduler hook` stops that
  scheduler, as above, and then the program, as a throw out of the program's drain does: its
  hook runs first, then the program enters *stopping* and the hook `onDefect` was given runs,
  which on a page stops every program of it. Only `schedulerWith`, a platform's per-request or
  per-object scheduler, contains a defect, because the platform defines its unit of failure
  (`boundary.md` §9.12). The scheduler record says which (`contains`), and `failedS` reads it.
  Page: `browser/tea/DefectUnderScheduler`.
- **A scheduler that has stopped for good is a dead end** (*P699-1*). A fiber resumed through it
  afterwards — one that names it in its slot, or one lent to it — is cancelled, and its cleanup
  runs on the program's queue; a fiber started under it is cancelled before it runs, as `fork`
  does while the program stops. `withScheduler` of a scheduler that is stopping or has stopped
  cancels the calling fiber at once, as `join` of a cancelled fiber does, and `work` never runs
  (*R2-1*: a stop starts nothing new under it, from its first phase on); so **`withScheduler` may
  suspend**, and a `sync` function cannot call it (*R2-5*). Outside any fiber `work` runs, and
  every fiber it starts is cancelled before it runs. `soon` work queued under it is dropped.
  Nothing waits on the dead queue, so a program that kept the `Scheduler` value ends as it would
  have. The deferred finalisers of a root scope that belongs to a scheduler run in a fiber of
  that scheduler whichever way the scope closes, `closeRoot` included (*R2-2*).
- **`stopScheduler s deadline done`** is `shutdown` for one scheduler: it closes `s`'s root scopes,
  cancels its fibers and the fibers lent to it, drops its queued work and starts nothing new under
  it; a finaliser that waits is given `deadline` milliseconds from the call, and `done` is called
  once every fiber of `s` has ended, with how many were cut short. It returns at once — the cleanup
  runs in `s`'s later turns — and a second call does nothing. It is what the `cloudflare` platform
  calls at a request's deadline (§9.12 (d)), and what an object's defect hook calls before
  `ctx.abort` (§9.12 (f)). A lent fiber is cancelled whole, its children included, whichever
  scheduler they belong to, because cancellation is structured (§16.4). **The program's `shutdown`**
  stops every scheduler made as well, with its own deadline — a scheduler already stopping keeps
  the deadline it was given — and the cleanups cut short under a scheduler count in `shutdown`'s
  `done` (*P699-8*), so nothing outlives the program and nothing cut goes uncounted. A
  scheduler that has stopped for good leaves the kernel's list, so a platform that makes one per
  request holds none of them. *Added with the Worker slice (2026-10-22; `boundary.md` §9.12 (d)):*
  **`schedulerBusy`** says whether a fiber of a scheduler still runs — belonging or lent, running
  or parked; false before any has started and once every one has ended. **`onSchedulerIdle s f`**
  calls `f` once, the next time no fiber of `s` runs, and at once, during the call, when none
  does now; one `f` waits, the last one given replacing the one before; `f` runs at the end of
  the last fiber, where that fiber's `complete` or its leave from `withScheduler` counts it off,
  with that fiber still the current one, so a `resume` from `f` is queued as any other, and a
  `spawn` there — from a fiber that has ended and can own no child — starts a root fiber of the
  same scheduler, which that scheduler's stop reaches; during a stop it runs when the last fiber
  ends, before `done`. They are what the `cloudflare` platform asks after a request's answer: with no
  fiber running nothing is held, otherwise `waitUntil` holds a promise that `onSchedulerIdle`
  settles when the last fiber ends, or the deadline's timer settles by stopping the scheduler.
  The `workers/` fixtures cover them in the host (§9.12 (k)). *Added with the object slice (2026-10-22;
  §9.12 (e.10)):* **`schedulerFibers`** is the count `schedulerBusy` tests, and **`onSchedulerCount s
  f`** calls `f` with the count each time a fiber of `s` ends or leaves it, where `onSchedulerIdle`'s
  function runs; one `f` watches, the last given. An object's scheduler always holds its consumer
  fiber, so a count above one says a fiber a handler started still runs, and the count's drop to
  one is when an unanswered `ask` can be told `NoReply`.
  *Amended 2026-11-10 (#2093; Cesar's decision, 2026-11-10, dashboard `scheduler-stop-lent-q1`: "both deadlines cut", the first that passes):* **a fiber lent to
  another scheduler stays under its own scheduler's deadline.** A fiber of `s` whose finaliser
  enters `withScheduler s2` and waits there is under two deadlines: the deadline of `s`, the
  scheduler it belongs to, and the deadline of `s2`, the scheduler it is lent to. Each one cuts the
  finaliser when it passes, so the first that passes cuts it, as `boundary.md` §9.8.14 (f) cuts a
  finaliser of the scheduler's own. The cut counts in the `done` of `s` once the deadline of `s` has
  passed, and otherwise in the `done` of `s2`. Before, only the scheduler the slot named could cut:
  the release waited inside `s2`, so the stop of `s` never ended, `schedulerBusy s` stayed `True` and
  `done` was never called. A stop of `s2` itself cancels the lent wait in its sweep (§9.8.14 (d) step
  1), before any deadline. Fixtures: `run/SchedulerStopLent` (only `s` stops: its deadline cuts the
  release, `done` is told 1), `run/SchedulerStopLentBoth` (both stop: the sweep of `s2` ends the
  release, each `done` is told 0).
- **`soon` work** queued from under a scheduler goes on that scheduler's queue and is dropped once
  the scheduler has stopped, as the program's is. `fromHost` and `onTurn` are the program
  scheduler's: a wake under a scheduler always goes through its `run`.
- **The clock, the log context and the seed are slots of their own.** A scheduler changes nothing
  of them, and `Log.setSink` stays program-wide (§17.11).
- **Cost** (§17.1 item 6). A program that makes no scheduler pays nothing in a release build: the
  kernel asks whether one exists behind a cell that only `scheduler`, `schedulerWith` and
  `withScheduler` write, and a release build that reaches none of them folds the question away, as
  it folds `slotted`, measured on every corpus program (the pull request, as #688 did). **A
  development build pays**: nothing folds there, so every program that reaches the kernel carries
  the helpers the hot paths call behind that cell, about 3.4 to 3.8 kB raw and 0.6 kB brotli of
  `_core/Task.mjs` (measured after the review's fixes); the teardown itself is reachable only
  through the record a maker fills, which is what keeps the cost at that. Moving the hot-path helpers behind the same record removes it:
  issue #700. A fiber that belongs to a scheduler carries one field more — the scheduler it
  belongs to, written at its start — and a drain of a scheduler costs what the program's costs,
  plus the `run` call per batch.
- **Fixtures.** `run/SchedulerOwnQueue`: two fibers that yield under two schedulers run one after
  the other, where under one scheduler they alternate — a fiber resumes through its own queue.
  `run/SchedulerStop`: `stopScheduler` on one scheduler cancels its fibers and runs their
  finalisers, cuts one that waits past the deadline and tells `done` 1, while a fiber under
  another scheduler runs on and ends. `run/SchedulerDefect`: a throw under one scheduler runs that
  scheduler's hook and not the other's, and ends the program as every defect on `node` does
  (`.crash`). *Added 2026-10-22 (the review of #699):* `run/SchedulerConfined`, a project whose
  test platform's `run` hands a throw to a promise, so the process goes on: the throwing
  scheduler's hook runs, its other fiber's release runs, the second scheduler's fibers run to
  their ends and the program exits 0; `run/SchedulerWakeQueued` (a wake across schedulers queues
  the woken fiber: the waker's next line comes first); `run/SchedulerStopped` (`withScheduler` of
  a stopped scheduler cancels the caller); `run/SchedulerNested` (lent once, cancelled whole);
  `run/SchedulerDeferred` (a root scope's deferred finaliser runs under the scheduler's deadline,
  cut and counted); `run/SchedulerYields` (a timer fires while a fiber under a scheduler keeps
  yielding); `run/SchedulerStopping` (a fiber that enters a scheduler during its teardown is
  cancelled); `run/SchedulerCloseRoot` (`closeRoot`'s deferred finaliser runs under the
  scheduler, cut by its deadline); `run/SchedulerShutdownCount` (`shutdown` counts a cut under
  a scheduler); `check/bad/SchedulerHookWaits` (a hook that waits is refused);
  `run/SchedulerDrainsAtOnce` (a `run` that drains during the call is the named defect). The
  `cloudflare` fixtures of §9.12 (k) take the rest when the platform lands.

### 17.6 Time: `Duration`, `Task.sleep`, `Clock` (P2)

```elm
-- core/Duration.beni
pub opaque type Duration                 -- whole milliseconds, never negative; eq and compare derived
pub zero : Duration
pub millis : Int → Duration
pub seconds : Int → Duration
pub minutes : Int → Duration
pub hours : Int → Duration
pub toMillis : Duration → Int
pub sum : Duration, Duration → Duration
pub times : Duration, Float → Duration

-- core/Task.beni
pub sleep : Duration → ⊤                                        -- K: through the clock slot

-- core/Clock.beni
pub now : ⊤ → Int                       -- impure: epoch milliseconds, through the clock slot
pub opaque type Virtual
pub virtual : Int → Virtual              -- impure: a new clock reading these epoch milliseconds
pub run : Virtual, (⊤ → a) → a
pub adjust : Virtual, Duration → ⊤
```

**`Duration`** is a length of time in **whole milliseconds, never negative**: `millis`, `seconds`,
`minutes` and `hours` clamp a negative count to `zero`, `times` rounds to the nearest millisecond
and clamps at `zero`. Effect's `Duration` (`Duration.ts:691`, `:707`, `:723`, `:788`, `:1408`
`times`, `:1488` `sum`) also carries nanoseconds, infinities and negative lengths
(`Duration.ts:402-419`); beni's timers count milliseconds, nothing here waits forever but
`Task.never`, and a negative wait has no meaning, so the type stays one non-negative `Int` and its
derived `compare` is the order of lengths. The names are Effect's (Elm has no duration); the
browser's `Time.inMillis` stays as `Time`'s own name for `toMillis`.

**`Time.Duration` becomes an alias** of `Duration.Duration`, and `Time.millis`, `Time.seconds` and
`Time.inMillis` stay, as calls of core's (research 48 §4.2), so `Http`'s `timeout : Maybe Duration`
and every page signature are unchanged. `Time.sleep` is `Task.sleep`. `Time.now` reads `Clock.now`,
so a page's code under `Clock.run` sees the virtual time. `Io.sleep` keeps its signature,
`Int → ()`, as `Task.sleep (Duration.millis ms)`, and `Io.js`'s `startTimer` goes.

**`Task.sleep d`** waits `d` on the calling fiber's clock; only that fiber waits. **A duration of
`zero` does not park or yield** — it returns at once, on either clock, so `sleep` never doubles as
`yieldNow` (Effect's test clock does the same, `testing/TestClock.ts:330`). On the real clock it is
one host timer — `setTimeout` through `Js.global`, present in every host beni targets and already
relied on by the teardown's deadline — whose canceller clears it; a wait longer than the timer's
limit, 2³¹ − 1 ms, is a chain of timers, so it never fires early (both hosts clamp a longer delay to
1 ms). On a virtual clock it registers a sleeper (below). Effect: `Effect.sleep` (`Effect.ts:4707`)
over the `Clock` reference (`Clock.ts:51`).

**`Clock.now ()`** is the epoch milliseconds of the calling fiber's clock: `Date.now()` on the real
one, the virtual clock's reading on a virtual one. Effect's `Clock.currentTimeMillis`
(`Clock.ts:265`). A page's or a process's own `Date` is not touched: the browser driver's
host-level clock (`tests/corpus/README.md`) stays what a page that never calls `Clock.run` sees.

**The virtual clock** is a reading and a list of sleepers, ordered by wake time and then by the
order they began to sleep — Effect's `TestClock` (`testing/TestClock.ts:201`, `SleepOrder`).

- **`Clock.virtual t`** makes one, reading `t`, with no sleepers. Two are independent.
- **`Clock.run v work`** runs `work` with the clock slot set to `v` (§17.5), so `work` and every
  fiber it starts — and the fibers those start — sleep on and read `v`.
- **`Clock.adjust v d`** moves `v` forward by `d` (a `zero` changes nothing; time never goes back),
  and returns once everything that moving it woke has run as far as it can:
  1. **settle**: wait until no fiber but the caller is ready to run;
  2. while the earliest sleeper's wake time is at or before the target: set the reading to that
     time, resume **every** sleeper due at exactly that time, in the order they began to sleep, and
     settle again — so a sleeper that the woken code registers, if it is due by the target, is
     woken in the same `adjust`;
  3. set the reading to the target, and return.

  *Settled* means the scheduler's ready queue holds nothing but the caller: every fiber is parked,
  has ended, or is the caller. It does not wait for host events — a real timer, a file read — which
  a test on a virtual clock should not depend on. **Departure from Effect, with the reason.**
  Effect's `adjust` yields **once** after waking each sleeper (`testing/TestClock.ts:361-366`), so a
  woken fiber that yields more than once before it sleeps again can still be running when the next
  sleeper wakes, and the interleaving a test prints depends on how many yields the code under test
  happens to make. Settling makes the order a function of the program alone (§17.1 item 5).
  `adjust` suspends; it is called by the test, outside `Clock.run`, typically from the fiber that
  `spawn`ed the work under test.
- **A sleeper that is cancelled is removed** (§17.1 item 1), so it is never woken, never counted
  and never holds up a settle.
- **A sleeper nobody will ever adjust for** is, under Node, a program that can never wake, and
  §17.10 reports it — Effect logs a warning for a test that sleeps on a `TestClock` it never adjusts
  (`testing/TestClock.ts:338`, `warningStart`); beni ends the program, exit 1.

```elm
-- Three fibers sleeping 30, 10 and 20 ms wake in time order, with no wall time:
main : Program
main = Io.run λ⊤ →
    clock = Clock.virtual 0
    sleeper = λms → λ⊤ → Clock.run clock λ⊤ →
        _ = Task.sleep (Duration.millis ms)
        Debug.log "woke" ms
    fibers = List.map [ 30, 10, 20 ] λms → Task.spawn (sleeper ms)
    _ = Clock.adjust clock (Duration.millis 30)
    _ = Task.joinAll fibers
    Node.print "done"
```

**Fixtures.** `run/VirtualClockSleepOrder` (the program above: 10, 20, 30);
`run/VirtualClockInherited` (a child spawned inside `Clock.run` reads its parent's virtual clock,
and keeps it after `run` returns); `run/VirtualClockNow` (`Clock.now` and `Time`-free arithmetic
before and after an `adjust`); `run/VirtualClockSettles` (a woken fiber that yields three times
before sleeping again finishes those steps before the next sleeper wakes);
`run/VirtualClockSleeperCancelled`; `run/VirtualClockNeverAdjusted` (`.crash`: §17.10's report);
`run/SleepZeroDoesNotYield` (another ready fiber does not run across a `sleep zero`);
`run/DurationArithmetic` (clamping and rounding); page `browser/tea/SleepBeyondTimerLimit` (a
2³¹ + 5 ms sleep on the driver's clock does not fire after `advance 1`, and does after the rest);
every existing `browser/tea/` page unchanged.

*Amended 2026-10-02 (the owner, as P2 was built).* **A `zero` sleep is Effect's, read from its
source, not the rule above.** Effect's real clock answers `sleep(0)` — any delay of at most 0 —
with `yieldNow` (`internal/effect.ts`, `ClockImpl.sleepMillis`: `if (millis <= 0) return
yieldNow`), and its `TestClock` returns at once when the wake time is not after now
(`testing/TestClock.ts`, `sleep`: `if (end <= currentTimestamp) return`). So `Task.sleep zero`
**yields on the real clock** — every other ready fiber runs first, as `yieldNow` — and **returns
at once on a virtual clock**. That keeps `Io.sleep 0`'s meaning: `run/SuspendLoopClosure` relies on
it parking, and it still does. The fixture is `run/SleepZeroYields` in place of
`run/SleepZeroDoesNotYield`. **`Time.every` ticks at least 1 ms apart**: an interval below 1 ms is
1 ms, since with `zero` a subscription's loop would sleep by yielding, forever, and the page would
never go on. Each `retry`/`repeat` step whose schedule answers `zero` (`recurs`, `forever`) yields
in the same way, as Effect's `Schedule` driver sleeps every delay through the clock.

**Where it is built.** `Task.sleep` and the virtual clock's sleepers, `adjust` and its *settle*
are kernel code in `core/Task.beni`, since `sleep` must register a sleeper and *settle* must see
the scheduler's queue. `core/Clock.beni` is a thin module over four `Task` functions whose
parameters or results are `Js.Value` — `currentClock`, `withClock`, `virtualClock`,
`adjustClock` — which a program cannot call usefully, having no way to make a `Js.Value`
(`Debug.logAs`'s precedent). A virtual clock is a record of its reading and its sleepers, kept in
wake-time order and, among equal times, in the order they began to sleep. Setting the clock slot is
the first slot write, so it is what turns on `fork`'s copy of the slots (§17.5's amendment).

*Amended 2026-11-05 (the owner, Cesar, 2026-11-04, `playground-beni-q9`; #1889).* **`Clock.elapsed`
is the monotonic clock.** The playground's own JavaScript measures time with `performance.now()`
(`playground/wasi.js`'s monotonic clock, `playground/worker.js`'s compile time), and beni had no
reading that never goes back: `Clock.now` reads `Date.now()`, which follows the wall clock.

```elm
-- core/Clock.beni
pub elapsed : ⊤ → Float                  -- impure: milliseconds since a start the host chooses, through the clock slot
```

- **The reading** is milliseconds, with a fraction, since a start that the host chooses. The start
  is not the epoch, so a program compares a reading only with another reading of the same clock in
  the same program, and the difference of two readings is how long the work between them took. The
  owner chose milliseconds as a `Float`, which is what `performance.now()` gives, over nanoseconds
  as a 64-bit word. A `Clock.nanos` on `Binary`'s 64-bit word (#1278) can come later; it is not
  part of this amendment.
- **On the real clock** it is the host's `performance.now()`, through `Js.global`, which every host
  beni targets has. In a page and a Web Worker it is the HR-Time monotonic clock, which does not go
  back. On Node it counts from the start of the process (Node's `perf_hooks` documentation). On
  Cloudflare's workerd it is exactly `Date.now()` (`src/workerd/api/performance.c++`,
  `Performance::now`: "due to Spectre concerns it returns exactly what Date.now() returns"),
  `performance.timeOrigin` is 0, and the time moves only after I/O. workerd's default path puts a
  floor at the last time it gave (`src/workerd/io/io-context.c++`, `IoContext::observeTime`), but
  its precise-timers path reads the system calendar clock with no floor, so there the host's
  reading can go back.
- **It never goes back, on every host.** `core/Clock` keeps the highest reading that `elapsed` gave
  on the real clock, in a `Js.Ref` of the module, and `elapsed` gives the higher of that and the
  host's reading. A host clock that goes back therefore holds `elapsed` at its highest reading
  until the host passes it again; a duration is never negative. The cell belongs to one JavaScript
  realm, as the host's clock does: a page, each Web Worker and each workerd isolate has its own.
- **On a virtual clock**, inside `Clock.run`, it is the virtual clock's own reading: the number
  that `Clock.now` gives, as a `Float`. It moves only with `adjust`, so it does not go back, and a
  fiber that sleeps on the clock reads the time it woke at.
- **Nothing is `foreign`**: `elapsed` is beni over `Js` and `Task.currentClock`, as `now` is. The
  host's `performance` object is not changed. The browser driver's virtual clock pins `Date.now`
  and not `performance.now` (`tests/corpus/README.md`), so on the driver a page that reads
  `elapsed` outside `Clock.run` reads the host's real clock; #1930 pins it.
- **Fixtures.** `run/VirtualClockElapsed`: the reading of `Clock.virtual 1500`, of a sleeper that
  wakes 40 ms later, and of the clock after an `adjust` of 250 ms, the last equal to `Clock.now`;
  two real readings in a row do not go back. `run/ClockElapsedNeverBack`: a test platform makes
  the host's `performance.now()` answer 5.5, 10.25, 7 and 12, and `elapsed` answers 5.5, 10.25,
  10.25 and 12.

*Amended 2026-11-24 (#2022; the owner's decision of 2026-11-05 on #1988: "specify per public API. A
typed failure for an unrepresentable deadline supplied from outside, and saturation only where it is
already promised").* **No arithmetic of a clock leaves the `Int` range.** `L` is 9007199254740991,
2⁵³ − 1: the last millisecond that an `Int` holds, and the longest `Duration`. Before this
amendment a virtual clock added with no bound: `Clock.virtual L`, then an `adjust` of 2 ms, read
9007199254740992, a number that is not an `Int`.

```elm
-- core/Clock.beni
pub type AdjustError
    = TooFar Duration                    -- how far the clock can still move
pub adjust : Virtual, Duration → Result AdjustError ⊤
```

- **`Duration` saturates, and this section now says so.** A count, a sum or a product past the
  longest duration is the longest duration, `L` ms. `core/Duration.beni` promises it and
  `run/DurationSaturates` pins it (#1992). This is the saturation that the decision calls
  "already promised". No other function here gets saturation.
- **The range of a reading.** `Clock.virtual t` takes each `Int`, a negative one included: a time
  before 1970 is a time. A virtual clock reads only whole numbers from −`L` to `L`, because
  `adjust` is the only operation that moves one.
- **`Clock.adjust v d` answers a `Result`.** The new reading is a deadline that the caller
  supplies. When the reading plus `d` is at most `L`, `adjust` moves the clock as this section
  says and answers `Ok ⊤`. When the sum is more than `L`, no `Int` holds the new reading. The
  answer is then `Err (TooFar left)`. `left` is `L` minus the reading: how far the clock can
  still move.
- **A failed `adjust` does not move the clock.** The reading and the sleepers stay as they were,
  and no sleeper wakes. The call settles first, as each `adjust` but `zero` does. It tests the
  reading after that settle, because a fiber that ran in the settle can move the clock.
  `adjust v left` then moves the clock to `L`, its last reading. An `adjust` of `zero` answers
  `Ok ⊤` on each clock, a clock that reads `L` included.
- **The test comes before the sum**, and the test stays in the range also. A reading at or below 0
  has room for each duration, because a duration is at most `L`. Above 0, the test is
  `d > L − reading`. For a negative reading, `L − reading` is itself past `L`, so the sign is
  tested first.
- **A call of `adjust` as a statement is refused** (`statement_not_unit`), because its value is a
  `Result`. A test whose times are far from `L` writes `_ = Clock.adjust v d`, as the example of
  this section does.
- **`Metadata.elapsed` and a log span's time** are differences of two readings. A difference can
  be more than `L`: a clock that began at −`L` can read 10. §17.8 and §17.11 give each its answer.
- **A wait whose wake time is past `L` never wakes.** *Added 2026-11-27 (#2022; Jayson's answer
  of 2026-11-25 to the dashboard question `clock-int-range-q1`: "It never wakes").* A sleeper's
  wake time is the reading plus the duration. That time is internal: no caller supplies it as a
  value, so the decision above did not settle it. When the sum is more than `L`, no `Int` holds
  the wake time, and the clock never reads it, because `adjust` refuses each move past `L`. The
  wait is then never due.
  - **`Task.sleep` does not fail, and its type does not change.** The fiber waits until it is
    cancelled, as a fiber that waits on a `Task.never` does. The cancel ends the wait and runs
    the fiber's cleanup. A program whose last fiber waits so can never wake (§17.10).
  - **The test comes before the sum.** It is the test of `adjust`: a reading at or below 0 has
    room for each duration, and above 0 the test is `d > L − reading`. The kernel computes no
    wake time past `L`, and it does not put such a wait in the list of sleepers.
  - **Each wait on a virtual clock is a `Task.sleep`**, so this holds for each of them: the timer
    of `Task.timeout` (§17.7), the delay that `Task.retry` and `Task.repeat` sleep (§17.8), and a
    platform's `Time.sleep`.
  - **What does not change.** A wait due at `L` wakes when the clock reads `L`. A wait of `zero`
    returns at once, also on a clock that reads `L`. The real clock has no such sum: its wait is
    a chain of host timers.
  - **What a program saw before.** Before the first part of this amendment (2026-11-24) the clock
    moved past `L`, and a sleeper due 1 ms after `L` woke at the reading 9007199254740992. Since
    that part, `adjust` refuses that move, so such a sleeper did not wake. The kernel still
    computed its wake time, with no bound, and kept it in the list of sleepers. This part states
    the answer and removes that sum. No `run/` program can see the difference between the two
    parts.
- **Fixtures.** `run/VirtualClockAdjustTooFar`: a clock at `L` − 5 refuses 6 ms with
  `TooFar (5 ms)` and still reads `L` − 5, a sleeper due at `L` − 3 did not wake, 5 ms then moves
  the clock to `L` and wakes it, each later `adjust` but `zero` is `TooFar zero`, and a clock at
  −`L` moves by `L` twice. `run/VirtualClockSleepPastEnd`: on a clock at `L` − 5, a sleep of 5 ms
  wakes at `L`; a sleep of 6 ms does not wake, `Task.poll` gives `Nothing`, and a cancel ends it
  and runs its release; a `timeout` of 6 ms around work that ends at `L` gives `Just` its value;
  a `repeat` with a delay of 6 ms runs its work one time; a sleep of `zero` at `L` returns.

### 17.7 Structured combinators (P3)

```elm
-- core/Task.beni
pub par : (⊤ → a), (⊤ → b) → a × b
pub par3 : (⊤ → a), (⊤ → b), (⊤ → c) → a × b × c
pub parOk : (⊤ → Result e a), (⊤ → Result e b) → Result e (a × b)
pub forEach : List a, Int, (a → b) → List b
pub forEachOk : List a, Int, (a → Result e b) → Result e (List b)
pub race : (⊤ → a), (⊤ → a) → a
pub raceAll : (⊤ → a), List (⊤ → a) → a
pub raceOk : List (⊤ → Result e a) → Result (List e) a
pub timeout : Duration, (⊤ → a) → Maybe a
```

All nine are beni over `scope`, `spawnIn`, `wait`, `cancel` and `Deferred` (report 43 §11 item 9).
**What they share:**

- **Children in a private scope.** Each branch, or each call of `forEach`'s function, runs in its
  own child fiber in a `Task.scope` the combinator opens, so §17.1 item 2 holds: the combinator
  returns, or is cancelled, only after every child it started has ended and run its cleanup — a
  loser, a sibling of the first `Err`, a timed-out body. The release a child's `bracket` runs is
  therefore always printed **before** the value the combinator returns (research 48's
  `run/RaceLosersCancelled`).
- **Children see the caller's slots** (§17.5): a `timeout` inside `Clock.run` times out on the
  virtual clock.
- **A child that ends `Cancelled` by itself** — it joined a cancelled fiber, or cancelled itself —
  is treated as `join` treats it (A2): the combinator cancels the other children, waits for them,
  and the calling fiber is cancelled. The exceptions are the races, below, where such a branch
  merely does not win.
- **How a combinator starts its children.** Each child is queued as `spawnIn` queues it, in
  argument or list order, so the first runs first. Effect forks its children with
  `startImmediately` (`effect.ts`'s `iterateConcurrentImpl` calls `forkUnsafe(parentFiber, eff,
  true, true)`), running each inline until it first suspends, and has a fast case for an item that
  is already a value (`effect.ts:4965-4975`); beni's thunks are never values, and a queued start
  costs one microtask drain for the whole batch, not a macrotask per child (decision 18). **P3's
  measurement decides**: if `par` of two thunks that never park, or `forEach` over 10 000 such
  items, is slower than Effect's `all`/`forEach` on the same work, the kernel gains a **core-private**
  immediate start for the combinators — never a public knob — specified then. *This replaces the
  plan's "forks no fiber": a child is a fiber whether or not it parks, because the protocol's
  `resume` is bound to the fiber current when the wait is registered (`Task.js`'s `suspend`), so
  work that may park needs a fiber of its own before it starts.*

**`par a b`, `par3 a b c`** — run the thunks concurrently; their values, in argument order. Effect:
`Effect.all` over a tuple with unbounded concurrency (`Effect.ts:492`).

**`parOk a b`** — as `par`, for thunks that answer a `Result`: the **first `Err` to arrive**
cancels the other branch, waits for its cleanup, and is the answer; `Ok` of both values otherwise.
Effect's `all` is fail-fast on the first failure in the same way and waits for the siblings
(report 23 case 3.2). It is the `Result`-aware half research 48 §0 finding 4 forces: beni's
failures are values, invisible to a combinator that does not look for them.

**`forEach xs bound f`** — calls `f` on every element, **at most `bound` calls in flight at once**,
started in list order, each as the one before it ends; the results in **list order**. The bound is
mandatory (§6.5's first obligation; `List.length xs` is how a program says "all at once"), and **a
bound below 1 is 1**: the guarantee the bound buys is a ceiling, and 1 is the nearest ceiling that
still runs the work (§17.1 item 4; Cats Effect's `require(n >= 1)` would be a crash). An empty list
is `[]` and starts nothing. Effect: `forEach` with `concurrency` (`Effect.ts:777`).
**`forEachOk xs bound f`** — as `forEach`, for a function that answers a `Result`: on the first
`Err`, no further element is started, the calls in flight are cancelled and awaited, and that `Err`
is the answer; `Ok` of every result, in list order, otherwise. `validate` and `partition` are
`forEach` and then `Result.combine`/`Result.partition` (P9).

**`race a b`, `raceAll first rest`** — run every branch concurrently; the **first to return** is the
answer, and every other branch is cancelled and awaited before it is returned (A10). A branch that
ends `Cancelled` by itself never wins; when every branch has, the calling fiber is cancelled.
`raceAll`'s first argument makes the list non-empty by construction. Effect calls this `raceFirst`
/ `raceAllFirst` (`Effect.ts:4904`, `:4807`): with no failure channel, "first to settle" and
"first to succeed" differ only through `Result`, which `raceOk` handles.

**`raceOk thunks`** — Effect's `race` (`Effect.ts:4847`, `effect.ts:1712`): the **first `Ok`** wins,
and the rest are cancelled and awaited; an `Err` does not end the race (report 23 case 3.5). When no
branch answers `Ok`, the answer is `Err` of every branch's error **in argument order** (report 23
row 31), a branch that ended `Cancelled` contributing none. When every branch ended `Cancelled`, the
calling fiber is cancelled. **An empty list is `Err []`** at once — the nearest meaning: no branch,
so no success and no error (§17.1 item 4).

**`timeout d work`** — runs `work` in a child; when it returns before `d` has passed on the caller's
clock, `Just` its value; otherwise the child is cancelled, its cleanup awaited, and the answer is
`Nothing` — **after** the cleanup, so `timeout 50` may take longer than 50 ms, and the doc comment
says so (A10; report 23 case 3.7 measured Effect's at 255 ms). `work` that is `uninterruptible` when
the time passes runs to its next suspension point first: a timeout is a request, not a guarantee
(report 23 case 3.10). **A `d` of `zero` answers `Nothing` without starting `work`**, on either
clock — the one reading that does not depend on how fast a timer fires. A child that ends
`Cancelled` by itself cancels the caller. Effect's `timeoutOption` (`Effect.ts:4604`); P2 chose the
`Maybe` (report 23 §0.2 row 6), and `Maybe.withDefault` is `timeoutOrElse`. HTTP's own per-request
`timeout` (`boundary.md` §9.8.12) stays: it answers `Error.Timeout`, this cancels the fiber, which
aborts the request through its canceller; `Http`'s doc says which to reach for.

*Amended 2026-11-27 (#2022).* **On a virtual clock, a `d` that ends past the clock's last reading
never passes.** The timer of `timeout` is a `Task.sleep d`, and a wait whose wake time is past
9007199254740991 never wakes (§17.6, amended the same day). So `timeout` then puts no limit on
`work`: when `work` returns, the answer is `Just` its value, and the timer is cancelled as each
timer is. `timeout` gets no typed failure and no new case. Fixture: `run/VirtualClockSleepPastEnd`.

**Fixtures** (report 23 rows 25–33 under these names, both builds): `run/ParBoth`,
`run/ParChildCancelled`, `run/ParOkFailCancelsSibling`, `run/ForEachOrder`, `run/ForEachBounded`
(peak concurrency, counted in a `Ref`, never above the bound), `run/ForEachBoundBelowOne`,
`run/ForEachOkFailFast`, `run/RaceLosersCancelled` (the loser's release logs before the winner's
value), `run/RaceAllCancelled`, `run/RaceOkOneSideFails`, `run/RaceOkAllFail`, `run/RaceOkEmpty`,
`run/TimeoutAwaitsCleanup` (on a virtual clock), `run/TimeoutUninterruptible`, `run/TimeoutZero`,
`run/ParentFinalizerOrder` (row 23: children first, A11); pages `browser/tea/TimeoutAroundRequest`
(a request to the faked slow service under `timeout` 500: after `advance 500`, `Nothing`, and
`timers` 0) and `browser/tea/RaceTwoServices`.

*Amended 2026-10-02, as P3 was built: the measurement asked for the immediate start.* With
children queued as `spawnIn` queues them, `bench/fiber`'s combinator group measured `forEach` over
10 000 items that answer at once at 904 ns an item against Effect's 84, `par` of two such thunks at
1 578 ns against 351, and `timeout` around one at 3 163 against 1 047. So, as this section foresaw,
**the combinators start each child at once, core-privately** (`begin` in `core/Task.beni`; no
program can ask for it): the child's work is called inside the combinator's call, with the child as
the current fiber, as Effect's `startImmediately`. Four consequences, all within the contract above:

- **A child that returns without suspending, and leaves no child of its own running, has simply
  ended**: it is never listed in a scope, queued or counted, and the fiber record it ran as is kept
  to run the next child (it is clean: masks and finalisers are symmetric over a call that returns).
  A child that suspends becomes a fiber of the combinator's scope like any other, its continuations
  on its stack, parked where it parked.
- **The combinator's scope is opened only when a child is still running** when its start returns,
  and closed — its fibers cancelled and awaited (§17.1 item 2) — when the combinator's body
  returns. Children that all end at once cost no scope.
- **"Children start queued … the first runs first" becomes "the first runs first, to its first
  suspension, before the second starts"** — the order Effect's own children have. Every fixture
  above prints the same lines either way. `timeout` starts its timer only when the work did not
  answer at once, so work on the fast path costs one fiber record and no host timer.
- **A defect in a child started at once** is the drain's, as any other: the throw goes on to the
  host; first the combinator's own fiber is made current again, so the guard takes it for the
  culprit, and the child is listed in the scope, set on the road to its end and queued, so the
  culprit's cleanup reaches it. Nothing is caught.

The combinators wait on the kernel's observers directly (`firstOf`), not on a `Deferred`: `Deferred`
is a module above `Task`, and the observers are what `Deferred` would have been built over.
Fixture names as built: `run/ForEachBounded` carries `ForEachBoundBelowOne`'s case, `run/RaceOk`
carries `RaceOkOneSideFails`, `RaceOkAllFail` and `RaceOkEmpty`, and `run/TimeoutAwaitsCleanup`
carries `TimeoutZero`.

*Amended 2026-10-26 (#1043): losers are cancelled from the winner's end.* As built above, a race
cancelled its losers only when its own fiber ran again, and that fiber's resumption was queued
behind every resumption already in the queue. A loser whose wait was answered on the winner's turn
therefore ran first, returned, and had its value thrown away. With a hand-off primitive that is a
leak: two `Semaphore.acquire` branches both handed a permit by one `release 2` kept two permits
taken for one winner, and the program could give back neither. Three rules replace the old timing.
They hold for `race`, `raceAll`, `raceOk`, `timeout`, `parOk` and `forEachOk`. The first rule
also holds for `par`, `par3` and `forEach` when a child is cancelled by itself. The second does not
apply to them: a child that cancels itself never ends at once. It is still unwinding when its start
returns, so the next child starts.

- **The losers are cancelled when the answer is decided, from the deciding child's end.** The
  combinator's observer runs inside that child's `complete`, before anything else on the scheduler's
  queue runs. It interrupts every other child there and then, so no other child has run since the
  deciding end. The answer is decided by a race's winner, `timeout`'s first child to end, or a
  fail-fast combinator's first `Err` or self-cancelled child. A child whose wait was answered on the
  same turn and has not yet run is interrupted while still parked on that wait. Its queued
  resumption is stale and is dropped, and the wait's canceller runs and sees the answer. The
  combinator still waits for every child to end and run its cleanup before it returns (A10, §17.1
  item 2).
- **No child starts once the answer is decided.** Children start at once and in order (the
  amendment above). When one ends at once with an outcome that decides the answer, the children
  after it are not started: a `race` whose first branch returns without waiting never starts the
  second. `parOk` does not start its second branch after an `Err` at once. `timeout` never starts
  its timer for work that answers at once, and `forEachOk` already stopped at an `Err` at once.
  Effect's `raceAllFirst` stops its start loop the same way (`if (done) break`).
- **At most one deciding child is `Done` when the answer is chosen, and it wins.** The scheduler runs
  one fiber at a time, and a child's end calls the observer synchronously. So the first deciding
  end is observed before any other child runs. While the combinator starts its children, only the
  child it started last can have ended, because an earlier one that ended deciding would have
  stopped the start. The winner is thus the first deciding child in time, and among children that
  ended at once, the first in input order. No other child is `Done` with a value the combinator
  would have to drop. Outcomes that do not decide the answer are kept as before: `raceOk`'s `Err`
  branches and the values `forEachOk` has already collected.

**Why this closes the leak.** A hand-off primitive hands its value to a parked wait. The value is
held by that wait until the waiter's fiber runs. If the waiter is interrupted first, the wait's
canceller sees the value and gives it back: `Semaphore`'s `leave` (§17.9) does this, and
`Queue.take` must do the same. Under the first rule, a loser is interrupted before it can run after
the winner. So a value handed to a losing combinator's own wait on the winner's turn always goes
back through the canceller. Under the second rule, no branch can take a value at once after the
winner has its value. Under the third, no value of a second `Done` branch is ever dropped.

**What the combinators cannot guarantee.**

- **A child inside an `uninterruptible` region runs on until it leaves the region.** Its interrupt
  is latched, as `timeout` already says. If it returns without suspending again, its value is
  dropped. The program chose not to be interrupted there.
- **A value that a grandchild has already returned is lost with a cancelled branch.** Take
  `race (λ⊤ → timeout d (λ⊤ → acquire s 1)) (λ⊤ → acquire s 1)`, with both waiters handed a
  permit on one turn. The inner waiter runs first, takes its permit and returns. That wakes the
  first branch's inner `timeout`, but the branch's own fiber has not run yet. Then the second
  branch returns and wins. The first branch is cancelled while its inner `timeout` holds the value,
  and the permit is lost. When the winner ends, the grandchild has already ended, so no rule a
  combinator applies at that moment can reach it.
  This is not a combinator defect. Once `acquire` (or `Queue.take`) returns, the permit or value
  belongs to the fiber that called it. If that fiber is cancelled before it gives it back, it is
  lost. A program that runs `acquire s 1`, then `Task.sleep`, and is cancelled during the sleep has
  exactly the same problem. This is the general cost of a manual API, accepted with
  `acquire`/`release` (§17.9), and Effect's bare `take` behaves the same. The remedy is the
  documented one: give the permits back in `Task.onExit`, or use `withPermits`, which does that for
  you.

Fixtures, each red before this amendment: `run/RaceLoserDoesNotRunAfterWinner`,
`run/RaceAcquireNoLeak` (handed on one turn, and at once), `run/TimeoutAcquireNoLeak` (on a virtual
clock, the timer and a `release` on one turn), `run/RaceAllStopsAtWinner` (three branches, and a
third never started), and `run/ParOkErrStopsSibling` (`parOk` on one turn and at once, and
`forEachOk`), `run/RaceOkStopsAtWinner`, and `run/ParSelfCancelStopsSibling` (the first rule for
`par`). Also `run/SemaphoreAcquireOnExit`, which pins the remedy for the nested case. It passes
before and after this amendment. The existing combinator fixtures print the same lines.

**The cancellers run on the combinator's fiber.** The first rule runs the losers' cancellers
inside the deciding child's end. By then that child has ended. They run with the combinator's own
parked fiber as the current fiber, as they would if the combinator cancelled them itself. So a
fiber that a canceller starts is a child of a live fiber, and that fiber waits for it (A10).
`run/RaceCancellerSpawns` covers `race`, `parOk` and `timeout`. A combinator's record of a child
that ended at once has no observers, and `unobserve` passes it by (#1047,
`run/ParEndedChildUnobserve`).

### 17.8 `Schedule`, `retry`, `repeat` (P4)

```elm
-- core/Schedule.beni
pub opaque type Schedule i                -- a closure: Metadata i → Step i
pub type Step i
    = Continue Duration (Schedule i)
    | Stop
pub type alias Metadata i =
    input : i
    attempt : Int
    elapsed : Duration
    random : Float

pub step : Schedule i, Metadata i → Step i
pub delays : Schedule i, List i → List Duration
pub fromStep : (Metadata i → Step i) → Schedule i

pub recurs : Int → Schedule i
pub spaced : Duration → Schedule i
pub fixed : Duration → Schedule i
pub exponential : Duration, Float → Schedule i
pub fibonacci : Duration → Schedule i
pub forever : Schedule i
pub during : Duration → Schedule i
pub jittered : Schedule i → Schedule i
pub upTo : Schedule i, Duration → Schedule i
pub while : Schedule i, (Metadata i → Bool) → Schedule i
pub max : Schedule i, Schedule i → Schedule i
pub min : Schedule i, Schedule i → Schedule i
pub concat : Schedule i, Schedule i → Schedule i
pub modifyDelay : Schedule i, (Metadata i, Duration → Duration) → Schedule i

-- core/Task.beni
pub retry : Schedule e, (⊤ → Result e a) → Result e a
pub repeat : Schedule a, (⊤ → a) → a
```

**The representation** (decision 7, A4's sub-question). A schedule is a function from one step's
**metadata** to a `Step`: `Stop`, or `Continue` with the delay before the next run and **the
schedule to use for the step after it**. The next schedule carries whatever state the schedule
needs — a counter, the last two Fibonacci delays, the start of a window — in its closure, so
schedules of different state compose without an existential type, and every value is immutable.
Effect's v4 `Schedule` is a step function plus one metadata record (`Schedule.ts:53`, `fromStep`
`:250`, `toStep` `:344`, `InputMetadata` at `Schedule.ts:63-70`); beni keeps its metadata's
`input`, `attempt` and `elapsed`, adds the **random draw** so that a step is a pure function, and
drops the schedule's `Output`, which nothing here reads (`delays` is what a test of a schedule
reads instead).

- **`attempt`** counts from 1: the step after the first run is attempt 1. **`elapsed`** is the time
  from the start of the first run to now, on the running fiber's clock. **`random`** is one draw in
  [0, 1), made by the runner for every step whether or not the schedule reads it.
- **`step s m`** applies a schedule. **`delays s inputs`** runs one purely — each input in turn, as
  if each run took no time (`elapsed` is the sum of the delays so far) and every draw were 0.5 —
  and returns the delays until it stops or the inputs run out. So a schedule is tested with no clock
  at all, and jitter with chosen draws through `step`. `fromStep` writes a schedule of one's own.

**The constructors and combinators** are v4's, by name and by meaning:

| beni | Effect v4 | Delay, and when it stops |
|---|---|---|
| `recurs n` | `recurs` (`Schedule.ts:1169`) | zero; stops after `n` steps (`attempt ≤ n`), so `retry (recurs 2)` runs at most three times; `n < 1` stops at once |
| `spaced d` | `spaced` (`:1198`) | `d` after each run; never stops |
| `fixed d` | `fixed` (`:933`) | to the next multiple of `d` from the first start; a run longer than `d` is followed at once, and missed intervals are not replayed (its doc at `:907-908`) |
| `exponential base factor` | `exponential` (`:850`) | `base × factor^(attempt − 1)`: 100, 200, 400 ms for `exponential (millis 100) 2.0`. Effect's `factor` defaults to 2; beni has no defaults, so it is written |
| `fibonacci one` | `fibonacci` (`:882`) | `one`, `2 × one`, `3 × one`, `5 × one`, … — Effect's sequence exactly (its first step returns `0 + one`) |
| `forever` | `forever` (`:1460`, `spaced(zero)`) | zero; never stops |
| `during d` | `during` (`:750`) | zero; stops once `elapsed > d` |
| `jittered s` | `jittered` (`:1093`) | `s`'s delay × a factor in [0.8, 1.2): `delay × (0.8 × (1 − random) + 1.2 × random)`, Effect's formula (`:1097-1099`) |
| `upTo s d` | `upTo` with `duration` (`:1294`) | `s`'s, while `elapsed ≤ d`. Effect's `times` option is `max s (recurs n)` |
| `while s p` | `while` (`:1323`) | `s`'s, while `p` holds of the step's metadata — `while (exponential …) λm → isTransient m.input` |
| `max a b` | `max` (`:618`) | continues while **both** continue; the **longer** delay |
| `min a b` | `min` (`:783`) | continues while **either** continues; the **shorter** delay of those that do |
| `concat a b` | `concat` (`:500`) | `a` until it stops, then `b` with its own attempts from 1 |
| `modifyDelay s f` | `modifyDelay` (`:1043`) | `f` of the metadata and `s`'s delay |

Effect takes a non-empty array in `max`/`min`; two arguments and nesting say the same. `concat` is
v4's name; `andThen` (research 48 §3) would read as Elm's bind. `cron`, `windowed`, `tap` and the
outputs wait for a use. A module may declare `max`, `min` and `while` beside the prelude's: checked
on this tree, the module's own declaration is what an unqualified name means inside it (so
`Schedule.beni` writes `Basics.max`), and `Schedule.max` is unambiguous outside.

**`retry schedule work`** — runs `work` in the calling fiber; an `Ok` is the answer at once. On an
`Err e`, it steps the schedule with `input = e`: `Continue d next` sleeps `d` on the fiber's clock
and runs `work` again with `next`; `Stop` makes that last `Err` the answer. Effect's `retry`
(`Effect.ts:4090`) retries on a failure and never on a defect or an interrupt (report 23 case 5.2);
beni's is the same by construction — a defect ends the program, and a cancelled `work` never
returns, so it is never retried. `retryOrElse` is a `case` on the answer. **`repeat schedule work`**
— runs `work`, steps the schedule with the value as `input`, sleeps and runs again while it
continues; the last value is the answer (`Effect.ts:7656`; `repeat (recurs 2)` runs three times, as
Effect's doc example at `Schedule.ts:43-47` prints `[1, 2, 3]`).

**The draw.** `retry` and `repeat` draw `random` from the fiber's seed slot (§17.5) when it holds a
seed — stepping core's `Random.Pcg` and storing the next seed back in the slot — and from the
host's `Math.random()` when it does not. A draw that is not a test's concern needs no seed; a test
that prints jittered times sets one (P9's `Random.withSeed`) or tests the schedule with `step`.

**Fixtures.** `run/ScheduleDelays` (pure: `delays` of every row of the table above, `jittered` and
`modifyDelay` through `step` with fixed draws — no clock at all); `run/RetryBackoff` (row 34, on a
virtual clock: attempts at 0, 100, 300, 700 ms, then `Ok`); `run/RetryRecursCount` (`recurs 2`:
three runs, then the last `Err`); `run/RetryNotOnCancel` (row 35: a cancelled attempt is not
retried, and the caller is cancelled); `run/RepeatWhile`; page `browser/tea/RetryRequest` (a faked
service failing twice; `advance` through the backoff).

*Amended 2026-11-24 (#2022; the owner's decision of 2026-11-05 on #1988: saturation only where it
is already promised).* **A schedule's times are `Duration`s, and `Duration` promises saturation**
(§17.6, amended the same day). So a schedule and its runner compute each time with `Duration`'s
own operations, and no step leaves the `Int` range. `L` is 9007199254740991, the longest duration
in milliseconds.

- **`fixed`.** Its state is three durations: the interval, the `elapsed` of its first step
  (`start`), and the time when the run it last asked for was due (`lastRun`). `lastRun` is a
  `Duration.sum`, so it is at most `L`.
- **`fixed`'s test "more than one interval behind"** is `elapsed − lastRun > interval`. That is a
  difference of two durations, which is in range. It was `elapsed > lastRun + interval`, a sum
  with no bound. For each `lastRun` that fits, the two tests agree. A `lastRun` that saturated is
  a time that no `elapsed` passes, and both tests say no.
- **`fixed`'s delay** is the time to the next multiple of the interval from `start`. When
  `elapsed` is before `start`, that delay is the interval plus the remainder, which is more than
  one interval. A step can see an earlier `elapsed`: `Schedule.step` takes metadata that a program
  writes, and the real clock can go back. That sum is a `Duration.sum` also, so a delay past `L`
  is `L`. Before this amendment, `fixed (millis L)` stepped at 5 ms and then at 0 ms answered a
  delay of 9007199254740996 ms, a `Duration` longer than the longest.
- **`Metadata.elapsed`**, which `retry` and `repeat` make, is the time from the reading at the
  start of the first run to the reading now, on the running fiber's clock. It is `zero` when the
  reading now is not later, as before (`Duration.millis` of a negative count). It is the longest
  duration when the difference is more than `L`. A virtual clock that began at −`L` and reads 10
  ran for more than `L` milliseconds. The runner tests before it subtracts. A start at or above 0
  leaves a difference that fits. For a start below 0 the test is `now > L + start`.
- **The delay that a runner sleeps** *(added 2026-11-27)* is a `Task.sleep` on the running
  fiber's clock. On a virtual clock, a delay that ends past `L` is a wait that never wakes
  (§17.6). `retry` and `repeat` then do not run `work` again, and they end only when their fiber
  is cancelled. `run/VirtualClockSleepPastEnd` pins it for `repeat`: with a delay of 6 ms on a
  clock at `L` − 5, the work runs one time.
- **Nothing else in `Schedule` adds times with no bound.** `delays` sums with `Duration.sum`,
  `fibonacci` also, `exponential` and `jittered` go through `Duration.times`, and `concat`'s
  shift subtracts one duration from another.
- **Fixtures.** `run/ScheduleFixedLongest` (pure, through `step`: the delay above is `L`; an
  interval of 100 ms with `start` 50 and `elapsed` 20 still waits 130 ms; a schedule whose
  `lastRun` saturated is not behind). `run/RepeatElapsedLongest` (on a virtual clock that begins
  at −`L`: a schedule that prints `elapsed` sees `L` at the reading 0 and `L` again at 10, where
  it saw 9007199254741000).

### 17.9 `Semaphore`, `Queue`, `Latch` (P5)

```elm
-- core/Semaphore.beni
pub opaque type Semaphore
pub make : Int → Semaphore                                   -- impure
pub withPermits : Semaphore, Int, (⊤ → a) → a
pub withPermit : Semaphore, (⊤ → a) → a
pub tryWithPermits : Semaphore, Int, (⊤ → a) → Maybe a
pub available : Semaphore → Int                              -- impure
pub resize : Semaphore, Int → ⊤                             -- impure

-- core/Queue.beni
pub opaque type Queue a
pub bounded : Int → Queue a                                  -- impure, and the three below
pub dropping : Int → Queue a
pub sliding : Int → Queue a
pub unbounded : ⊤ → Queue a
pub offer : Queue a, a → Bool
pub offerAll : Queue a, List a → List a
pub take : Queue a → Maybe a
pub takeAll : Queue a → List a
pub takeN : Queue a, Int → List a
pub poll : Queue a → Maybe a                                 -- impure
pub size : Queue a → Int                                     -- impure
pub end : Queue a → ⊤                                       -- impure

-- core/Latch.beni
pub opaque type Latch
pub make : Bool → Latch                                      -- impure: open or closed
pub open : Latch → ⊤                                        -- impure
pub close : Latch → ⊤                                       -- impure
pub release : Latch → ⊤                                     -- impure
pub wait : Latch → ⊤
pub isOpen : Latch → Bool                                    -- impure
```

Each module is beni over `Ref`, `Task.callback`, `Task.resume` and (for `withPermits`)
`uninterruptibleMask`; each keeps its waiters in a list from which the canceller removes a cancelled
one (§17.1 item 1).

**`Semaphore`** — a count of permits. **`withPermits s n work`** waits until `n` permits can be
taken, takes them, runs `work`, and gives them back when `work` ends, returned or cancelled. The
wait is interruptible and the give-back is guaranteed — Effect's shape exactly
(`Semaphore.ts:287-300`: `uninterruptibleMask`, `restore(wait)`, `onExit` release), written with
§17.3's mask. **FIFO** (decision 8): requests are served in the order they began to wait, and a
request waits while any earlier one still waits, even if there are permits enough for it — so a
request for many is never starved by a stream of requests for few. Effect serves whatever fits,
scanning in registration order, and says a smaller later request may overtake a larger earlier one
(`Semaphore.ts:121-127`); beni takes the fairness for a little throughput under mixed sizes. Two
consequences of FIFO the implementation owes: when the waiter at the head is cancelled, the next
ones are re-examined at once, since the head may have been all that held them; and **a request for
more permits than the semaphore has** would block the whole queue forever, so it is served when
**every** permit is free and takes them all (the nearest meaning, §17.1 item 4 — Effect's would
wait for a `resize`). A request for `n ≤ 0` takes nothing and does not wait. `withPermit` is
`withPermits s 1`. **`tryWithPermits s n work`** runs `work` with the permits only if it can take
them now **without passing anyone who waits**, else answers `Nothing` and runs nothing
(`withPermitsIfAvailable`, `Semaphore.ts:461`, which does not have FIFO to respect). **`resize s
n`** sets the number of permits (a negative `n` is 0), keeping those taken; waiters that now fit are
served, in order (`Semaphore.ts:270`). **`available s`** is the free count. ~~No bare `take` or
`release`: Effect documents them as not interruption-safe, and a permit leaked by a cancellation is
the guarantee this module exists for (report 22 §8).~~ *Withdrawn 2026-10-26: the manual pair is
offered, and Effect documents no such thing — the amendment at the end of this section.*

**`Queue`** — values passed between fibers, first in, first out. **`bounded n`** parks an offer while
the queue holds `n`; **`dropping n`** refuses the new value when full (`offer` answers `False`);
**`sliding n`** drops the oldest to make room; **`unbounded ()`** never fills (`Queue.ts:501`,
`:574`, `:538`, `:612`). A capacity below 1 is 1. **`offer q v`** answers `True` when `v` was
accepted, `False` when a dropping queue dropped it or the queue has ended (`Queue.ts:646`); parked
offers are served in order. **`offerAll q vs`** offers each in turn and answers those **not**
accepted, in order (`Queue.ts:763`). **`take q`** answers the oldest value, parking while the queue
is empty; **`Nothing` once the queue has ended and is empty**, so a consumer's loop ends with `?`
(decision 9). Effect fails a `take` from an ended queue with `Cause.Done` (`Queue.ts:1426`, its
example at `:1415`); beni has no failure channel, and `Maybe` is that `Done`. **`takeAll q`**
parks while empty, then answers every value held — `[]` only once ended and empty
(`Queue.ts:1244`). **`takeN q n`** parks until `n` values are held, or the queue ends, and answers
up to `n` (`Queue.ts:1331`). **`poll q`** answers the oldest value or `Nothing` without waiting
(`:1465`); **`size q`** the count held (`:1736`). **`end q`** ends the queue (`Queue.ts:1005`): later
offers answer `False`, values already held are still taken, takers parked on an empty queue are
answered `Nothing`, and parked offerers are answered `False`, their values not accepted. A second
`end` does nothing. There is no `shutdown` and no `interrupt`: a waiter that should stop is
cancelled, which its scope does (research 48 §5 item 9).

**`Latch`** — a gate fibers wait at (`Latch.ts`). **`wait l`** returns at once when `l` is open and
otherwise parks until it is opened or released (`Latch.ts:87`). **`open`** opens it and wakes every
waiter, in order; later waits pass (`:216`). **`close`** closes it; later waits park (`:312`).
**`release`** wakes every current waiter **without** opening it — a one-shot pulse; later waits
still park (`:260`). **`isOpen`** says which (`:382`). Effect's `open`/`close`/`release` answer
whether they changed anything; nothing here has needed it, and an `impure` `()` is never dropped.
`whenOpen` is `wait` and then the work.

**Fixtures** (report 23 rows 36–38 and the obligations above): `run/QueueTakerCancelled`,
`run/QueueBoundedBackpressure`, `run/QueueEndDrains` (takers see every value, then `Nothing`),
`run/QueueEndWakesOfferers`, `run/QueueSlidingDropping`, `run/QueueTakeAllTakeN`,
`run/SemaphorePermitsNotLeaked` (a holder cancelled inside `withPermits` gives its permit back),
`run/SemaphoreFifo` (a request for 3 is not overtaken by later requests for 1),
`run/SemaphoreHeadCancelled` (cancelling the head lets the requests behind it through),
`run/SemaphoreOversizeRequest`, `run/SemaphoreTryDoesNotJump`, `run/LatchRelease`,
`run/LatchOpenClose`; and the retained-bytes check of research 48 §2.10 (*Leak freedom*) in
`bench/fiber`: 100 000 cancelled waits on each primitive leave the heap where it started.

*Amended 2026-10-26 (#1039; the owner, Cesar):* **`Semaphore` offers a manual `acquire` and
`release`**, and the reading of Effect above is corrected. Five points:

```elm
-- core/Semaphore.beni — additions
pub acquire : Semaphore, Int → ⊤
pub release : Semaphore, Int → ⊤                            -- impure
```

1. **Manual `acquire` and `release` are offered.** The refusal above failed `CLAUDE.md` rule 7:
   `Ref`, `Deferred` and `Task.callback` are public (§17.3, §17.4), so any program could already
   write its own manual semaphore, and withholding the pair kept no guarantee — it only sent users
   to a worse one of their own. A permit held across fibers is a real use: one taken when a ball
   enters a machine and given back when it leaves, in another fiber. `withPermits` stays the
   default and is documented first, and the documentation says plainly that a permit `acquire`d
   and never `release`d is lost.
2. **`acquire s n` joins the same FIFO queue as `withPermits`**, under every rule above — FIFO, the
   head re-examination, the oversize request, `n ≤ 0` — and its wait can be cancelled like any
   other, leaving nothing behind (§17.1 item 1). It returns once the permits are the caller's.
3. **A waiter handed its permits but cancelled before it runs gives them back, and the queue is
   examined again.** FIFO hands the permits directly to the head — they are counted as taken when
   it is queued to go on, not when it runs — so a cancellation in between would otherwise lose
   them. The kernel already reaches that moment: a fiber resumed but not yet run is still parked,
   so `halt` drops the queued value and calls the wait's canceller (§17.3, `resume`), and the
   canceller, seeing the hand-off, gives the permits back. Effect has no such duty: its waiters
   race and each re-checks the count when it runs (`Semaphore.ts:207-223`).
4. **`release s n` of more than are taken stops at zero taken.** Effect's `taken` goes negative
   (`Semaphore.ts:257-268`), and every later request then fits. The documentation says that this
   catches only the case where nothing is held: a `release` that gives back permits another holder
   took cannot be told from a correct one. A `release` of `n ≤ 0` does nothing.
5. **The citation of Effect above was wrong.** Effect does not document its manual operations as
   not interruption-safe. It ships `take`, `takeIfAvailable`, `release` and `releaseAll`
   (`Semaphore.ts:494-574`), and its one warning is that "manual `take` / `release` usage must
   keep permit counts balanced" (`:541-545`). The sentence "No bare `take` or `release` …" above is
   withdrawn; research 48's `Semaphore` row is corrected with it.

Four points the text above left open, settled as built. **The oversize request** (decided on review of #1039) is served
only when nothing is taken and at least one permit exists, and it counts **`n`** as taken, not
`permits`: so the `release s n` of a manual holder, and `withPermits`'s give-back, balance
exactly, and a later `resize` sees the true holdings — with 5 counted on a semaphore of 2,
`resize s 10` leaves 5 free, not 8. "Takes them all" above is read that way: while it holds, none
is free. On a semaphore resized to 0 every request waits, as a closed one should, rather than
passing because nothing is taken. **`available s`** is never negative: after a `resize` below
the count taken it is 0 until enough are given back. **`make n`** with a negative `n` makes a
semaphore of 0 permits, as `resize` does. **`tryWithPermits s n`** with `n ≤ 0` runs `work` and
answers `Just`, as `withPermits` takes nothing and does not wait.

**Fixtures** (added): `run/SemaphoreAcquireRelease` (permits taken in one fiber and given back in
another), `run/SemaphoreHandoffCancelled` (point 3), `run/SemaphoreReleaseUnmatched` (point 4),
`run/SemaphoreResize` (waiters served in order as `resize` makes room; the permits taken kept),
`run/SemaphoreAcquireCancelled` (a cancelled `acquire` leaves the queue and the count as they were),
`run/SemaphoreNoPermits` (`n ≤ 0`, a negative `make` and `resize`, and a zero-permit semaphore),
`run/SemaphoreOversizeThenResize` (an oversize holder counts `n`, so a `resize` and its `release`
leave the true free count), `run/SemaphoreTryNegativeSize` (a try on a semaphore made or resized
below 0 answers `Nothing`), `run/SemaphoreMiddleCancelled` (a waiter cancelled in the middle of
the queue leaves it, and those on either side are served in order), `run/SemaphoreTryCancelled`
(a holder cancelled inside `tryWithPermits` gives its permits back) and
`run/SemaphoreHandoffStoppedScheduler` (point 3 under a scheduler's stop: §17.9 point 7's
amendment of 2026-11-05).

*Amended 2026-10-26 (#1040): `Queue` and `Latch` as built.* Both modules are beni over
`Task.callback` and `Task.resume`, with no `foreign`. A queue keeps its takers and its parked
offers in doubly linked lists, as `Semaphore` keeps its waiters: a cancelled waiter unlinks itself
in O(1), so cancelling n waiters costs O(n) (§17.1 item 1). A JavaScript `Set` would keep the
order, but reading its first element after many deletions at the front walks every deleted slot,
which is O(n²) for n cancels. A `Latch` keeps its waiters in a `Set`, because it never reads the
first one: `open` and `release` iterate the whole set once. A parked offer keeps its values, as
Effect's `OfferEntry` does (`Queue.ts:375`).
The text above left eight points open. They are settled as follows.

1. **Takers are served first come, first served, by a hand-off.** A value goes straight to the
   taker that has waited longest. It leaves the queue when the taker is queued to go on, not when
   the taker runs. A take, a `takeAll`, a `takeN` or a `poll` never passes a fiber that waits to
   take. While one waits, a new take waits behind it and `poll` answers `Nothing`, even when
   values are held. That happens only behind a `takeN` that waits for more values than are held.
   This is `Semaphore`'s FIFO (decision 8). Effect wakes its takers and lets each one re-check
   the queue when it runs (`releaseTakers`, `Queue.ts:1917`), so a take that comes later can get
   the value first.
2. **A taker handed values but cancelled before it runs gives them back to the front of the
   queue**, in their order, and the queue is served again. So when another taker waits, the
   values go straight to it. Otherwise the next take gets them before any value offered later.
   It is `Semaphore`'s point 3, and the kernel reaches that moment the same way. A fiber resumed
   but not yet run is still parked, so `halt` drops the queued value and calls the canceller, and
   the canceller sees the hand-off. This is what keeps `Task.timeout` and `Task.race` around a
   `take` from losing a value in the direct shape (§17.7, amended 2026-10-26). The give-back can
   leave a queue holding more than its capacity for a moment, when parked offers were moved in
   after the hand-off. No value is dropped to prevent that. Later offers wait, or are refused or
   slide, until takes bring the queue below its capacity again.
3. **An offer that was accepted stays accepted.** A parked offer's value is moved into the queue
   when room is made, and the offer is then resumed with `True`. If its fiber is cancelled before
   it runs, the value stays in the queue, once. The fiber never sees the `True`. An offer
   cancelled while it still waits is taken out of line, and its value never enters the queue. A
   parked `offerAll` cancelled after some of its values were accepted keeps those in the queue.
   The rest never enter.
4. **A parked `offerAll` keeps its place in line for all its values.** It moves in as many values
   as fit, then waits with the rest as one entry, which is Effect's `Array` entry. Its answer is
   `[]` once all are accepted, or the values not yet accepted when the queue ends. On `dropping`
   it answers the values refused. On `sliding` it answers `[]`. On every kind, when the queue
   is full and a taker waits, the taker is served before the next value is moved in, dropped or
   refused, so no value is lost or refused while a taker waits for it (point 1).
5. **`takeN q n` with `n ≤ 0` answers `[]` at once**, on any queue, ended or not. **A `takeN` for
   more than a bounded, dropping or sliding queue can hold waits until the queue is full**, then
   takes what it holds. Waiting for `n` there would wait for ever, and Effect caps its minimum the
   same way (`Math.min(min, self.capacity || 1)`, `Queue.ts:1955`). The nearest meaning, §17.1
   item 4.
6. **A `sliding` offer drops the oldest values until the new one fits.** So a sliding queue left
   above its capacity by a give-back (point 2) is back at its capacity after the next offer.
7. **After `end`**, `take`, `takeAll` and `takeN` answer at once with what is held: `Nothing` or
   `[]` once it is empty. The takers parked at the `end` are served in order with what is held:
   a parked `takeN` gets the values it waited for, up to `n`, and the takers after it get the
   rest, then `Nothing` or `[]`. `poll` and `size` work as before.
   **Points 2 and 7 meet when a hand-off is outstanding at the `end`.** A value handed to a taker
   that has not yet run may still come back, if that taker is cancelled. So the queue counts the
   hand-offs that have neither run nor given their values back. While that count is above 0, an
   ended queue does not answer `Nothing` or `[]`: a take that would get that waits, and so does a
   parked taker. When the count drops to 0 — the handed taker runs, or gives its values back — the
   waiting takers are served, in order, with what is held then. So a value given back after the
   `end` goes to the next taker, and no taker sees the end while a value can still return.
   *Amended 2026-11-05 (#1051). This withdraws the text of 2026-10-26, which said that a taker
   on a stopped scheduler, parked where the stop cannot interrupt it, loses the values handed to
   it. The text was written from the code with no fixture. A fixture shows that this does not
   happen:* **a scheduler's stop never loses a hand-off.**
   - The stop cancels every taker that it can interrupt, and so runs each canceller (point 2).
   - At the deadline, a taker parked inside a finaliser has its wait cancelled, and its canceller
     runs too (`boundary.md` §9.8.14 (f)). So the values go to the next taker.
   - The deadline does not cut a taker in an `uninterruptible` region, or in a `bracket` release
     that runs after its use returned. That taker keeps its scheduler from stopping for good,
     because a scheduler stops for good only when every fiber of it has ended (§17.5's
     amendment). Its scheduler's queue still drains while the scheduler tears down. So a
     hand-off from another scheduler resumes the taker through that queue, and the taker runs
     with the values. The stop's `done` waits for it, as for any uninterruptible region
     (`boundary.md` §9.8.14 (a)).
   - A release that waits inside `withScheduler` of another scheduler is not cut by the
     deadline of its own scheduler (#2093). The stop then waits for that release too, but no
     value is lost.

   So no parked taker reaches §17.5's dead end. Only a fiber that the scheduler does not count,
   such as one started after the scheduler stopped for good, is resumed through it. And even
   there, a fiber that is masked or unwinding goes on with its value. `Semaphore`'s hand-off is
   the same, for permits. `run/QueueHandoffStoppedScheduler` and
   `run/SemaphoreHandoffStoppedScheduler` pin each case.
8. **`Latch`'s waiters are released in the order they began to wait.** A waiter cancelled while
   it waits is taken off the list. `open` and `release` take the whole list at once and start a
   new one. So a fiber that begins to wait at a latch closed again in the same turn waits for the
   next `open` or `release`.

Fixtures, besides the eight the text above lists: `run/QueueHandoffCancelled` (point 2),
`run/QueueOfferAcceptedCancelled` (point 3), `run/QueueTakeNoJump` (point 1),
`run/QueueTakeUnderTimeout` (point 2, under `timeout` on a virtual clock and under `race`),
`run/QueueEndAfterHandoffCancelled` (points 2 and 7 together), `run/CancelManyWaitersQueue`
(400 000 takers cancelled at once) and `run/QueueHandoffStoppedScheduler` (point 7's amendment of
2026-11-05).
`run/QueueTakeAllTakeN` carries point 5, and `run/QueueEndWakesOfferers` carries point 4's
`end`. The retained-heap check of `bench/fiber` that the text above names is not part of this
work (the owner, 2026-10-26, #1040).

### 17.10 A program that can never wake (decision 16; A8, Node)

A8 decided "never a silent exit 0". Today an `Io.run` program whose fiber parks on something
nothing will ever answer — a `Task.never`, a `Deferred` no one completes, a virtual clock no one
adjusts, a `Resume` a registration kept and dropped — lets Node's event loop empty and **exits 0
with no output** (research 48 §0 finding 3, verified). The `node` platform's rule:

- **`Io.run` sets the exit code to 1 when it starts the fiber**, and the fiber's end sets it as
  now: the program's code when it ends `Done`, 130 when it ends `Cancelled`. A process that leaves
  by any route the platform did not foresee therefore leaves 1, never 0.
- **When Node's event loop is about to empty** (`process`'s `beforeExit` event, which fires only
  when no timer, socket or other handle can run anything again) **while `Io.run`'s fiber has not
  ended**, the platform writes to standard error

  ```
  beni: the program cannot go on: every fiber is waiting for something that can never happen.
  ```

  followed, in a development build once P6 has landed, by each waiting fiber's logical trace (its
  pending continuations and spawn sites, through the source maps), and the process exits **1**. It
  schedules nothing — work queued in `beforeExit` would make Node run the loop again — and runs no
  finaliser: the program has not failed in a way cleanup can repair, and §9.8.14 (k) already gives
  Node's defects the same ending. Effect keeps the process alive instead, waiting forever (research
  22 D9's reference-counted keep-alive); a program that provably cannot wake should end, loudly.
- **When `Io.run`'s fiber ends, the program ends** — Effect's `runMain` and Go's `main` alike. Its
  output and exit code are written as now, and then `Task.shutdown` (`boundary.md` §9.8.14) stops
  every fiber still running — a `spawnDetached` fiber, a root another library started — with its
  cleanup run under the teardown's deadline, so a detached fiber holding a timer does not keep the
  process alive after the program has answered. The deadline is the `browser` platform's, 1 000 ms.
  A program with no such fiber (every program on `master` today) sees no change.
- **A browser page is not affected**: a page is alive while it is open, and a fiber parked forever
  in it is the page's business, not a program that has ended. The report is Node's.

**Fixtures.** `run/MainParkedForever` (`.crash`: research 48 §6's program, `Task.callback` keeping
its `Resume`; **red today** — it exits 0 with no output); `run/MainParkedOnNever`,
`run/MainParkedOnDeferred` (`.crash`); `run/VirtualClockNeverAdjusted` (§17.6); and
`run/SpawnDetachedEndsWithMain` (a detached fiber sleeping 100 seconds is cancelled when `Io.run`'s
fiber ends, its release prints, and the process exits with the program's code at once).

### 17.11 `Log` and `Trace` (P7, P8)

```elm
-- core/Log.beni (replaces platforms/browser/Log.beni, whose three functions keep their signatures)
pub type Level
    = Trace
    | Debug
    | Info
    | Warn
    | Error
pub trace : String → ⊤                  -- impure, as are debug, info, warn, error and log
pub debug : String → ⊤
pub info : String → ⊤
pub warn : String → ⊤
pub error : String → ⊤
pub log : Level, String → ⊤
pub annotate : String, String, (⊤ → a) → a
pub span : String, (⊤ → a) → a
pub minimum : Level, (⊤ → a) → a
pub type alias Entry =
    level : Level
    message : String
    annotations : List (String × String)     -- outermost first
    spans : List (String × Int)              -- label, milliseconds since it began
    time : Int                               -- epoch milliseconds, from the fiber's clock
pub withSink : sync (Entry → ⊤), (⊤ → a) → a
pub setSink : sync (Entry → ⊤) → ⊤     -- impure; for a platform
pub setMinimum : Level → ⊤             -- impure; program-wide (added 2026-10-21, below)
pub logfmt : Entry → String

-- core/Trace.beni
pub type alias Span =
    id : Int
    parent : Maybe Int
    name : String
    start : Int
    end : Int
    annotations : List (String × String)
    exit : Exit ⊤
pub span : String, (⊤ → a) → a
pub annotate : String, String → ⊤       -- impure
pub withExporter : sync (Span → ⊤), (⊤ → a) → a
pub toLog : Span → ⊤                    -- impure: an exporter that logs the span at Debug
```

**Levels.** Five, ordered `Trace < Debug < Info < Warn < Error` by the derived `compare` (constructor
order). Effect has `Fatal` too (`LogLevel.ts:67`); a defect ends a beni program, so a level that
says "about to end" says nothing a defect report does not. The constructors live beside the
`Debug` module and a `Trace` module without ambiguity — checked on this tree: a constructor and a
module are different names. `debug` is a release-safe level, unlike `Debug.log`, which `--release`
refuses; the two are different tools.

**A call** builds an `Entry` — its level, the message, the fiber's annotations (outermost first,
an inner `annotate` of the same key replacing the outer), its log spans as `label` and the
milliseconds since that span began, and the time, all read from the calling fiber's slots (§17.5)
and clock — and hands it to the sink, **unless its level is below the fiber's minimum**, in which
case it builds nothing and costs one comparison. The default minimum is `Info`, Effect's
(`internal/references.ts:58`). `annotate key value work`, `span label work` and `minimum level
work` change the log context for `work` and every fiber it starts (§17.5) — Effect's `annotateLogs`
(`Effect.ts:14001`), `withLogSpan` (`:14114`) and `MinimumLogLevel` (`References.ts:349`). Every
call is `impure`, so `--release` never drops one, and an unused `Log` costs nothing.

**Sinks.** The sink is the platform's (decision 14):

- **The default**, core's own, is the `console` method for the level — `console.debug` for `Trace`
  and `Debug`, then `console.info`, `console.warn`, `console.error` — given the message with each
  span appended as ` label=Nms` (Effect's span text, `effect.ts:6539`), and the annotations as a
  second argument, an object of strings, when there are any. With no span and no annotation it is
  exactly today's `Log.info`'s call, so every page that logs prints what it printed. It is what a
  browser program uses.
- **`Log.setSink f`** replaces the default for the whole program; the last call wins, as
  `Task.onDefect`'s does. A platform calls it. **The `node` platform's `Io.run` installs a sink
  that writes one `logfmt` line per entry to standard error** — Effect's `formatLogFmt`
  (`Logger.ts:559`), the quoting `JSON.stringify`'s: `timestamp=<ISO 8601> level=INFO
  message="saving" user=7 save=12ms`. Standard error keeps a program's own output on standard
  output clean, which is the convention every Unix tool keeps and Effect's `LogToStderr` reference
  offers (`Logger.ts:166-176`). A Node program that never calls `Io.run` logs through the default.
- **`Log.withSink f work`** sends `work`'s entries, and those of the fibers it starts, to `f`
  instead — Effect's `Logger.replace`/`Logger.layer` for a subtree (`Logger.ts:1027`). It is how a
  test reads what was logged. `f` is `sync`: a sink is called during the log call (§17.2), and a
  log line that could suspend would make every function that logs suspend.
- **`Log.logfmt entry`** is the Node sink's text, for a sink of one's own.
- *Amended 2026-10-22 (#596).* **A scheduler does not change the log.** §17.5's scheduler slot,
  written by `Task.withScheduler`, is a slot of its own beside the log context: a fiber under a
  scheduler logs through the context it copied or set, and `setSink` stays program-wide, so on the
  `cloudflare` platform every request and every object shares the program's sink (§9.12 (d),
  *The log*). Nothing here reads the scheduler slot.

**`Trace`.** **`Trace.span name work`** runs `work` inside a span: it takes the next span id — a
counter per program, from 1, in the order spans begin, so ids are deterministic — records the
fiber's current span as its parent, makes itself current for `work` and the fibers `work` starts,
and when `work` ends, returned or cancelled, hands the finished `Span` — its times from the fiber's
clock and `exit` saying how it ended — to the exporter in effect. **`Trace.annotate key value`**
adds an annotation to the current span, and does nothing outside one. **No exporter is installed by
default**: a span then records nothing and costs a slot read and two writes. **`withExporter f
work`** installs one for a subtree (Effect's `withTracer`, `Effect.ts:7963`); `f` is `sync`, as a
sink is. **`Trace.toLog`** is a ready exporter that logs each span at `Debug` through the log sink —
the platforms' console exporter, research 48's "the browser and Node ship a console one", written
once in core. Effect: `withSpan` (`Effect.ts:8371`), `annotateCurrentSpan` (`:8089`). The compiler
writing a span around every function that may suspend, at no per-call `Error`, remains the thing to
revisit (decision sheet C4).

**The browser's `Log` moves into core** (research 48 §4.2: module names are global, so the two
cannot both exist): `platforms/browser/Log.beni` is removed and `browser-tea` re-exports core's,
whose `info`, `warn` and `error` have the same signatures and, by the default sink, the same output.
`boundary.md` §9.8.10 (d) records the move. *Amended 2026-10-20 (#547):* `browser-tea` does not
re-export it: no platform module has the name once `platforms/browser/Log.beni` is gone, and a
program sees core's modules without a re-export (`boundary.md` §9.8.15 (b)).

**Fixtures.** `run/LogLevels` (every level through `withSink`, the default minimum dropping `Trace`
and `Debug`); `run/LogMinimumLevel`; `run/LogAnnotationsInherited` (a spawned child's entries carry
its parent's annotations, and an inner `annotate` replaces an outer one of the same key);
`run/LogSpanLabel` (on a virtual clock, so the span's milliseconds are fixed); the release pass
prints the same entries; a black-box test of the Node sink's line on standard error (a virtual
clock fixes the timestamp); the existing `browser/tea` logging page unchanged;
`run/TraceSpansNested` (parent and child span names, ids and order across fibers);
`run/TraceCancelledSpan` (a span whose work is cancelled is exported with `Cancelled`).

*Amended 2026-10-20 (#358), before P7 was built: the details this section left open.* The first
three are taken from the Effect source that the section cites. The fourth is beni's own, for
§17.1 item 4, and §17.12 item 11 lists it as a choice.

- **The `logfmt` line is Effect's `format(JSON.stringify)`** (`Logger.ts:404`) without its
  `fiber=` field, because beni has no fiber id (research 48, *Fork and join*), and without its
  `cause=` field, because an `Entry` has no cause. The fields are
  `timestamp`, `level` and `message`, then one per span, then one per annotation. A value that
  holds no white space, no `"` and no `=` is written as it is, the empty value too (Effect's
  `textOnly`, `Logger.ts:386`). `JSON.stringify` quotes any other value. In a key or a span's
  label, each white space, `"` and `=` is written `_` (Effect's `formatLabel`, `effect.ts:6530`).
  So the example above is `timestamp=… level=INFO message=saving save=12ms user=7`: it quoted a
  value that Effect does not quote, and it put the annotation before the span.
- **The level is in capitals**: `TRACE`, `DEBUG`, `INFO`, `WARN`, `ERROR` (Effect's
  `logLevel.toUpperCase()`).
- **`Entry.spans` is innermost first**, because Effect's `withLogSpan` puts a new span in front
  (`Effect.ts:14114`). `annotations` stays outermost first. When an inner `annotate` sets a key
  that an outer one set, the key keeps the outer one's place and takes the inner value. That is
  what the JavaScript object of Effect's `annotateLogs` does (`Effect.ts:14001`) for a key that
  is not an integer index; `Object.entries` puts a key such as `"1"` first, and beni's list does
  not.
- **A time outside the range of a JavaScript `Date`**, ±8.64 × 10¹⁵ ms, is written as the nearest
  end of that range. `toISOString` throws for such a time, and a virtual clock can read any `Int`
  (§17.1 item 4). A time that is not a number, which `round (0 / 0)` can make, is written `NaN`.

*Amended 2026-10-21 (#551; the owner, Cesar, dashboard `node-log-q3`): the program's minimum.*
**`Log.setMinimum level`** sets the program's default minimum: the minimum of every log context
that no `Log.minimum` changed, in every fiber, the ones a platform's runtime starts included. It is
program-wide and the last call wins, as `setSink` is; it is `impure`. Under `Browser.programs`
the programs of a page share one cell, as they share `setSink`'s. `Log.minimum level work`
still sets the minimum for `work` and the fibers it starts, over the program's. Until a call, the
program's minimum is `Info`, so nothing changes for a program that never calls it. So a log
context's minimum is its own when `Log.minimum` set one, and else the program's; a call reads the
slot and, when the context has no minimum of its own, the program's cell, and below the minimum it
still builds nothing. Effect's counterpart is the `MinimumLogLevel` reference set for a whole
runtime (`References.ts:349`).

*Amended 2026-10-22 (#597; the owner, Cesar, dashboard `node-log-q3`): a command keeps the log
context it was made in.* On a page, `annotate`, `span`, `minimum` and `withSink` around the
`update` arm that makes a command reach the command's body: its lines carry the annotations and
the spans, use the sink, and are written down to the minimum that `minimum` set, as the lines of
a fiber that the arm started would. `Cmd.log` is such a command: `Log.annotate "request" "r1" λ⊤ →
Log.minimum Log.Trace λ⊤ → ( n + 1, Cmd.log Log.Debug "sent" )` writes its line, with
`request=r1`. When the context has no minimum of its own, the program's minimum is read when the
line is written, as above. `boundary.md` §9.8.16 (b), amended the same day, and §17.5 have the
rules, and the open question of the context of a message that a body sends.

*Amended 2026-10-23 (#818; the owner, Cesar, dashboard `node-log-q4`):* that question is decided.
A message's `update` has the program's log context, whoever sends the message. So the lines that
it writes, and the commands that it makes, have only what its own arm sets.

*Amended 2026-11-24 (#2022): a span's time is a length of time.* `L` is 9007199254740991, the
longest duration in milliseconds. The milliseconds of a log span in `Entry.spans` are the time
from the reading when the span began to the reading when the line is written. They follow
`Duration`'s rule (§17.6): never negative, and at most `L`. Before this amendment they were
`now − began` with no bound, and that difference can leave the `Int` range in each direction. A
virtual clock reads each `Int` from −`L` to `L`. A program can also write a line on a different
clock from the one its span began on (`Log.span` around `Clock.run`). So a span that began at the
reading −`L` printed 9007199254741000 ms at the reading 10. The two changes:

- **A difference past `L` is `L`.** `Log` tests before it subtracts, as `retry`'s `elapsed` does
  (§17.8).
- **A reading now that is before the span's start gives 0**, where it gave a negative number. A
  host clock that goes back, or a change of clock inside the span, makes such a reading. A negative
  time since a start has no meaning, and `Clock.elapsed` already holds the same rule (§17.6: "a
  duration is never negative").

`Entry.time` is a reading, not a difference, and does not change. Fixture:
`run/LogSpanLongest` (a span that begins at −`L` on a virtual clock: `L` ms at the reading 0 and
at the reading 10; a span that begins at 500 and writes a line on a clock that reads 200: 0 ms; a
span from a clock at −`L` to a clock at `L`: `L` ms, and the other way round: 0 ms).

### 17.12 Choices this section made, for the owner to see

Each was taken here so the slices can proceed, and each is reversible until its slice ships.

1. **Decision 10 needs no language change.** R47-4's rule already covered core (`boundary.md` §2,
   `Lower.zig`); §17.2 only states what it means for `Ref`.
2. **Out-of-range arguments get the nearest meaning, never a crash**: a `forEach` bound below 1 is 1;
   a queue capacity below 1 is 1; negative durations and permits are 0; a semaphore request larger
   than the semaphore takes every permit when all are free; `raceOk []` is `Err []`; `timeout zero`
   is `Nothing` without starting the work. The alternative for each is a defect (Cats Effect's
   `require`), which rule 9 argues against for a program's own arguments.
3. **Combinator children start queued**, as `spawnIn`'s do, until P3's measurement says otherwise
   (§17.7); the plan's "forks no fiber" is replaced by "costs one fiber and no extra turn".
4. **`Clock.adjust` settles** between wake times instead of yielding once as Effect's does (§17.6).
5. **`Duration` uses Effect's names** (`sum`, `times`, `toMillis`) where research 48 §3 wrote
   `add`, `scale`; it is whole non-negative milliseconds. `Io.sleep` keeps `Int`.
6. **`Schedule.concat`**, v4's name, where research 48 §3 wrote `andThen`; `while` takes the step's
   metadata, as Effect's does, where research 48 wrote `i → Bool`; `Queue.takeAll`/`takeN`, v4's
   names, where it wrote `takeUpTo`; `upTo` takes only a duration.
7. **The scheduler slot is reserved**: present on every fiber, written by nothing yet (§17.5).
   *Amended 2026-10-22 (#596):* `Task.withScheduler` writes it; §17.5's amendment of that date is
   its contract.
8. **The program ends when `Io.run`'s fiber ends**, with `Task.shutdown` for what is left (§17.10).
9. **Logging**: `Info` is the default minimum; the browser keeps today's console output; Node logs
   `logfmt` to standard error, installed by `Io.run`; spans are exported only when a program installs
   an exporter.
10. **`RateLimiter`**, the one §6.5 primitive not specified here, waits for P9 with `Pool`.
11. *Added 2026-10-20 (#358).* **A log time no `Date` can hold**: `logfmt` writes a time outside
    ±8.64 × 10¹⁵ ms as the nearest end of that range, and a time that is not a number as `NaN`.
    Effect has no such case, because its clock reads `Date.now()`; a beni virtual clock reads
    any `Int`, and `toISOString` throws for both (§17.1 item 4).
12. *Added 2026-10-20 (#358).* **An annotation keeps its place, whatever its key.** `Entry.annotations`
    is a list, so a key that is an integer index, such as `"1"`, stays where it was added. Effect's
    annotations are a JavaScript object, which puts such a key first (`Object.entries`). The list
    is beni's ordinary order, and it does not depend on how a key is spelled. *Amended 2026-10-20
    (#547):* the list and the `logfmt` line keep the order. The default sink's second argument is
    a JavaScript object, as §17.11 says ("an object of strings"), so there an integer-index key
    comes first, as in Effect.

### 17.13 What this section does not do

- **No code.** Every slice still lands red fixtures first, then code, the gates, a read-only review
  and its measurement against Effect v4 in `bench/fiber` (`plans/effects-plan.md` §8).
- **P6** (logical stack traces) is §7.4's and the plan's; §17.10's report gains its traces then.
- **P9's batteries** — `Task.once`, `FiberMap`/`FiberSet`, `PubSub`, `Cache`, `Batch`, `Pool`,
  `RateLimiter`, `Ref.Locked`, `Result.combine`/`partition`, `Random.withSeed` — are specified when
  P9 starts; §17.5's seed slot and §17.8's draw are what `Random.withSeed` will write and read.
- **`Stream`, STM, `Metric`, `Layer`** (P10) are not in v1.
