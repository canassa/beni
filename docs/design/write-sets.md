# Write sets — what `update` may change, as a static analysis

> Test policy, 2026-10-22: per-test instruction limits, grants and reference CPU
> requirements were removed (#740). Each test or corpus case now has a
> 120-second wall-clock hang guard. Older counts and budget references below
> describe historical evidence, not a current gate or an outstanding grant.
> Performance remains the job of `test-perf` and `bench`.


*2026-10-08. The contract for the whole-program write summary that `plans/compile-away.md` R3
(values that never change) and R4 (per-message handlers) consume, and for the read-only pass and
the gate that come before either. The owner's decision of 2026-10-08: R4 is built **with nested-
message dispatch and same-variant analysis**, as a **sound static analysis and not a set of
syntactic patterns**, and it is **gated** — the analysis ships first as a read-only pass and must
show, by its own dump, that at least two thirds of Conduit's dispatchable message keys have a
bounded write set (research 62). Sources: research 58 §4 (W1–W4), §5 and §9; research 61 §2 (the
prototype classifier's informal rules, which this document replaces with a formal account) and
§5; research 62 (Conduit); `backend.md` §15.4 (how read sets work); `language.md` §11.11–§11.12.
Section numbers here are never renumbered (CLAUDE.md rule 2); every later change is an amendment
in place.*

**Rules this document keeps.** Analysis says "possibly changed"; a comparison says "changed"
(`compile-away.md` §2). An unknown write set is a cost, never an error (rule 7): nothing here
restricts what `update` may call or how it is written, and the analysis never produces a
diagnostic. A failing gate is a finding, not a reason to bend the design (rule 10).

---

## 0. The answer in eight sentences

1. For every message a program's `update` can receive, the analysis computes a **write set**: a
   finite set of **paths** into the model, each marked `node` (the object at that path is rebuilt,
   its untouched children keep their identity) or `value` (the value there, and everything below
   it, may be another JavaScript value). It over-approximates the paths at which `update msg m`
   is not the same JavaScript value as `m` (§1).
2. A path is a chain of steps — a record field, a tuple index, a constructor's tag and argument
   position, a list position — from the model's root, cut at **k = 8** steps (§2).
3. The analysis is an abstract interpretation of `update`'s body with the old model as a symbolic
   value. It tracks, for every expression, **what it is in terms of the old model**: the very
   value at a path, a record built from one with some fields replaced, a constructor applied to
   parts, a list made from an old list by a named edit, or a fresh value (§3). The write set is
   read off the result by comparing it with the symbolic model, path by path (§3.4).
4. A `case` refines what is known about the **tag** at the scrutinee's path in each arm, so a
   constructor applied to the parts the arm matched is a `node` write and not a `value` write:
   `Home (Home.update sub home)` under `( GotHomeMsg sub, Home home )` writes below `Home#0`, not
   the root (§3.3, *constructor*).
5. Functions are **summarised** once, as symbolic results over their parameters, and a call
   substitutes the arguments into the summary — a function-valued argument included, which is how
   `updateWith Home GotHomeMsg (Home.update sub home)` is seen through (§4). Recursion is a
   fixpoint with a bounded number of rounds (§4.3).
6. Messages are split along the constructor patterns `update` and the updates it calls actually
   match on, so the unit of dispatch is a **message key** — a path of constructor tags through the
   message, `GotEditorMsg · EnteredTitle` — and the write set is per key (§4.4).
7. Every bound is a cap that yields `value` at the root or a fresh value, never an error, and
   every join is over finite sets, so the analysis terminates; its work is bounded by a budget
   per key and per summary, and on the programs measured it is a few walks of `update` and
   `view` (§6). It is deterministic by construction (§7).
8. Before any code generation reads it, `beni dump --stage=writes` prints the whole result — per
   message key its write set and class, per view hole whether it is static, literal at `init`, or
   dynamic — and the gate is that dump run on Conduit (§8). R3 and R4 consume it as §9 says.

## 1. Purpose and contract

### 1.1 What is computed

A **program** here is a record literal with `init`, `update` and `view` fields handed to a
platform function whose result type is the platform's `Program` (`Tea.sandbox`, `Tea.element`,
`Tea.application`, `Browser.program`), where the record is written inline or is a top-level
value whose body is that literal, and where each of the three fields is a top-level function, a
lambda, or a top-level value (for `init`). Its **model type** is the type of `update`'s second
parameter, and its **message type** the type of the first. **Any other shape is
unrecognised** — a field computed by a call (`update = withLogging update`), a record a helper
builds, a program whose `main` the pass cannot trace to such a record — and an unrecognised
program has one key, `*`, with the write set `value ρ`, and every hole **dynamic** (*amended
2026-10-08, B3*). "No program found" is never "no writes": a consumer may use the result only
of a recognised program, and the dump prints `program <unrecognised>` for the rest (§8.1). For
each recognised program the analysis computes:

- **`writes(κ)`** for every **message key** κ (§4.4): the write set of `update m model` for every
  message `m` the key describes, over every model `model` of the model type. For a program whose
  `update` returns `model × Cmd msg`, the model is the pair's first component; the command is
  not analysed (§3.3, *effects*).
- **`writes(init)`**: nothing — `init` has no old model — but **`literal(p)`** for every path
  `p`: whether `init` gives the model at `p` a value the compiler can write as a literal (§3.5).
- **`anchor(local)`** for every local of `view` and of the functions `view` calls with markup:
  what that local is in terms of the model, so that a hole's read paths, which slice B computes
  relative to locals (`boundary.md` §9.4.6, version 1.5), can be expressed as model paths
  (§3.6).

### 1.2 What a consumer may rely on

**R3, "never written".** A model path `p` that no key's write set *conflicts with* (§2.5) holds
the same JavaScript value after every `update` as after `init`. A hole whose anchored read paths
are all such paths shows the same value for the page's life.

**R4, "may write P".** A handler for key κ that marks exactly the groups whose anchored read paths
conflict with `writes(κ)` misses no group that the general renderer would have found changed.
What the handler must still do at run time is §9: the comparison per group stays, because
"possibly changed" is all the analysis says.

### 1.3 The soundness statement

In plain words: *the write set names every place where the new model may not be the old one;
it may name places that did not change, and it never fails to name one that did.*

Precisely. Let `M` be the model before and `M'` the model `update` returned for a message that key
κ describes. Write `M@p` for the JavaScript value reached from `M` by following path `p` — a field
read per field step, an element read per tuple or constructor step, an element read per list
step — and say `M@p` is **undefined** when a step cannot be followed (the tag at a constructor
step is another constructor; a list index is out of range). Say `p` is **changed** in `(M, M')`
when `M'@p` and `M@p` are not the **same value**: not `===`, with the one exception `backend.md`
§4 (*Identity*) grants list views and trie headers, where `same(a, b)` is the test; (*amended
2026-10-15*: views only once the trie is withdrawn, `backend.md` §4, *The representation: a plain
array*) a path that
is defined in one and undefined in the other is changed, and so is every path below a changed
path whose step cannot be followed. Then for every changed `p`:

> either some `value` write `w ∈ writes(κ)` is a prefix of `p` (`w ⊑ p`), or `p` itself is a
> `node` write in `writes(κ)`, or `p` is longer than k and its k-step prefix is a `value` write.

That is the whole claim, and §5 argues it rule by rule. Its shape is the shape of every claim a
consumer makes: a read of `r` conflicts with the write set exactly when some changed path could
be at or under `r`, or `r` itself could be rebuilt (§2.5).

**Why identity.** The renderer never compares by structure: a group runs when a path it reads is
not `===` to what it last saw (`backend.md` §15.4, *A root computes its own values*), and that
works only because an untouched value is the same object (`language.md` §11.12, *field identity
is load-bearing*). The analysis therefore speaks of identity too. A write set that said "the
value is equal" would be useless, and one that said "the value is different" would be false
(`tick + 1` may be `tick`); "may be another object" is exactly what a comparison can settle.

## 2. The abstract domain

### 2.1 Paths

A **path** is a finite sequence of **steps** from a **root**. The roots are:

- **ρ** — the program's model, as `update` received it (the "old model");
- **πᵢ** — the i-th parameter of the function being summarised (§4.1);
- **εⱼ** — the element a list operation's callback is applied to, in the j-th such position
  (§3.3, *core*); and **ιⱼ** the index of that element, which is not a path root but an index
  symbol (§2.3).

The steps:

| step | written | follows | exists when |
|---|---|---|---|
| field | `.f` | a record's field `f` | the type at the path is a record with field `f` |
| tuple | `.i` | the i-th component | a tuple of at least i+1 components |
| constructor | `C#i` | the i-th argument of constructor `C` | a custom type with constructor `C` of at least i+1 arguments; the step is **defined** only on a value whose tag is `C` |
| list, exact | `[κ]` | the element at index κ (§2.3) | a `List`; defined when κ is in range |
| list, any | `[*]` | some element, position unknown | a `List` |

A step is always one the **type** at the path allows: paths are typed, which the checker's
solved types make possible (`checker-v2.md` §13), and a path that no type allows is not a path.
A type alias is its expansion; an **opaque** type is its custom type, so `Feed.Model`'s paths go
through `Model#0` like any single-constructor type's (§2.6).

**Spelling.** `ρ.Home#0.feed.Loaded#0.Model#0.articles[*].author` is the author of some article
in the home page's loaded feed. The dump prints paths this way (§8.1).

**Two orders** (*amended 2026-10-08, A3–A5*). **Exact prefix**, `p ⊑ q`: `p` is a prefix of
`q` step by step, where two steps are equal only when they are the same field, the same tuple
index, the same constructor and position, or two list steps whose index symbols are **equal**
(§2.3); a `[*]` step equals no step, itself included. The exact order is what `diff` (§3.4) and
the invariant of §2.4 use. **May-prefix**, `p ⊑̃ q`: `|p| ≤ |q|` and each step of `p` **may
coincide** with the step of `q` at the same position — equal steps may coincide, `[*]` may
coincide with every list step, and two list steps `[κ₁]`, `[κ₂]` may coincide **unless both are
literals and differ**. The may-prefix order is what **conflict** (§2.5) uses, because two
positions the program spells differently (`[id]`, `[0]`, `[i + 1]`) can be the same slot at run
time, and the one disjointness this domain can state is literal against literal.

### 2.2 The k-limit

Paths are cut at **k = 8** steps, counted from the root. A path of more than k steps is **not
represented**: a write below the cut becomes a `value` write at the k-step prefix, and a read
below the cut is a read of its k-step prefix. Both directions are sound — a `value` write at a
prefix covers every path under it, and a read of a prefix conflicts with everything a deeper
read would — and both lose only precision below the cut (Jones & Muchnick 1979, §11).

**The cut never truncates a `Same`** (*amended 2026-10-08, B4*). Equality of paths (`q = p` in
§3.4, the exact prefix order) is decided on **uncut** paths; an abstract value `Same(q)` with
`|q| > k` is not `Same` of the k-prefix but **`Fresh({ q's k-prefix })`**, and a `Rec`, `Con`,
`Tup` or `Lst` that would sit deeper than k is `Fresh` likewise (§3.1). So two different paths at
depth nine never become one path at depth eight, `diff` never answers `∅` for a deep value, and
§1.3's third clause holds literally: the only thing at or below depth k that a deep write
produces is a `value` write at its k-prefix.

Why 8 and not slice B's 4. Slice B's read paths are at most four links *from a local*
(`boundary.md` §9.4.6), and a local of a nested page's view is itself several steps from ρ:
`article.author.image` inside `ArticlePage.view` anchors to
`ρ.Article#0.article.Loaded#0.author.image`, six steps, and the home feed's preview author is
eight (§2.1's example plus `.image`). Conduit's deepest anchored read is nine
(`…articles[*].author.image` under `Profile#1`), and the loss there is a read of `.author` where
`.image` was meant: one group compares one object more. A smaller k would cut Conduit's pages at
their status variants, which is exactly where same-variant analysis earns its keep. A larger k
costs nothing in principle — every path is syntactic — but k bounds the height of the lattice
(§2.4) and the depth of summary substitution (§4.2), and 8 covers what was measured. *Open
choice O1 (§12): k = 8, the owner to confirm.*

### 2.3 List positions and edit tags

An **index symbol** κ in `[κ]` is one of:

- a **handler-evaluable expression**: an expression of the `update` branch built from the
  message's payload, literals, top-level values and reads of the old model (`ρ.…`), and nothing
  bound by a lambda — one the R4 handler can evaluate before it patches, because it has the
  message and the old model. In the dump it is printed as its source text (`[id]`, `[i + 1]`);
- an **index parameter** ιⱼ of a callback (`List.indexedMap`, `List.update`'s position), which
  a guard may fix to an expression (§3.3, *guards*);
- **`?`**, unknown: the step then means `[*]`.

**When two index symbols are equal** (*amended 2026-10-08, A4–A5*): two literals with the same
value, which is the double the program indexes by (*amended 2026-12-31, #3504*: past 2^53 two
integers can be one double, so one key of a `Dict`); two expressions that are the **same BIR instruction under the same substitution** (one
occurrence, not two spellings of one text — a pure expression evaluated once has one value; an
expression inside a summary is a term over the callee's roots, and two calls of that callee
instantiate it to two different terms unless their arguments are the same, §4.2, N5); two
index parameters that are the same ιⱼ under the same facts. Nothing else is equal, and `[*]` and `[?]` are equal to nothing,
themselves included: a `Same(q)` whose path holds `[*]` or `[?]` names *some* element's
identity and is never the identity of a placement path (§3.4). Equality is what `diff` asks;
conflict asks the weaker *may coincide* of §2.1.

A write at a list path carries an **edit tag** saying how the list's **shape** — its length and
the order of its elements — relates to the old list's, as `backend.md` §4 (*Identity*) and
`core/List` document it. The tags, and what each promises about the result `L'` of the old list
`L`:

| tag | promise |
|---|---|
| `kept` | `L'` has `L`'s length, and `L'[i]` is `L[i]` except at the positions the write names (`[κ]` or `[*]`) |
| `append` | `L'` is `L` followed by new elements |
| `prepend` | `L'` is new elements followed by `L` |
| `clear` | `L'` is empty |
| `removeSome` | `L'` is a subsequence of `L`: each element is an element of `L`, in `L`'s order (filter, take, drop, pop, slice, removeAt) |
| `insert κ` / `removeAt κ` / `swap κ₁ κ₂` / `set κ` | the named edit; every other element is `L`'s, at its index shifted as the edit shifts it |
| `permute` | `L'` has `L`'s elements, each exactly once, in another order (sort, reverse) |
| `replaced` | nothing: `L'` is another list |

`kept` is the tag of an element write (`[κ]` or `[*]`); every other tag is a write of the list
path itself. R5 reads the tags (§9.3); for R3 and R4 a tagged write is a write of the list path.

### 2.4 Write sets and the lattice

A **write** is a path with a **kind**, `node` or `value`, and, at a list path, an edit tag. A
**write set** `W` is a map from paths to kinds, `W(p) ∈ {none, node, value}`, with the
invariant that **every proper prefix of a written path is at least `node`**: `W(q) ≥ node`
for every `q ⊏ p` with `W(p) ≠ none`. The order is pointwise over `none < node < value`, join
is pointwise maximum, and edit tags join as: equal tags stay, `kept` under a different tag is the
other tag, two different tags are `replaced`. **The tag join removes no entry below the list
path** (*amended 2026-10-08, B7*): an element write `p[κ].f` is an entry of its own, kept
through every join, so a `kept` write joined with an `append` leaves `value p ⟨append⟩` *and*
`value p[κ].f` in the set, and R5 sees both. **Top** is `value` at ρ: "everything".

The lattice is finite for a fixed program: the paths of length ≤ k over a program's types are
finitely many (every step is a field name, an index symbol drawn from the finitely many
expressions of the program, a constructor or `*`), each has three kinds and a tag from a finite
set, so its **height** is bounded by `2 · |paths| + |tags|`. In practice a write set holds a few
paths: the ones the program's text spells.

What the two kinds mean, once more, since every consumer rests on them: a **`node`** write at `p`
says the object at `p` may be a new one whose untouched children are the old children — a record
update's spread, a constructor re-applied to matched parts; a **`value`** write at `p` says
nothing about what is below `p`.

### 2.5 Conflict

A read of model path `r` **conflicts** with a write set `W` when (*amended 2026-10-08, A3, A4,
B6*)

> some `value` write `w` has `w ⊑̃ r` or `r ⊑̃ w`, or some `node` write `w` has `w ⊑̃ r` and
> `|w| = |r|`,

with `⊑̃` the may-prefix order of §2.1. A `value` write above or below a read can change what
the read sees; a `node` write at a path the read's own path may coincide with can; a `node`
write at a *proper* may-prefix of the read cannot — that is the whole point of the kind. So
`SwapRows`' `value ρ.rows[1]` conflicts with a positional row's `ρ.rows[*].label` (`[1]` may
coincide with `[*]`), `Set id`'s `value ρ.xs[id]` conflicts with a hole reading `ρ.xs[0]` (`[id]`
may coincide with `[0]`), and `Toggle`'s `node ρ.todos[*]` does **not** conflict with a row's
`ρ.todos[*].title`: the record at some position was rebuilt, its `title` is the very value it
was, and the list's length and order are kept. The earlier clause "or `r` is below a `node`
write whose list step is `[*]`" is withdrawn: may-coincidence does its work, and it contradicted
§10.5. This is research 61 §2.3's rule ("one path is a prefix of the other") with `node` writes
and index aliasing added, and it is what §1.2's two promises are stated through. §5.2 proves it.

### 2.6 Unions and opaque wrappers

A model whose type is a custom type (Conduit's `Model = Redirect Session | NotFound Session |
Home Home.Model | …`) is not special: its paths start with a constructor step, `ρ.Home#0`, and
the facts a `case` establishes about the tag at ρ (§3.2) are what make a page's writes land under
its own variant. An **opaque** wrapper (`Feed.Model = Model Internals`) is a custom type of one
constructor, and a type of one constructor has its tag at every path of that type without any
`case` (§3.2, *the single-constructor rule*), so `Model { model | errors = [] }` writes
`node ρ`, `node ρ.Model#0`, `value ρ.Model#0.errors ⟨clear⟩` with no help. `--release`
represents a single-constructor, single-field type as its field (`backend.md` §9, *A type of one
constructor with one field is its field*): the paths are the same paths, and the `node` write at
the wrapper coincides with the one at its field; both are in the set, so the representation
does not matter to the claim.

A model whose type is a **type variable** or a function has no paths below ρ: every write is
at ρ. A **`Dict`** or **`Set`** has no positions in this domain (*open choice O3*): a write into
one is a `value` write of the dict's path, and a hole that reads a dict reads it whole.

## 3. Abstract values and the transfer rules

The write set is not computed directly. The analysis first computes, for every expression of
`update`, an **abstract value** saying what the expression's value is *in terms of the old
model* (and of the function's parameters, §4.1); the write set is then read off the result
(§3.4). This is the standard arrangement of an abstract interpretation (Cousot & Cousot 1977,
§11): a concrete value is a JavaScript value; an abstract value stands for a set of them; each
construct of the language has a rule that maps the abstract values of its parts to one for the
whole, and each rule over-approximates the construct's concrete meaning.

### 3.1 Abstract values

```
a ::= Same(p)                       the very value at path p (identity)
    | Lit(c)                        a literal: a number, string, character, nullary constructor
    | Rec(b?, { f ↦ a })            a record: fields f replaced, every other field as in b (b a path or none)
    | Con(C, [a₁ … aₙ])             constructor C applied to parts
    | Tup([a₁ … aₙ])                a tuple
    | Lst(b?, tag, κ?, a?)          a list made from the old list at b by the edit `tag`, with a
                                    written element at κ (or [*]) whose value is a
    | Fresh(D)                      a value the analysis cannot relate to the old model, computed
                                    from the model paths in D (D a finite set of paths, or ρ)
    | Fun(λ)                        a function value: a lambda or a top-level function with
                                    the abstract values it closes over (§4.2)
    | Alt(s, [ (Γ₁, a₁) … (Γₙ, aₙ) ])   one of several, each under the tag facts Γᵢ (§3.2),
                                    chosen by the scrutinee s (an abstract value, kept for
                                    anchoring, §3.6)
```

**Two kinds of `Alt`** (*amended 2026-10-08, C2; corrected the same day, N1*). A **keyed** `Alt`
is one a `case` makes on a scrutinee `Same(p)` with constructor patterns: **one alternative per
arm**, in arm order, each carrying its arm's **whole pattern** (two arms for one constructor —
`Loaded (Just x) → …; Loaded Nothing → …` — are two alternatives) and the facts §3.2 gives the
arm; its width is bounded by the number of arms, which the type bounds in practice, and it is
exempt from the width cap A below. **Selection** by a message key (§4.4) or by an argument at
instantiation (§4.2) **keeps every alternative that is not contradicted**: an alternative is
dropped only when its arm's pattern, **matched fully** against what is known of the scrutinee —
a `Con` and the `Con`s and `Lit`s inside it, a tag fact at the path — fails at a step whose
shape is known; a pattern that meets a part nothing decides (`Fresh`, a variable) is kept, and
so is every wildcard and variable arm. For `Loaded (Just _) → …; _ → …` applied to
`Con(Loaded, [Lit Nothing])`, the first alternative fails at `Nothing` against `Just` and is
dropped, the default is kept; applied to `Con(Loaded, [Fresh])`, both are kept and joined. This
is §3.2's `Con`-scrutinee rule, stated once more for selection: an arm is skipped only when its
own pattern cannot match. Every other `Alt` — an `if`, a `case` on a value that is not a path, a
join of summaries in a fixpoint — is **plain** and counts against A.

Elsewhere in this document an `Alt` is written without its scrutinee, `Alt([ (Γᵢ, aᵢ) ])`, when
only the alternatives matter; the scrutinee is always carried.

**Terms are shared.** Abstract values are hash-consed: structurally equal terms are one node,
so a chain of `let aₙ = if cₙ then aₙ₋₁ else aₙ₋₁'` is a DAG of 2n nodes and not a tree of 2ⁿ,
and `diff` is memoised on `(node, p, Γ)` with Γ interned as a sorted set (*amended 2026-10-08,
C1*). The **size cap S** (§6.1) counts DAG nodes and applies to **every** term the analysis
builds — a summary, a key's result, a lambda body's value at a call site — not only to
summaries; and the **depth** below counts a plain `Alt` as a level like any constructor, and a
keyed one not (*amended 2026-10-09*, item 1 of that amendment).

Every abstract value has a **concretisation**, the set of JavaScript values it stands for given
an old model `M` (and, for πᵢ and εⱼ roots, the argument values). It is stated in §5.1; the
rules below are written against it. Three remarks the rules depend on:

- `Same(p)` is the strongest claim: *this is `M@p` itself*. It is what a variable bound to the
  model, a field read of it, or a pattern variable matched against it has.
- `Rec`, `Con`, `Tup` and `Lst` are claims about a *new* object with known parts; `Fresh(D)` is
  no claim beyond what it was computed from, which §3.6's anchoring uses and the write side does
  not.
- `Alt` keeps alternatives **symbolic** instead of joining them, so that a `case` whose arms are
  later placed into the model loses nothing: `feed = case model.feed of Loading →
  LoadingSlowly; other → other` is `Alt([ (tag(ρ.feed)=Loading, Lit LoadingSlowly),
  (tag(ρ.feed)≠Loading, Same(ρ.feed)) ])`, and it is only when it lands at `ρ.feed` that §3.4
  turns it into `value ρ.feed`. A **plain** `Alt` holds at most **A = 16** alternatives; a join
  that would make more is `Fresh` of the union of their dependencies (*open choice O2*). A keyed
  `Alt` is bounded by its type instead (above).

**Depth.** An abstract value nested more than k constructors, records, tuples or lists deep is
cut: the part below the cut becomes `Fresh`. Paths and values share one limit, and for the same
reason (§2.2).

### 3.2 Tag facts and refinement

A **tag fact** is `tag(p) = C` or `tag(p) ≠ {C₁ … Cₙ}` for a path `p` of a custom type. **Γ** is
a finite set of tag facts, the **context** an expression is analysed under; it starts empty at
`update`'s body and grows under a `case`. Γ is **path-sensitive on tags only**: it records no
fact about numbers, strings or list lengths, because the renderer's comparison needs none, and
tags are what make a same-variant rebuild recognisable.

**Refinement under a `case`.** For `case e of pat₁ → e₁; …`, with `e`'s abstract value `a`:

- If `a = Same(p)` and `patᵢ` is a constructor pattern `C x₁ … xₙ` (or a nested one), arm i is
  analysed under `Γ ∪ {tag(p) = C}`, each `xⱼ` bound to `Same(p.C#j)` and nested patterns
  refined the same way below `p.C#j`; a tuple pattern over `a = Tup(…)` or `Same(p)` binds its
  components to the parts or to `Same(p.j)`; a record pattern binds fields to `Same(p.f)`; a
  wildcard or variable binds the whole; a literal pattern refines nothing. (An arm whose integer
  pattern cannot match a known literal is skipped; the two are compared as the doubles they are at
  run time, `backend.md` §7, so an arm that can match never is: *amended 2026-12-31, #2763*.) A list pattern
  `[ x, …rest ]` binds `x` to `Same(p[0])` and `rest` to `Lst(p, removeSome)` — a view, which
  `backend.md` §4 makes `same` as the old tail but not `===` to any old path, so `Same` would
  be wrong.
- A later arm is analysed under the **negation** of the earlier arms' patterns — but only of an
  earlier arm whose pattern is a **single-path, irrefutable-below test** (*amended 2026-10-08,
  A1–A2*): a constructor pattern `C x₁ … xₙ` on a scrutinee `Same(p)` whose sub-patterns are
  all irrefutable (variables, wildcards, tuple or record patterns of those), or a tuple or
  record pattern with **exactly one** such constructor pattern among its components and the
  rest irrefutable. Such an arm fails to match for one reason only, the tag at `p` is not `C`,
  so the later arm gets `tag(p) ≠ {C}`, and `other → other` in the example above gets
  `tag(ρ.feed) ≠ {Loading}` and binds `other` to `Same(ρ.feed)`. An arm whose pattern tests
  **two or more paths** (`( GotHomeMsg sub, Home home )`) can fail because either tag differs — a
  disjunction this Γ cannot hold — and an arm with a **refutable sub-pattern** (`Loaded (Just
  x)`, `Loaded ( Editing "", _ )`) can fail with the outer tag in place; **neither contributes a
  negation fact**, and the arms after them are analysed as if they were absent. The positive
  facts of an arm's own pattern, nested ones included, are always sound: the arm ran, so they
  hold.
- If `a` is `Con(C, parts)`, an arm is **not analysed** only when its **own pattern, matched
  fully against the known shape** — `C` and the `Con`s and `Lit`s among `parts`, recursively —
  fails at a step whose shape is known (it cannot run); every other arm is analysed, with its
  variables bound to the parts it matches: a wildcard or variable arm, an arm for `C` whose
  refutable sub-pattern meets a `Fresh` part, and, in arm order, every later arm not
  contradicted (*amended 2026-10-08, N1*: `Loaded (Just _)` against `Con(Loaded, [Lit
  Nothing])` fails at `Nothing` and is skipped; the `_` arm after it runs).
  If `a` is `Alt`, each alternative is matched separately under its own Γ and the results are
  joined. Otherwise (`Fresh`, `Lit`) the scrutinee is unknown, the arms are analysed with no
  refinement, and variables bound by a constructor pattern over it are `Fresh(D)` with the
  scrutinee's dependencies. The one rule for skipping an arm, here and in §4.4, is that **its
  own pattern contradicts a fact that holds**; a negation fact never skips an arm, it only
  refines the value `other → other` binds.

**The single-constructor rule.** For a type with exactly one constructor `C`, `tag(p) = C` holds
at every path `p` of that type without a `case`. This is what makes an opaque wrapper
transparent (§2.6) and a tuple-like record type's constructor re-application a `node` write.

**Negation and the one-constructor-left rule.** When `tag(p) ≠ S` and the type at `p` has
exactly one constructor `C ∉ S`, then `tag(p) = C`. It is what makes `_ → status` after `Saving`
and `Creating` arms precise enough, and it costs a set difference.

### 3.3 The transfer rules

Each rule is `⟦e⟧(Γ, env) = a`: the abstract value of `e` under the context Γ and the environment
`env` mapping locals to abstract values. `update msg model` starts with `env = { model ↦ Same(ρ),
msg ↦ the key's message value (§4.4) }`. After each rule, one sentence says what it means.

**Variables.** `⟦x⟧ = env(x)`. A variable is what it was bound to; in particular `model` is
`Same(ρ)`, and `( model, Cmd.none )` therefore writes nothing — the **identity case**, which is
the base of everything else.

**Top-level values** (*amended 2026-10-08, B3*). A reference to a top-level value `v` (not a
function: `initialModel`, `emptyForm`, `adjectives`) is `⟦body of v⟧(∅, { })`, the body
analysed once per program with an empty environment and memoised: a closed term, so it holds no
`Same` and is a `Lit`, a structure of literals, or `Fresh(∅)`. Placed into the model it is a
`value` write; under `init` it is what `literal` (§3.5) reads. A top-level value of a function
type is `Fun` of its body's lambda.

**Literals.** `⟦c⟧ = Lit(c)`. A nullary constructor is a literal; so are numbers, strings and
characters. (Two evaluations of a string literal need not be `===` in JavaScript; a `Lit` placed
where an old `Lit` was is still a `value` write — §3.4 never claims identity for a literal.)

**Field access and tuple index.** `⟦e.f⟧ = proj(⟦e⟧, .f)` where
`proj(Same(p), .f) = Same(p.f)`, `proj(Rec(b, fs), .f) = fs[f]` if `f ∈ fs` else `Same(b.f)`
(or `Fresh` when `b` is none), `proj(Tup(as), .i) = aᵢ`, `proj(Con(C, as), C#i) = aᵢ`,
`proj(Alt(…), s)` projects each alternative, and `proj(a, s) = Fresh(deps(a))` otherwise. A
read of a path is that path; a read of a field a record update replaced is the replacement.

**Record update.** `⟦{ r | f₁ = e₁, … }⟧ = Rec(base(⟦r⟧), { fᵢ ↦ ⟦eᵢ⟧ } ∪ rest)` where, when
`⟦r⟧ = Same(p)`, `base = p` and `rest = ∅`; when `⟦r⟧ = Rec(b, fs)`, `base = b` and `rest = fs
minus the fᵢ`; otherwise `base = none` and every field not named is `Fresh(deps(⟦r⟧))`. The
rule rests on `language.md` §11.12: a field the update does not name is the very value `r`
held. This is the key lemma of §5.2, and the reason a record update at `p` is a `node` write at
`p` and `value` writes at `p.fᵢ`, not a `value` write at `p`.

**Record construction.** `⟦{ f₁ = e₁, … }⟧ = Rec(none, { fᵢ ↦ ⟦eᵢ⟧ })`. A new record; its
fields are what was written in them.

**Constructor application.** `⟦C e₁ … eₙ⟧ = Con(C, [⟦eᵢ⟧])`. The same-variant case is not a
rule of its own: `Home (Home.update sub home)` is `Con(Home, [a])` like any application, and it
is §3.4's comparison — under the arm's fact `tag(ρ) = Home` — that reads it as `node ρ` plus
`a`'s writes under `ρ.Home#0`. A constructor used as a function value (`updateWith Home …`,
`(Editor slug _)`) is `Fun` of the lambda it desugars to (`language.md` §8), and §4.2 applies it.

**Tuples.** `⟦( e₁, …, eₙ )⟧ = Tup([⟦eᵢ⟧])`. A `model × Cmd msg` result is a tuple whose first
component is the model.

**Lists.** `⟦[]⟧ = Lst(none, clear)`; `⟦[ e₁, …, eₙ ]⟧ = Lst(none, replaced)` with the elements
kept for `init`'s literal question only (§3.5); `[ x, …xs ]` and `[ …xs, x ]` are the
`List.cons`/`List.append` calls lowering made of them (`language.md` §8) and take the core rows
of §3.7.

**`case`.** `⟦case e of patᵢ → eᵢ⟧ = Alt([ (Γᵢ, ⟦eᵢ⟧(Γᵢ, envᵢ)) ])` with Γᵢ and envᵢ from §3.2.
An `if` is a `case` on `True`/`False` and refines nothing. The arms are kept apart, each with
the facts that make it reachable; nothing is joined until a value lands in the model.

**`let` and blocks.** `⟦x = e₁; e₂⟧ = ⟦e₂⟧(Γ, env[x ↦ ⟦e₁⟧])`; a destructuring `let`
(`( status, cmd ) = save cred model.status`) binds by the pattern rules of §3.2 without
refinement. A statement (`let_stmt`) binds nothing. A local function bound by a `let` is `Fun`.
Bindings are in written order; a block's value is its last expression's.

**Lambdas.** `⟦λx₁ … xₙ → e⟧ = Fun(λ)`, closing over `env`. It is not analysed until applied
(§4.2).

**Calls to user functions.** `⟦f e₁ … eₙ⟧ = inst(summary(f), [⟦eᵢ⟧], Γ)` — the callee's summary
instantiated with the arguments (§4.2). A call through a local that holds `Fun` is the same with
the lambda's body as the summary. A call through a local that is not `Fun` (a function from a
payload, from `Fresh`) is `Fresh(deps of the arguments)`.

**Calls to core and platform functions.** A function whose body is beni over nothing `foreign`
is summarised like a user function — `Maybe.map`, `Result.map`, `Maybe.withDefault` and most of
`core/` need no table row. A function whose body reaches a `foreign`, or whose precision the
body cannot give (`List.map` is a loop over `at`, `put` and `kept`, `foreign` all three), takes
its summary from the **core summary table**, §3.7. A call of anything in neither — a `foreign`
itself, a platform function with no row — is `Fresh(deps of the arguments)`.

**Static dispatch.** A method call `x.m a` or a `type_dispatch` is a call of the function the
dispatch table names at that site (`checker-v2.md` §13: a `top`, `ext`, `derived` or
`ext_derived` term), summarised as that function; a `derived` `eq`/`compare` returns a `Lit`
(a `Bool` or an `Order`). A call whose evidence is a **parameter** (`param` term: the enclosing
function has a `where` clause and the method is the caller's to supply) is summarised as
`App(evidence, args)` in the summary and resolved at instantiation like a function-valued
argument (§4.2); at the program's `update`, where no evidence is a parameter, every method is
resolved. `==` and `<` on the model are reads, not writes, and contribute only dependencies.

**Effects.** For a program whose `update` returns `model × Cmd msg`, the write set is read off
`proj(result, .0)`; the command is not analysed. A `Cmd` carries no model and runs after the
flush; a message it sends later is dispatched by its own key. An `impure` call in `update`
(`Debug.log`, a platform primitive) is analysed by its row or as `Fresh`; it does not change the
write set's meaning, because the claim is about the returned model only. `Debug.log x` returns
`x` itself and has a row saying so (§3.7); `Debug.todo` is `Fresh(∅)` (it does not return).

**`foreign`, a `Js` intrinsic, and anything unsummarisable** is `Fresh(D)`, with `D` the union
of its arguments' dependencies. Wherever a `Fresh` lands in the model it is a `value` write there (§3.4). This is
the one rule that can produce `value ρ`, and `compile-away.md` §2 says what that costs: today's
path.

**Guards on an index.** Inside a callback of `List.indexedMap` or `List.update` (§3.7) whose
index parameter is ιⱼ, an `if` or `case` whose condition is `ιⱼ == e` (or `e == ιⱼ`) with `e`
handler-evaluable (§2.3) analyses its `then` arm under the index fact `ιⱼ = e`, and its `else`
arm under `ιⱼ ≠ e`; a conjunction of such facts along nested `if`s accumulates. When the
callback's result is `Same(εⱼ)` under every alternative whose index facts do not fix ιⱼ, and
some other value only under alternatives that fix ιⱼ to `e₁ … eₘ`, the element write is at
`[e₁] … [eₘ]` instead of `[*]`. `Int.mod i 10 == 0` is not an index equality and yields `[*]`:
the domain has no residue classes, and `[*]` with the element's own sub-writes is what research
58 §4's R2 expects for "update every 10th" (one compare per row, 1 000 of them). Research 60
§5.4 asked for both; the swap is captured exactly and the residue is captured as "some
elements, shape kept", which is what it is.

### 3.4 Reading the write set off a value

`diff(a, p, Γ)` is the write set of placing the abstract value `a` at model path `p` — the set
of paths at or below `p` whose value may not be `M@…`:

| `a` | `diff(a, p, Γ)` | why |
|---|---|---|
| `Same(q)`, `q = p` exactly (§2.1's exact order on uncut paths, index symbols equal by §2.3) and `q` holds no `[*]` or `[?]` step | `∅` | the very value |
| `Same(q)`, otherwise | `{ value p }` | an old value, but another one, or *some* element's — it may happen to be `===` (`other → other` re-bound at the same path is `q = p`, not this row; `λ_ → t` with `t ↦ Same(ρ.todos[*])` mapped over `ρ.todos` is this row, *amended 2026-10-08, A5*) |
| `Lit(c)` | `{ value p }` | a literal is never promised identical |
| `Rec(b, fs)`, `b = p` | `{ node p } ∪ ⋃_f diff(fs[f], p.f, Γ)` | §11.12: unnamed fields keep identity |
| `Rec(none, fs)`, `fs` naming **every** field of the record type at `p` | `{ node p } ∪ ⋃_f diff(fs[f], p.f, Γ)` | a new object whose every field is known (*amended 2026-10-08, N7*): `{ a = model.a, b = 1 }` at ρ is `node ρ; value ρ.b` |
| `Rec(b, fs)`, `b ≠ p`, or `b` none with a field missing | `{ value p }` | a record built from another old one, or one the cut truncated |
| `Con(C, parts)`, `Γ ⊢ tag(p) = C` | `{ node p } ∪ ⋃ᵢ diff(partᵢ, p.C#i, Γ)` | the tag is known preserved, so the parts are at their paths |
| `Con(C, parts)`, otherwise | `{ value p }` | the tag may differ |
| `Tup(parts)` | `{ node p } ∪ ⋃ᵢ diff(partᵢ, p.i, Γ)` | a tuple's components are at their indices |
| `Lst(b, tag, κ, a')`, `b = p`, `tag = kept` | `{ node p ⟨kept⟩ } ∪ diff(a', εⱼ, Γ)[εⱼ := p[κ]]` | an element write at the written position; `κ` is `*` when unknown. **The element result is diffed against the callback's own root εⱼ as the placement root** (*amended 2026-10-08, N2*): `diff` is run with εⱼ in place of the path, so `Same(εⱼ)` is identity and `Rec(εⱼ, fs)` is a `node` write with its fields' writes, and every write path `εⱼ.s` that comes out is rewritten to `p[κ].s`. Sound because `kept` puts the result for element i at position i. It holds for the εⱼ root only: a `Same(ρ.todos[*])` in `a'` is still §3.4's second row (`Fill` stays `value p[*]`), and `Toggle` is `node p[*]; value p[*].completed` |
| `Lst(b, tag, …)`, `b = p`, other tag | `{ value p ⟨tag⟩ }` | the shape changed as the tag says |
| `Lst(b, …)`, `b ≠ p` or none | `{ value p ⟨replaced⟩ }` | another list |
| `Fresh(D)`, `Fun` | `{ value p }` | unknown |
| `Alt([ (Γᵢ, aᵢ) ])` | `⋃ᵢ diff(aᵢ, p, Γ ∪ Γᵢ)` | each alternative under its own facts |

plus, in every row, `node q` for every proper prefix `q ⊏ p` not already in the set (the
invariant of §2.4), and the k-cut: a write at a path longer than k is a `value` write at its
k-prefix. **`writes(κ) = diff(proj(⟦body⟧, .0), ρ, ∅)`** for a `model × Cmd msg` program,
`diff(⟦body⟧, ρ, ∅)` otherwise, where `⟦body⟧` is `update`'s body under the key's message (§4.4).

`Γ ⊢ tag(p) = C` holds when the fact is in Γ, when the single-constructor rule gives it, or when
negation leaves one constructor (§3.2). It does **not** hold for a `Same(q)` scrutinee with
`q ≠ p` — a tag known at one path says nothing about another.

The row for `Same(q), q ≠ p` is where "another old value" is written coarsely on purpose:
`Undo → prev` (research 61 §5) places `ρ.history[0]` at ρ, which is `value ρ`, as a person
would say.

### 3.5 `init`, and what is literal

`init` is analysed with no old model: `env = { }` plus its parameters (`Url`, `Navigation.Key`,
flags), each `Fresh`. Its result's model component is an abstract value `a₀` with no `Same` in
it. **`literal(p)`** holds when `proj(a₀, p)` — projected through `Rec`, `Con`, `Tup` and literal
`Lst` nodes — is `Lit(c)`, a `Con` or `Rec` or `Tup` whose parts are all literal, or an empty
list; it fails at `Fresh`, `Alt`, a non-empty list built by a call, and a `Fun`. R3 bakes a
hole's value into the template's HTML only when the hole is exactly such a path, nothing writes
it, and its literal is a string (§9.1, B5): `literal(p)` is a fact about the model, and baking
needs one about the hole too. Conduit's `init` is
`changeRouteTo (Route.fromUrl url) (Redirect …)`, an `Alt` over routes with `Fresh` pages, so
nothing of it is literal — and research 62 §4's literal-init holes read nothing of the model at
all, which is `literal` trivially (an empty read set).

### 3.6 Anchoring the view's reads

Slice B computes a hole's read paths relative to the **locals** of the function holding the
markup root, at most four links each (`boundary.md` §9.4.6, `Root.reads`). For R3 and R4 those
paths must be model paths. The same interpreter supplies the **anchor**: `view` (and every
function `view` calls that returns markup, inlined at its call as slice B already does for its
holes) is analysed with `env = { model ↦ Same(ρ) }`, pattern-bound locals refined by §3.2
(`case model of Home home →` binds `home ↦ Same(ρ.Home#0)`), and a local's read of the suffix
`s` anchors to

- `q.s` when the local is `Same(q)`;
- the anchors of `proj(a, s)` when it is `Rec`/`Con`/`Tup` — the written field's own anchors,
  or the base's path;
- **`D`**, every path in it, when it is `Fresh(D)`: a value computed from those paths may change
  when any of them does;
- for an `Alt(s, …)`, **the scrutinee's anchors, the path of every tag fact of every
  alternative, and every alternative's anchors** (*amended 2026-10-08, A6*): which alternative
  holds is decided by the scrutinee, so a value chosen by control flow over the model reads what
  the choice read. `label = if model.on then "On" else "Off"` anchors to `ρ.on`, and a `case
  model.status of Loading → "…"; _ → "…"` anchors to `ρ.status`, though every arm is a literal.
  `deps` follows the same rule: `deps(Alt(s, alts)) = deps(s) ∪ paths(Γᵢ) ∪ ⋃ deps(aᵢ)`.
  *Amended 2026-10-24 (#936):* a child hole whose value is a `case` (an `if` is one) and whose
  value is an `Alt` on every visit also carries the anchors of choosing the alternative alone,
  its **selector** (`Writes.Hole.selector`): `sel(Alt(s, alts)) = deps(s) ∪ paths(Γᵢ) ∪ ⋃ sel(aᵢ)`,
  where `sel` of any value that is not an `Alt` is `∅` — an alternative that is itself an `Alt`
  is a join over the scrutinee's own alternatives, whose choice is the choice too. It is a subset
  of the hole's reads and changes nothing the pass decides; `browser-inline` registers a `when` by
  it (`browser-inline.md` §8.2, amended 2026-10-24).

A row variable of a `For` over a list at `q` anchors to `q[*]` (slice B binds it to the item;
`language.md` §11.9). A local anchored at ρ itself — `view model` used whole — reads everything,
which conflicts with every write set, as today. Anchored reads are cut at k like writes (§2.2).

**Dependencies `D`** are collected by every rule above: `deps(Same(p)) = {p}`, `deps(Lit) = ∅`,
`deps` of a structure is the union over its parts, `deps(Fresh(D)) = D`, `deps(Fun)` is the
closure's environment's, and a call's `Fresh` carries its arguments'. They are the read side's
version of "whole local" and are never used to decide a write.

### 3.7 The core summary table

A row gives a core function's result as an abstract value over its arguments' abstract values
`a₁ … aₙ`, with `p` short for "the path `aᵢ` is `Same` of" where a row needs the argument to be
an old value — when it is not, the result is `Fresh(deps)` unless the row says otherwise. Every
row cites the guarantee it rests on; `backend.md` §4 (*Identity: what an operation returns
unchanged*) is the source for lists. A callback argument `f` is applied by §4.2 with its element
parameter bound to `Same(εⱼ)` — **a root of its own**, which stands for the element at `p[*]`
but is **not** the path `p[*]` and unifies with nothing else (*amended 2026-10-08, A5*) — and,
where there is one, its index parameter to ιⱼ; "`f` is identity" means its result is exactly
`Same(εⱼ)`, the root, under every alternative. A callback that returns `Same(ρ.todos[*])` (an
element it was handed some other way) is not identity, and its `map` is `Lst(p, kept, *,
Same(ρ.todos[*]))`, which is `value p[*]` by §3.4's second row.

| function | result | rests on |
|---|---|---|
| `List.map xs f` | `Same(p)` when `f` is identity; else `Lst(p, kept, *, f's result)` | `map` returns `xs` itself when every result is `===` its element (`core/List`, `kept`) |
| `List.indexedMap xs f` | as `map`, with the index facts of §3.3: `Lst(p, kept, [e₁…eₘ], …)` when guards fix the written positions | the same |
| `List.filter xs f` | `Lst(p, removeSome)` | `filter` keeps every element's identity and order |
| `List.filterMap xs f` | `Fresh` — unless `f`'s result is `Con(Just, [Same(εⱼ)])` or `Lit Nothing` under every alternative, then `Lst(p, removeSome)` | elements kept are `===` |
| `List.update xs κ f` | `Same(p)` when `f` is identity; else `Lst(p, kept, [κ], f's result)` with `f`'s element bound to **`Same(εⱼ)`** as `map`'s is (*amended 2026-10-08*: so that `{ row \| label = … }` rebases to `node p[κ]; value p[κ].label` by §3.4's `kept` row, instead of `value p[κ]`) | `update` out of range or writing the identical value returns `xs` |
| `List.set xs κ v` | `Lst(p, kept, [κ], ⟦v⟧)` | likewise |
| `List.swap xs κ₁ κ₂` | `Lst(p, swap κ₁ κ₂)` | `swap xs i i` and out of range return `xs` |
| `List.push xs v`, `List.append xs [ v… ]`, `[ …xs, v ]` | `Lst(p, append)` | the old elements keep identity and position |
| `List.cons v xs`, `[ v, …xs ]` | `Lst(p, prepend)` | likewise |
| `List.append xs ys` (`++` on lists, by the dispatch table) | `Lst(p, append)` when `xs` is `Same(p)`; `Lst(q, prepend)` when only `ys` is `Same(q)`; `Fresh` otherwise | `xs ++ []` is `xs` |
| `List.pop`, `take`, `drop`, `slice`, `tail` (as `Just`) | `Lst(p, removeSome)` | a view or a prefix shares elements |
| `List.insertAt xs κ v` / `removeAt xs κ` | `Lst(p, insert κ)` / `Lst(p, removeAt κ)` | out of range returns `xs` |
| `List.reverse`, `sort`, `sortBy`, `sortWith` | `Lst(p, permute)` | element identity always (invariant 6) |
| `List.get xs κ`, `head`, `last` | `Alt([ Con(Just, [Same(p[κ])]), Lit Nothing ])` (`[0]` for `head`, `[?]` for `last` — a `Same` that is never identity at a placement path, §2.3, and anchors to `p[*]`) | an element read is the element |
| `List.length`, `isEmpty`, `member`, `all`, `any`, `sum`, `product`, `maximum`, `minimum` | `Fresh(deps)` scalars or `Maybe`s | — |
| `List.foldl`, `foldr`, `concat`, `concatMap`, `initialize`, `range`, `repeat`, `singleton`, `intersperse`, `partition`, `unzip` | `Fresh(deps)` | no identity promised |
| `Dict.*`, `Set.*` | `Fresh(deps)` (§2.6, O3) | — |
| `Maybe.map`, `withDefault`, `andThen`; `Result.map`, `mapError`, `andThen`, `withDefault`, `toMaybe`; `Tuple.first`, `second` | **no row**: beni bodies, summarised by §4 | — |
| `Basics.*`, `Int.*`, `Float.*`, `String.*`, `Char.*` | `Fresh(deps)` — except `Basics.identity x = x` and `always`, by their bodies | — |
| `Debug.log tag x` | `Same` of what `x` is: `⟦x⟧` itself | the sibling returns its argument (requirement, §5.4) |
| `Debug.todo` | ⊥ (*amended 2026-11-23*; was `Fresh(∅)`) | never returns |
| `Html.map`, `Cmd.map`, `Cmd.*`, `Sub.*`, `Task.*` (save `bracket` and `onExit`, *amended 2026-11-23*), platform primitives | `Fresh(deps)` | not model values; `Cmd` is not analysed |
| `Schema.*` (*added 2026-10-17*) | `Fresh(deps)` | a run's answer is a value the engine builds from its input, never a part of the model: `Fresh` is the coarsest write, so the row is sound, and walking the engine's bodies only cost work (the ownership checker keeps rows of its own for `Schema`, `ownership-checker.md` §30.10) |

**How a function gets a row.** A row is an entry in the compiler's table keyed by the function's
qualified name (*open choice O4*: a table in the compiler, `src/writes/Core.zig`, against an
annotation in `core/`), and every row has two things beside it: the sentence in `backend.md` §4
or `core/List` that promises the identity it relies on, and a `run/` fixture that pins that
promise in both builds (`backend.md` §15.8's kind). A core function with no row and a `foreign`
in its body is `Fresh`; nothing is ever wrong for want of a row, only coarse. A new core
function that should be precise gets a row, the sentence and the fixture in one change.

**Why the table is small.** The identity guarantees were written for the markup runtime, which
skips work on `===` (§15.4), long before this analysis; the rows restate them and add nothing.
A reader who finds a row the sibling does not honour has found a defect in the sibling, not in
the row.

*Amended 2026-10-13 (the owner's decision to drop the identity promises of the functions that
build, `language.md` §6.8; `backend.md` §4, *Identity*):* `map`, `indexedMap`, `filter`, `slice`,
`take`, `reverse`, the sorts, `concat` and `append` with an empty side return a fresh list now. **No
row changes, and none was wrong**: a term is a fact about a *value* — what the new model holds at a
path, in terms of what the old one held — and a fresh list with the same elements, `===` one by
one and in the same order, is the same value. `List.map xs f` with `f` the identity is still
`Same(p)`, and `xs ++ []` still `Lst(p, append)` with nothing appended, which the append script's
guard (`browser-direct.md` §6.2) leaves alone. What the rows rest on is element identity
(`backend.md` §4, invariant 6), which stays, and no `browser-direct` script or guard compares a
list with the one it replaced (§6.2, *A script is guarded by its tag's own condition*). The
"rests on" column's sentences about a list returned itself (`map` returning `xs`, `xs ++ []`
being `xs`) now read as "is equal element for element"; `run/ListIndexedIdentity` and
`run/ListIdentity` pin the new behaviour, `run/WriteRowsIdentity` the element identities.

## 4. Functions, recursion and nested dispatch

### 4.1 Summaries

The **summary** of a function `f x₁ … xₙ = e` is the abstract value `⟦e⟧(∅, { xᵢ ↦ Same(πᵢ) })`:
the body analysed once, with each parameter a symbolic root of its own, with no tag facts, and
with every call inside it to a function-valued parameter kept as an **application node**
`App(Same(πᵢ), [args])` (and likewise a call through `where`-clause evidence, §3.3). A summary
is a term over `π₁ … πₙ` — `Rec(π₂, { status ↦ Alt([ (tag(π₂.status)=Saving, Con(Saving,
[Same(π₂.status.Saving#0), App(Same(π₁), [Same(π₂.status.Saving#1)])])), … ]) })` is
`Editor.updateForm`'s — and it is computed once per function, whatever the number of calls.

**Roots are unique per function** (*amended 2026-10-08, B1*): `πᵢ` is short for `πᵢ^f`, the
i-th parameter of `f`, and no two functions share a root, so a summary that holds another
function's roots — a `Fun` closing over a callee's environment, a term a callee returned —
cannot be rewritten by its caller's instantiation except where the caller's own roots appear.

This is Sharir & Pnueli's functional approach (1981, §11): a procedure's effect is a function
from its input abstract value to its output, and a call applies the function. Here the function
is a **symbolic term** and application is **substitution**, which is cheaper than re-analysing
and exact for everything but `Alt` width and depth. It is not the incremental lambda calculus's
derivative (Cai et al. 2014), which would describe the result's *change* as a function of each
argument's change; §11 says why a value-level summary suffices when the model is immutable.

A summary is kept only for functions with a body: a `foreign` has none and is `Fresh` or a row
(§3.7). The summary of a `pub` function is a property of its module and could be published in
its interface; it is not, in this slice (§6.3).

### 4.2 Instantiation

`inst(S, [a₁ … aₙ], Γ)` replaces every `Same(πᵢ.s)` in the summary `S` by `proj(aᵢ, s)` — the
argument projected through the suffix `s`, which is `Same(q.s)` for an old value, a part for a
built one, `Fresh` for the rest — and every tag fact `tag(πᵢ.s) = C` in an `Alt` by
`tag(q.s) = C` when `aᵢ` is `Same(q)`, by the fact's truth when `proj(aᵢ, s)` is a `Con` or
`Lit` (an alternative whose fact is false is dropped), and by **no fact** otherwise, in which
case the alternative stays and the `Con` it builds is a `value` write where it lands (§3.4).
A **keyed** `Alt` on `πᵢ.s` (§3.1) whose argument projects to a `Con`, a `Lit` or a `Same(q)`
with a fact at `q.s` in Γ **keeps every alternative not contradicted** by matching each arm's
whole pattern against that shape (§3.1's selection, *amended 2026-10-08, N1*) — one alternative
when the shape decides every step of every pattern, several otherwise, joined as the `Alt` they
remain. **Index symbols in a summary are terms over the callee's roots** (*amended 2026-10-08,
N5*): `[πᵢ.k]`, `[πᵢ.k + 1]`, and substitution rewrites them like any other term, so that
`[k]` in `List.set xs k v`'s caller becomes the caller's own argument expression, and §2.3's
equality is decided on the **instantiated** terms — two symbols are equal when they are the
same instruction under the same substitution, never because two calls of one helper share its
text. Substitution **descends into
every sub-term, a `Fun`'s closed-over environment included** (*amended 2026-10-08, B1*), and it
touches only the callee's own roots (§4.1). **A base that is not a path** (*amended 2026-10-08,
B2*): a `Rec(πᵢ.s, fs)` whose argument projects to `Same(q)` becomes `Rec(q.s, fs)`; to
`Rec(b, gs)` becomes `Rec(b, gs ∪ fs)` with `fs` overriding (`Fresh` for the fields of neither
when `b` is none); to anything else becomes `Rec(none, fs ∪ { every other field of the type ↦
Fresh(deps(arg)) })`. A `Lst(πᵢ.s, tag, κ, a)` whose argument projects to `Same(q)` becomes
`Lst(q.s, tag, κ, a)`; to `Lst(b, kept, κ', a')` with `tag = kept` becomes `Lst(b, kept, …)`
holding both element writes; to anything else becomes `Lst(none, replaced)`. Then every
application node is reduced:

- `App(Fun(λ), args)` with `λ = λy₁ … yₘ → e` closing over `env`: `⟦e⟧(Γ, env[yⱼ ↦ argⱼ])`,
  the lambda's body analysed with the arguments. A constructor passed as a value (`Home`,
  `(Editor slug _)`) is the lambda lowering made of it, so this reduces to `Con(Home, [arg])`
  and `Con(Editor, [Same(ρ.Editor#0), arg])` — a **constructor re-applied through a
  higher-order helper is seen as the constructor**, which is how `updateWith` is seen through.
- `App(Fun(f), args)` with `f` a top-level function: `inst(summary(f), args, Γ)`.
- `App(a, args)` with any other `a`: `Fresh(deps(a) ∪ deps(args))`.

Instantiation nests: a summary's application nodes may instantiate summaries whose application
nodes instantiate further ones. The nesting is bounded by **D = 8** levels, after which an
application is `Fresh` (*open choice O2*). Conduit's deepest is three (`Main.update` →
`updateWith` → `Editor.update` → `updateForm` → the lambda).

**Lambdas and higher-order arguments** are therefore analysed **per call site**, with the
abstract values that reach them, and never summarised on their own: a lambda's meaning depends
on what it closes over, and the call site has it. A lambda that escapes into a data structure
(`Fun` stored in the model, or in a `Cmd`) is `Fresh` where it lands and `value` where it is
written.

*Amended 2026-12-11 (#2800, #966; slice B5 of `plans/966-port.md`): a fact on an argument chosen
by control flow.* A tag fact `tag(πᵢ.s) = C` whose argument projects to an `Alt` was dropped,
as for any shape that is not a `Con`, a `Lit` or a `Same`, so the alternative stayed. That lost
`Maybe.withDefault (Maybe.map maybeKey f) model` for the key whose message holds `Nothing`:
`Maybe.map`'s result is an `Alt` of `Just (f k)` under `tag(maybeKey) = Just` and `Nothing`
under `tag(maybeKey) = Nothing`, so `withDefault`'s `Just` alternative stayed beside its
`Nothing` one and the key wrote `value ρ`, a `*` key of lost precision that `browser-inline`
refuses (Bike Wars' `KeyDown · Nothing`). Now such a fact is **read off the alternatives Γ
leaves** — those whose facts do not contradict Γ (`gammaJoin`) — when every one of them is a
`Con`: it is false (the alternative dropped) when none of them satisfies it, true when all do,
and, when exactly one does, it is **replaced by that alternative's own facts**, which hold
whenever the fact does; otherwise it is dropped as before. The last case is what a summary needs:
inside `pureUpdate`'s summary, computed before any key, `withDefault`'s `Just` alternative
then carries `tag(π₀.KeyDown#0) = Just`, which the key's fact `= Nothing` contradicts when the
summary is instantiated at the program's `update`. All three are sound for the reason §3.1's
selection is: the value is one of the alternatives whose facts hold, and Γ holds at the call.
What is substituted under an alternative's facts is now a substitution of its own: `subst`'s memo
is keyed by the instantiation and the term, and a term the alternative narrowed must not be
reused where the same term stands outside it (*the review of this slice*: a shared `let` read in
one arm and in a record field lost the field's write, and the page stayed stale; page
`browser/inline/WriteSetAltMemo`). The same memo had held terms narrowed by `apply` under an
arm's facts: Conduit's write-set dump (`writes/Conduit`) now gives nine holes one more read each,
the tag of the `session` whose `case` chose their arm, and loses none. An explicit `case` on the
same `Alt` was already exact (`caseOn` matches each alternative under its own facts); the two
spellings now agree. Page: `browser/inline/WithDefaultOfMap`, which `browser-inline` refused before.

*Amended 2026-12-11 (#2886, #966; slice A11 of `plans/966-port.md`): a function the message
carries.* A call through a local that is not `Fun` is `Fresh` (§3.3), and a message's payload is
`Same(μ.s)`, never `Fun`: so an arm that applies a function its message carries to the model —
`Transform transform → transform model`, with `onClick={Transform λm → m}` — wrote the whole model
as an approximation, a `*` key of lost precision that `browser-inline` refuses (`browser/tea/
TemplateValue`). Now a call whose callee is `Same(μ.s.C#i)` — field `i` of constructor `C` of the
message — is the `Alt` of the calls of **every function the program puts in that field**, each
an alternative under no fact, when the pass can list them all (`carriedFunctions`): `C` is a
constructor of the program's own modules, every naming of `C` in them is the callee of a call of
all its fields, and the argument in field `i` of each such call is a lambda or a top-level
function. A lambda is `Fun(λ)` closed over **nothing**: each local it reads from where it was
written is `Fresh` of nothing, since the message was made in another walk — a `view`, a command —
whose values this one does not have. Anything else, and `C` handed on as a function anywhere
(`List.map Transform fs`, `Cmd.map … Transform`), keeps the call `Fresh`, as before.
It is sound because the message is one of the values the program makes: a value of `C` is made
only where the program names `C`, and only in its own modules, since no other module can name
it; each such place is a call of all its fields, so the function in field `i` is one of the listed
ones; each alternative over-approximates its call by §5.2's rules, a `Fresh` of nothing for a
local over-approximating any value it held; and an `Alt` of them over-approximates whichever one
the message holds. A write the pass could not see — a listed function whose own result is
`Fresh` — stays an approximation, and the key stays refused. The list is made once per constructor
and field, on demand, and costs one pass over the program's instructions. Pages:
`browser/tea/TemplateValue`, moved with `browser-tea`'s transcript; `browser/inline/CarriedFunctions`,
checked against `browser-tea`'s transcript of the same source (two lambdas that write different
fields of one constructor, one of them closing over a value of the `view`, and a top-level
function). `build/bad/inline/StarOpaque` builds and is withdrawn into the page of its name.

### 4.3 Recursion: the fixpoint

Summaries are computed over the **call graph** of top-level functions (BIR `refs`, plus the
dispatch table's edges for method calls, `frontend.md` §3.6), in **reverse topological order of
its strongly connected components**, so a callee's summary exists before its caller's. Inside a
component with a cycle — a recursive function, or mutually recursive ones — the summaries are
computed by **Kleene iteration**: every function of the component starts at **⊥**, the empty
alternative (`Alt([])`, which joins as nothing and instantiates to nothing), each body is
analysed with the current summaries, and the round repeats until no summary changes. Each round
can only add alternatives, deepen terms, or turn a term into `Fresh`: the summaries ascend in a
lattice of finite height (§2.4 and §3.1's caps), so the iteration stops. It is **bounded** at
**I = 4 rounds** (*open choice O2; amended 2026-10-08, C5*): a round that changes no summary is
the one that detects stability, so I rounds allow I − 1 ascents — `bumpTimes` needs two ascents
and a third round to confirm, a mutually recursive pair one more — and a component not stable
after I has every summary replaced by `Fresh(deps of its parameters)`, which is above every
fixpoint and so sound (§5.3).

What this recovers and what it gives up. A loop that walks a list and rebuilds the model at the
end (`bumpTimes n model = if n == 0 then model else bumpTimes (n − 1) { model | count = model.count
+ 1 }`) is `Alt([ Same(π₂), Rec(π₂, { count ↦ Fresh }) ])` after one round and stable after
two: `value ρ.count`, which research 61 §5 hoped for. A loop that threads the model through
an accumulator parameter and returns the accumulator (`buildFrom`) is `Fresh` from the first
round and stays so, which is right: nothing relates its result to the old model by identity.

### 4.4 Message keys and nested dispatch

A **message key** κ is a path of constructor steps through the **message** value, from the
message's root μ: `GotEditorMsg#0 · EnteredTitle` names every message `GotEditorMsg (EnteredTitle
_)`. The **key tree** of a program is built by analysing `update` with `msg ↦ Same(μ)` and
**splitting** μ wherever the analysis meets a `case` whose scrutinee is `Same(μ.s)` for some
suffix `s` of constructor steps — directly (`case msg of`), through a tuple (`case ( msg, model )
of`), or inside a function the message was passed to (`Home.update sub home` with `sub ↦
Same(μ.GotHomeMsg#0)`, whose `case msg of` splits `μ.GotHomeMsg#0`). Each constructor pattern of
such a `case` is one child key, **and the constructors of the type at `μ.s` that no arm names
get one `default` child together** (*amended 2026-10-08, N3*), written `· _` in the dump, under
which every arm naming a constructor at `μ.s` is skipped by the own-pattern rule and the
wildcard and variable arms are analysed; a split whose arms name every constructor has no
default child. The analysis of a named arm continues with the matched variables bound to
`Same(μ.s.C#j)`, which is what lets a deeper `case` split further. **A `case` whose scrutinee
path already carries a decided tag fact adds no children** (*amended 2026-10-08, third
review*): a second `case msg of` after the first, or one inside a helper the first arm calls, is
analysed under the key's fact at `μ.s` with its arms selected by §3.1's rule — the key already
says which constructor it is — so a message is split once per path and two sequential `case`s
on `msg` give the same three leaves one would. So every constructor of the
message type, at every depth the tree reaches, is under exactly one leaf — a named one or a
default — which is what lets §9.2 treat an unknown tag as a defect. So the dispatch key
is **the path of constructors `update` and its callees actually match on**, nothing more — a
`Result` payload matched with `Ok`/`Err` splits (`CompletedFavorite · Ok`), a `String` payload
does not, and an inner message handed whole to something `Fresh` stops the split there.

Formally, `writes(κ)` is `diff` of `update`'s result analysed under the message facts
`tag(μ.s) = C` for every step of κ, with an arm skipped **only when its own pattern requires a
tag at some `μ.s` that the key's facts contradict** (§3.2's skipping rule, *amended 2026-10-08,
A1*). A fallthrough arm — `( _, _ ) → …` after `( GotHomeMsg sub, Home home ) → …` — is analysed
for every key, because the earlier arm's two-path pattern contributes no negation and the
fallthrough can run for `GotHomeMsg` when the model is another page; what it writes
(`{ model | warning = "stale message" }`: `value ρ.warning`) is in every key's set. A key is a **leaf** when no arm reachable under it splits μ
further; the dispatch table (§9.2) has one entry per leaf. The tree holds at most **L = 256**
leaves per program (*open choice O2*); past that, splitting stops and the remaining keys are
their parent's, with the parent's write set the join of what it covers — every named child it
would have had **and its default child** (N3), so that a parent leaf still covers every
constructor below it. Conduit's tree has 9
top-level keys, 65 page keys below seven of them, 4 feed keys below two of those, and a few
`Ok`/`Err` splits: about 100 leaves.

**When the inner message is not statically a constructor.** It never is, statically: a
sub-message always arrives inside a payload, and the key says which constructor it has at run
time. The handler reads the tags along the key to pick the leaf — one property read per step,
the decision tree of `backend.md` §7 — and dispatches to that leaf's handler. What the analysis
cannot do is split where `update` does not: a sub-message forwarded into a function it could
not summarise (`Fresh`) has one key for all its constructors, with the join of their writes,
which for a page-sized `update` is the page's whole variant. That is the bound research 62 §5
item 2 names, and it is paid only where a program hides its own dispatch.

**Messages from commands, subscriptions and the host** (`Cmd.map subCmd ⊤ GotHomeMsg`,
`onUrlChange = ChangedUrl`) arrive as ordinary messages and take their key by their tags at run
time; the analysis needs nothing from `Cmd.map` beyond ignoring it. A key no message ever
carries at run time (a constructor nothing sends) costs a table row and nothing else.

## 5. Soundness

### 5.1 The concretisation

Fix an old model `M`, and for a summary fix argument values `V₁ … Vₙ` for the roots `π₁ … πₙ`
and element values for `εⱼ`. Write `@` for the read of §1.3 extended to those roots. The
concretisation `γ(a)` is the set of JavaScript values `a` stands for:

- `γ(Same(p)) = { M@p }` (one value, the very object; the empty set when `M@p` is undefined);
- `γ(Lit(c))` = the values equal to `c` as a JavaScript primitive or nullary tag;
- `γ(Rec(b, fs))` = the records `r` with `r.f ∈ γ(fs[f])` for `f ∈ fs` and `r.f === M@b.f` for
  every other field — a clause that is **vacuous when `b` is none and `fs` names every field**
  of the type, which is the only `b = none` form §3.3 builds and the one §3.4's full-record row
  reads (*noted 2026-10-08*); a `Rec(none, fs)` with a field missing can arise only from the
  cut and is `value` where it lands;
- `γ(Con(C, parts))` = the values with tag `C` whose i-th argument is in `γ(partᵢ)`;
- `γ(Tup(parts))` likewise by index;
- `γ(Lst(b, tag, κ, a'))` = the lists `L'` related to `L = M@b` as the tag of §2.3 promises,
  with `L'[κ] ∈ γ(a')` for a `kept` write (every list when `b` is none);
- `γ(Fresh(D)) = γ(Fun) =` every value;
- `γ(Alt([ (Γᵢ, aᵢ) ])) = ⋃ { γ(aᵢ) | Γᵢ holds of M }`, where `tag(p) = C` holds when `M@p` has
  tag `C`.

The order `a ⊑ a'` is `γ(a) ⊆ γ(a')`; `Fresh` is the top. **Monotonicity**: every rule of §3.3
and `diff` are monotone in their abstract arguments (each is defined structurally, and `Fresh`
absorbs), which the fixpoint argument of §5.3 needs.

### 5.2 Each rule over-approximates

**Claim.** If every free local `x` of `e` has its concrete value in `γ(env(x))`, and every fact
of Γ holds of `M`, then the concrete value of `e` is in `γ(⟦e⟧(Γ, env))`.

By induction on `e`. The cases that carry the argument:

- **Variable, literal, construction, tuple**: immediate from the definitions of `γ`.
- **Field access**: `proj` is `γ`-correct — a field of a value in `γ(Same(p))` is `M@p.f`;
  a field of a record in `γ(Rec(b, fs))` is in `γ(fs[f])` or is `M@b.f` by the record's
  definition; a part of a `Con` is in its part's set; anything else is in `γ(Fresh)`.
- **Record update** (the key lemma). `{ r | f = e }` evaluates, by `backend.md` §4, to a spread
  `{ ...r, f: v }`: a new object whose property `g ≠ f` is the very value `r.g` — not a copy —
  which is `language.md` §11.12's promise, kept by every pass of every build. With `r ∈
  γ(Same(p))`, the result has `g === M@p.g` for `g ≠ f` and `f ∈ γ(⟦e⟧)`, which is
  `γ(Rec(p, { f ↦ ⟦e⟧ }))`. With `r ∈ γ(Rec(b, fs))` the same, composed. Otherwise `Fresh`.
- **`case`.** Exactly one arm runs; call it `i`. The pattern matched, so the positive facts of
  §3.2 hold of `M` (a constructor pattern on `Same(p)` matched means `M@p` has that tag, nested
  ones included), and the variables it bound are the parts, which are in the `γ` of
  `Same(p.C#j)` (parts of `M@p`) or of the `Con`'s parts. **The negation lemma** (*amended
  2026-10-08, A1–A2*): a negation fact `tag(p) ≠ {C}` is added only for an earlier arm whose
  pattern is a single-path, irrefutable-below test on `Same(p)`; such a pattern matches **iff**
  `M@p` has tag `C` (every sub-pattern matches whatever it meets, and no other path is
  tested), so its failure to match is exactly `tag(p) ≠ C`. A two-path pattern fails when
  either tag differs and a refutable sub-pattern fails with the outer tag in place, which is why
  neither yields a fact; they yield none, and an arm analysed with fewer facts has a larger
  `γ`. By the induction hypothesis the arm's value is in `γ(aᵢ)`, and `Γᵢ` holds, so it is in
  `γ(Alt)`. An arm skipped by §3.2's rule cannot have run: its own pattern needs a tag the
  known tag of the scrutinee, or the key's fact at μ, contradicts, and that fact holds. **The
  selection lemma** (*amended 2026-10-08, N1*), for a keyed `Alt` selected by an argument or a
  key: the concrete scrutinee `v` is in `γ` of the known shape (a `Con` with its known parts, or
  a value with the key's tags), and the arm that ran matched `v`; a dropped alternative's pattern
  fails at a step whose shape is known, so it fails on every value in that `γ`, `v` included,
  so it is not the arm that ran. The arm that ran is therefore among the kept alternatives, and
  its value is in their join. Keeping alternatives the shape does not decide only enlarges the
  join.
- **The element rebasing** (*amended 2026-10-08, N2*), for `Lst(p, kept, κ, a')` from a `map`,
  `indexedMap` or `update`: by the row's guarantee the result `L'` has `L`'s length and
  `L'[i] = f(L[i])` for every written position i, with `f(L[i]) ∈ γ(a')` read with `εⱼ@ = L[i]`.
  Placing `L'` at `p` changes, below `p[i]`, exactly the paths changed between `L[i]` and
  `f(L[i])`, which `diff(a', εⱼ, Γ)` with `εⱼ@ = L[i]` covers by this same lemma, and the rewrite
  `εⱼ := p[i]` puts the cover at the position. The rebasing is of the root εⱼ only: a
  `Same(q)` with `q` a model path is unrelated to position i and keeps its own row.
- **`let`**: the bound value is in `γ(⟦e₁⟧)` by induction, so the environment stays correct.
- **Calls** (§4.2). Let `S = ⟦body⟧(∅, { xᵢ ↦ Same(πᵢ) })`. By the claim applied to the body with
  `πᵢ` bound to the actual argument `Vᵢ`, the result is in `γ(S)` read with `πᵢ@ = Vᵢ`. The
  **substitution lemma**: for an argument `aᵢ` with `Vᵢ ∈ γ(aᵢ)`, `γ(S)[πᵢ := Vᵢ] ⊆
  γ(inst(S, [aᵢ]))` — by induction on `S`, since `proj` is `γ`-correct, a fact `tag(πᵢ.s) = C`
  that holds of `Vᵢ` is a fact `tag(q.s) = C` that holds of `M` when `Vᵢ = M@q`, is decided by
  the shape when `proj(aᵢ, s)` is a `Con`, and is dropped (every alternative kept) otherwise,
  and an application node reduces to the callee's value by this same claim or to `Fresh`. The
  k- and D-cuts replace a sub-term by `Fresh`, which only enlarges `γ`.
- **Core rows.** Each row is a restatement of a documented guarantee of `core/List` or
  `backend.md` §4: `map` returns `xs` itself when every result is `===` its element, so a
  callback that is identity on every alternative gives `Same(p)`; otherwise the result has `xs`'s
  length and `L'[i] === L[i]` wherever `f` returned its element, which is `Lst(p, kept, *, …)`;
  `filter`'s result is a subsequence of `===` elements, which is `removeSome`; and so on down
  the table. A row's fixture (§3.7) is what makes the guarantee a tested one.
- **Static dispatch**: a method call is the call the dispatch table resolved it to; the backend
  emits exactly that call (`checker-v2.md` §13), so the summary of that function is the right
  one.
- **`Fresh`**: `γ(Fresh)` is everything.

**`diff` is correct.** *If `v ∈ γ(a)` and `Γ` holds of `M`, then every path `q` at or below `p`
that is changed between `M` and a model with `v` at `p` is covered by `diff(a, p, Γ)` in the
sense of §1.3.* By induction on `a`: `Same(p)` changes nothing; `Same(q ≠ p)`, `Lit`, `Fresh`,
`Fun` cover `p` and everything below with `value p`; `Rec(p, fs)` changes `p` itself (a new
object: `node p`) and, below it, only paths through named fields (unnamed ones are `===` by the
record lemma), each covered by induction at `p.f`; `Con(C, parts)` under `tag(p) = C` changes
`p` (`node`) and below it only through `C#i`, each covered at `p.C#i` — and here the fact is
what makes `p.C#i` *defined* in both models, so that a changed path below `p` is one through
`C#i` and not an undefined one; without the fact, `value p` covers everything; `Tup` likewise;
`Lst` by its tag's promise; `Alt` by the alternative that holds. The prefix closure adds `node`
at the ancestors, which a new object at `p` indeed rebuilds (a spread per level), and the k-cut
replaces a cover by a wider one. The first row needs `γ(Same(q))` to be the **singleton**
`{ M@p }`, which is why it asks for `q = p` on uncut paths with index symbols equal by §2.3 and
no `[*]`/`[?]` step: `γ(Same(p[*]))` is the set of all elements, and `γ(Same(p[κ]))` with κ
another instruction may be another element (*amended 2026-10-08, A5*).

**Conflict is correct** (*amended 2026-10-08, A3–A4*). *If a hole's anchored read `r` sees a
different value — some path `q` with `q = r`, `q ⊑ r` or `r ⊑ q` on concrete positions is
changed — then `r` conflicts with `W` by §2.5.* The changed `q` is covered: a `value` write `w ⊑
q` or `node q ∈ W`. On concrete positions, `w`, `q` and `r` are related by exact prefix with
every list step a concrete index; a syntactic step of `w` or `r` that stands for that index —
a literal, an expression, `[*]` — may coincide with any other step standing for the same index
unless the two are distinct literals, which cannot both stand for one index. So `w ⊑ q` and
(`q ⊑ r` or `r ⊑ q`) give `w ⊑̃ r` or `r ⊑̃ w`, and `node q` with `q = r` gives a `node` write
`w` with `w ⊑̃ r` and `|w| = |r|`. A `node` write at a proper prefix of `r` is excluded on
purpose: it says the object there is new, and nothing about `r`'s own slot, whose value is the
old one unless some deeper write covers it — and that deeper write is in `W` by the clause
above.

### 5.3 The fixpoint is sound

Kleene iteration from ⊥ over monotone transfer functions in a lattice of finite height reaches
the **least fixpoint** in finitely many rounds (Cousot & Cousot 1977, §11), and the least
fixpoint over-approximates every concrete execution: an execution that returns after `n`
unfoldings of the recursion is covered by the `n`-th iterate, which the fixpoint is above. The
cap at `I` rounds replaces the iterate by `Fresh`, the top, which is above the fixpoint; so the
capped result is sound too, and only coarse. Summaries of different components are computed in
callee-first order, so a callee's summary is final — a fixpoint or `Fresh` — before any caller
reads it, and the caller's correctness follows from the call case of §5.2.

### 5.4 What the analysis assumes about the runtime

Each of these is a requirement on the emitter, `core/` and the platforms, not on the analysis;
where it is already promised the promise is cited, and where it is not it is flagged.

1. **No mutation visible to beni code.** A value, once built, is never changed in place by
   anything a beni program can observe; `M@p` means the same object before and after `update`.
   `language.md` §6 (*What an optimiser may assume*: every expression is pure). The one in-place
   write the backend makes, `checker-v2.md` §30's literal a `Js` call writes, is in `core/`'s
   own siblings and never on a model value. **Requirement**: it stays so — an in-place list
   write (`core/List`'s loops write their own arrays, `backend.md` §4) never touches a list a
   program still holds.
2. **An untouched field keeps its identity.** `language.md` §11.12 and §6.3, for record update
   and every value not rebuilt; `backend.md` §4's identity list for lists; `--release`'s field
   renaming and integer tags (`backend.md` §9, item 4) change names, not identity. **Pinned** by
   `backend.md` §15.8's fixtures in both builds. The analysis adds no requirement here; it adds
   a *consumer* of the promise beside the renderer, and §12 asks that `backend.md` §9 name it.
3. **`foreign` may return a fresh or a shared value**, and the analysis assumes nothing: it is
   `Fresh` without a row (§3.3), and a row is a documented guarantee with a fixture. The
   `Debug.log` row — the sibling returns its argument itself — is **not written anywhere
   today** as a guarantee; this document makes it one (a `run/` fixture, §8.3).
4. **A list view is `same` as the tail it views** (`backend.md` §4, `language.md` §11.12's 2026-
   10-01 amendment), and the renderer compares with `same` wherever a list can appear
   (`backend.md` §15.5). The `[ x, …rest ]` pattern rule (§3.2) relies on it only to be
   *coarse* (`removeSome`, never `Same`), so nothing here depends on `same`'s exact cases.
5. **The emitter keeps the tag the analysis knows.** A `Con` re-applied in a `case` arm is
   emitted as a constructor of that tag (integer or string); a `case` on a tag is a comparison
   on that tag (`backend.md` §7). The analysis never assumes which representation.
6. **A message's tags are readable at run time** along the key's steps (§4.4), one property read
   per step, by the handler. `backend.md` §7's decision trees already do this.

Nothing is assumed about evaluation order, about `Debug` or about the result of a comparison,
because the claim is about identity only.

## 6. Termination and cost

### 6.1 Finite height, and the caps

Every lattice the analysis climbs is finite for a fixed program: write sets (§2.4), abstract
values cut at depth k with `Alt` width ≤ A (§3.1), and summaries, which are abstract values.
So every fixpoint terminates without a widening operator in the technical sense (Cousot &
Cousot 1977 §11, *widening*): the caps **are** the widening, applied unconditionally rather than
when a chain looks long, and each yields the top of its lattice — `Fresh`, hence `value` where
it lands — never a diagnostic. The caps, each an *open choice O2* with a recommended value:

| cap | bounds | at the cap |
|---|---|---|
| k = 8 | path and value depth, `Alt` levels included | `value` at the k-prefix; `Fresh` for a deeper term; reads cut likewise |
| A = 16 | alternatives in one **plain** `Alt` (a keyed `Alt` is bounded by its type, §3.1) | `Fresh(⋃ deps)` |
| D = 8 | nested instantiation depth | the application is `Fresh` |
| I = 4 | rounds of a recursive component | every summary of the component is `Fresh` |
| S = 4 096 | DAG nodes in **any** term: a summary, a key's result, a lambda's value at a call | the term is `Fresh` |
| W = 2²⁰ | **work**: node visits by `⟦·⟧`, `inst` and `diff` (memo hits included) for one summary or one key | the summary is `Fresh`; the key is `value ρ` |
| L = 256 | leaves of a program's key tree | splitting stops; keys share their parent's set |

*Amended 2026-10-08, C1–C2.* The width cap alone bounded nothing: a chain of `if`s nests `Alt`s
without widening any, and `diff` over nested `Alt`s under growing Γ can visit a shared DAG
exponentially often. **W caps the work itself**, counted per summary and per key, and S counts
every term; both are the real bound, and the others are the shapes that reach it first.

**What W counts, and what it does not** (*amended 2026-10-08, N6*). W counts **node visits**
of `⟦·⟧`, `inst` and `diff`, memo hits included. It does not count what a visit does beside
visiting: a join of two write sets costs their sizes (each at most S paths, since a set comes
from a term of at most S nodes, so a join is ≤ 2S per visit); interning a Γ costs its size
(≤ the depth of nested `case`s, ≤ k levels of facts); hash-consing a node costs one hash of its
children. So the pass's work is bounded by `(functions + L) · W · O(S)` elementary steps in the
worst case — bounded, **not** fast against `fast-compiler.md` §2's budgets, which is why the
caps are sized so that no program measured reaches them and why the dump marks the ones that
do. **The fixture that reaches W** (§8.3) cannot do so under the test budget with W = 2²⁰ and
CLAUDE.md rule 10 forbids raising the budget: it runs under a **hidden, test-only
`--writes-work=<n>`** that lowers W for that run, as the release corpus runs under
`--allow-debug`, and the golden shows the key marked `(cap W)` as `value ρ`. And
width was the wrong thing to cap for a `case` on a message: a page `update` with seventeen
constructors would have made every one of its keys `Fresh` — all its messages, not one — which
is why a `case` on a path is a keyed `Alt`, as wide as its type and no wider, and selected whole
by a key. (Conduit's `ArticlePage` has seventeen; under the first draft's rule its seventeen
keys would all have been `value ρ.Article#0`.) Like the cap of 64 inferred constraints
(`static-dispatch-spike.md` §10.11), each cap bounds a blow-up a program can reach by accident
and is lifted by writing the program another way, which nobody is asked to do: the cost of a cap
is a coarser handler for the summary or key it fired in — a `Fresh` summary coarsens every key
through it, which is the cost of the shape, not of one message — and `compile-away.md` §2's rule
stands. The dump marks a cap that fired (§8.1) so that a coarse result has a stated cause.

### 6.2 Cost on real programs

*Amended 2026-10-08, C3–C4.* **The bound**: the work of the pass is at most
`(functions + keys) · W` node visits plus one walk of `view` and the markup helpers it reaches,
because every summary and every key stops at W. **Within that bound**, a function's summary is
one walk of its body plus the instantiations it makes; an instantiation costs the callee's
summary size (≤ S) and, for a lambda argument, the lambda body's analysis at that site — so
higher-order fan-out is real: `twice f x = f (f x)` nested D levels is bᴰ lambda analyses, which
W, not D, is what stops. A key is **one walk of `update`'s body** under its facts, with the
arms its facts contradict skipped; code shared before the split — a `let` chain, helpers called
before `case msg of` — is walked **once per key**, so the sum over keys is up to `L` walks of
that shared part, not one. The claim "linear in the program" is therefore withdrawn: the pass is
**linear in the program on inputs that hit no cap** (every body walked once, each call site
instantiating a bounded summary, each key skipping all but its arms), and bounded by the caps
on every input. Conduit: 3 387 lines, about 100 keys, a handful of summaries wider than a
screen, no cap expected to fire; the estimate is a few milliseconds in ReleaseFast, which is
within the noise of its 150 ms check (research 62 §1.3), and the figure is reported, not
assumed. The pass is budgeted with the checker: the 250k LOC/s target
of `fast-compiler.md` §2 is for checking, the whole of `update`'s and `view`'s cost here is
another walk of their bodies, and the pass reports its own time under `--self-profile`
(`writes` beside `check` and `emit_module`), so a regression is a number. A program with no
program record costs one scan of the declarations and nothing else.

### 6.3 Incrementality

The pass is whole-program and runs on every build that emits for a markup platform; a summary of
a `pub` function depends only on its module and its callees' interfaces, so it is publishable in
the interface (`checker-v2.md` §14) and cacheable with it (M4). This slice does not publish it:
until `--self-profile` shows the pass costing more than a rebuild's budget allows
(`fast-compiler.md` §2, 15 ms warm), the simplest correct thing is to recompute. `core/`'s
summaries — the ones with rows are rows, the rest are computed from bodies — are computed once
per process, which is the same arrangement `core`'s check has (CLAUDE.md rule 10's finding).

## 7. Determinism

The result is a function of the program's text and nothing else (CLAUDE.md rule 5;
`fast-compiler.md` §10):

- **Paths** are interned in a table filled in module-index order (`fast-compiler.md` §10's file
  index), then declaration order, then instruction order within a declaration; a path's id
  decides every sort. Two programs with the same text in the same package layout get the same
  ids wherever the project lives.
- **Write sets** are kept sorted by path id; `Alt`s keep their alternatives in the order the
  arms are written; a join of two sets is a merge.
- **Call-graph components** are found by one deterministic SCC algorithm over the declaration
  order, and the callee-first order breaks ties by lowest module index then declaration index.
- **Keys** are discovered in the order `update`'s arms are written, and the key tree is printed
  in that order; a cap that stops splitting stops at the same leaf on every run.
- **Threads.** Summaries are computed per module on the checker's DAG schedule, callee modules
  first; within a module single-threaded; the program-level pass (keys, `update`, `view`) runs
  once, on one thread, after every module's summaries exist. No step reads a result another
  thread may still be writing, and no table is appended to concurrently.
- **The test**: the `--jobs=1` versus `--jobs=8` determinism scenario (`checker-v2.md` §17) gains
  the `writes` dump beside the dispatch dump, byte-compared, and `build_test.zig`'s
  *byte-identical wherever the project lives* covers the pass once R3 emits from it.

## 8. The read-only pass and the gate

### 8.1 `beni dump --stage=writes`

The pass ships first as a dump stage, `writes`, beside `types`, `interface` and `dispatch`: it
runs the check phases and the pass, and prints the result as text. The name is the thing it
prints; `write-sets` would read as two words and `effects` is taken. The format, one program
after another in module-index order, each line one fact, so that a golden diff names the fact
that moved:

```
program Main.main : Tea.application
  model Main.Model
  init
    literal <none>
  key ChangedUrl                                  *          value ρ
  key ClickedLink                                 exact      ∅
  key GotHomeMsg · ClickedTag                     exact      node ρ; node ρ.Home#0; value ρ.Home#0.feedTab; value ρ.Home#0.feedPage
  key GotHomeMsg · GotFeedMsg · CompletedFavorite · Ok
                                                  structural node ρ; node ρ.Home#0; node ρ.Home#0.feed; node ρ.Home#0.feed.Loaded#0; node ρ.Home#0.feed.Loaded#0.Model#0; node ρ.Home#0.feed.Loaded#0.Model#0.articles ⟨kept⟩; value ρ.Home#0.feed.Loaded#0.Model#0.articles[*]
  key GotEditorMsg · EnteredTitle                 exact      node ρ; node ρ.Editor#1; node ρ.Editor#1.status; value ρ.Editor#1.status.Saving#1.title; value ρ.Editor#1.status.Editing#2.title; value ρ.Editor#1.status.EditingNew#1.title; value ρ.Editor#1.status.Creating#0.title
  key GotProfileMsg · ClickedFollow               exact      ∅
  keys 101: bounded 100 (99%), exact 83, indexed 9, structural 8, * 1; capped 0
  hole Main.beni:52:17                            dynamic    reads ρ
  hole Home.beni:88:21                            static     reads ρ.Home#0.session.LoggedIn#1.username
  hole Page.beni:40:13                            literal    reads ∅
  holes 507: static 9, literal 264, static-key 2, dynamic 232
```

- **`key`**: the message key as constructor names joined by ` · ` (`#0` is left out when the
  constructor has one argument and printed otherwise, `Profile#1`), its **class**, and its write
  set — `node`/`value` writes sorted by path, a list write with its tag in `⟨⟩`, an index
  symbol in its source spelling or `?`. A key a cap coarsened carries ` (cap k)`, ` (cap A)`, …
  after its class.
- **Class**, research 61 §2.2's four, defined on the set: **`*`** when `value ρ` is in it;
  **structural** when some list write has tag `kept` with `[*]`, or `removeSome` or `permute`;
  **indexed** when some list write has any other tag or a `[κ]` with κ an expression; **exact**
  otherwise. (**Bounded** is every class but `*`.) The classes are a reading for people and for
  the gate; consumers read the set.
- **`keys`**: the count of leaf keys, and per class; `capped` is how many a cap coarsened, and
  a `cap W` or `cap S` that fired in a summary is printed once under a `summary <name> (cap …)`
  line after the keys, so a coarse key can be traced to the helper that caused it.
- **`program <unrecognised>`** (§1.1, B3): printed for a `main` of a `Program` type the pass
  could not trace to a record literal of the required shape, with one line `key * * value ρ`
  and every hole `dynamic`; a build for a markup platform with no `main` at all prints nothing.
- **Which programs** (*amended 2026-12-31, #2872*): those the trace from a `main` of the dumped
  modules ends in, in the order the page mounts them. It goes through a top-level value of any
  module of the program's own code (an app module, or a module of a project's own platform layer,
  `browser-inline.md` §8.3, amended 2026-10-19), a local definition, a block's result, every arm of
  a `case` or an `if`, the body of a called function of the program's own code, the elements of
  `Browser.programs [ … ]` and the first argument of `Browser.mountAt`. A program is named by the
  declaration that holds the constructor's call, and several of one declaration are numbered. A
  `case` prints the programs of each arm, though the page mounts one arm's. The trace does not
  follow a parameter, a method call or a function given as a value; where it can follow another arm
  or element, such a one is printed as `program <unrecognised>` in its place, and a `main` with no
  program the trace can follow prints nothing. It looks at no more than 4 096 expressions per
  `main`. Goldens: `writes/ProgramByIf`, `ProgramInLocal`, `ProgramFromFunction`.
- **`init`**: `literal` followed by the paths `literal(p)` holds at, or `<none>`.
- **`hole`**: the markup hole's position (module, line, column of its `{`), its class —
  **static** (no key's set conflicts with any anchored read, §2.5), **literal** (static, and
  every read path is `literal` under `init`, an empty read set included), **static-key** (a
  row hole of a keyed `For` reading only the key field, research 61 §2.3) or **dynamic** — and
  its anchored read paths. An event binding is not a hole and is not printed.
- **`holes`**: the counts, as research 61 and 62 report them.

The dump is a corpus golden: `tests/corpus/writes/<Name>.beni` with `<Name>.writes`, run by
`dump --stage=writes` like `dispatch/` (`tests/corpus/README.md`'s table gains the row), and a
project form for several modules (`writes/<Dir>/` with `_expected.writes`), which is what
Conduit's gate fixture is. A golden that moves is a finding, as `emit/`'s are.

### 8.2 The gate

The owner's condition, restated precisely so that the number is one the tool prints:

> On `examples/conduit/src` (`_expected.sources`, with Conduit's granted budget), **at least two
> thirds of the program's leaf keys are bounded**: `keys N: bounded B` with `3·B ≥ 2·N`.

**Dispatchable** means a leaf key of §4.4 — what the R4 handler table would have an entry for.
**Bounded** means the class is not `*`: no `value` write at ρ. This is research 62 §2's root-write
reading made the definition: a `value` write at the root reaches every group, so it is today's
path and counts as unbounded; a `node` write at ρ (every page message has one) reaches only the
holes that read the model whole, and counts as bounded. Research 62 counted by hand that the
analysis of §3–§4 makes 65 of 65 page keys bounded and all but `ChangedUrl` of Main's; this
document expects **about 100 of 101**, and the gate is cleared with room or the analysis has a
defect the dump shows.

*Re-checked 2026-10-08 under the amended rules (A1–A6, B1–B7, C1–C5).* **The expected figure
does not change.** A1: Conduit's fallthrough `( _, _ ) → ( model, Cmd.none )` is now analysed
for every key and writes nothing. A2: every refutable sub-pattern in Conduit's updates
(`Loaded ( Editing "", _ )`, `Loaded ( Sending text, list )`) is followed by an arm that returns
the scrutinee or the model itself, so the lost negations cost nothing; `CompletedPostComment ·
Err` is still `node ρ.…comments.Loaded#0` with `value` at the `CommentText` only, from the
arm's positive facts. A5: `replaceArticle` was never identity, so `Feed`'s map stays
`value …articles[*]`. C2 is the one correction that moves a number, the other way: under the
first draft's width cap `ArticlePage`'s seventeen constructors would have made its summary
`Fresh` and its seventeen keys `value ρ.Article#0` — bounded, so the ratio stood, but coarse —
and the keyed `Alt` keeps them exact. So: about 100 of 101 bounded, one `*` (`ChangedUrl`), and
the article page's keys as research 62's Appendix A lists them.

The gate is run by the tool, not by hand, as a corpus case: `tests/corpus/writes/Conduit/`
whose golden is the whole dump and whose harness check is the `keys` line's ratio — a second
assertion on the same output, so that a regression in precision fails the gates even when the
golden is re-blessed. Research 61's corpus (`tests/corpus/browser/tea/`, the table app under
`bench/ui/apps/beni/`, TodoMVC) is run the same way, and its results must be **no coarser** than
research 61's Appendix A on every constructor: a constructor the prototype classed exact that
this pass classes indexed is a defect in the pass, since the prototype's rules are a strict
subset of these.

**If the gate fails**, `compile-away.md` §4 V1 applies: R4 and R5 shrink to R2, R3 and R5's
append and clear, and the pass stays as what R3 needs. Nothing else in this document changes.

### 8.3 Fixtures the pass needs before any consumer

Every rule of §3.3 has a `writes/` fixture that reaches it and whose golden shows the write set
a person would state: the identity case; a record update at depth; a same-variant rebuild under
`case`, under the single-constructor rule and under the one-constructor-left rule; a
constructor whose tag is not known (`value`); `other → other`; a constructor passed as a value
and through a placeholder; a recursive helper that lands (`bumpTimes`) and one that does not
(`buildFrom`); every core row, with a `run/` twin pinning the identity it rests on (`List.map`
identity, `filter` keeping every element, `update` out of range, `Debug.log` returning its
argument — the last is new); an index guard and a residue guard; a key tree three deep; each
cap, at the smallest input that reaches it (one test per cap, `write-tests`' rule); `init`
literal and not. The determinism scenario of §7. None of these is a matrix.

*Added 2026-10-08, from the adversarial review's counterexamples (E). Each is a `writes/`
golden the read-only pass must pass before any consumer reads its result:*

1. **A1** — `( GotHomeMsg sub, Home home ) → …; ( _, _ ) → ( { model | warning = "stale" },
   Cmd.none )`. Golden: every `GotHomeMsg · X` key holds `value ρ.warning`.
2. **A2** — `case model.status of Loaded (Just x) → …; _ → { model | status = Failed e }`.
   Golden: `value ρ.status`, not `node ρ.status; … Failed#0`.
3. **A3/A4** — the table app's `SwapRows` and a `Set id v` key, with a positional `For` row hole
   reading `row.label` and a hole reading `List.head model.xs`. Golden: the row hole is
   `dynamic` under `SwapRows`, the `head` hole is `dynamic` under `Set`.
4. **A5** — `Fill → case List.last model.todos of Just t → { model | todos = List.map
   model.todos (λ_ → t) }`. Golden: `value ρ.todos[*]`.
5. **A6** — `view model = label = if model.on then "On" else "Off"; <button>{label}</button>`.
   Golden: `hole … dynamic reads ρ.on` (with a `Toggle` key writing `ρ.on`), and `static
   reads ρ.on` — never `literal` — when nothing writes it.
6. **B3** — `Tea.element { …, update = withLogging update }` and a program record a helper
   returns. Golden: `program <unrecognised>`, `key * * value ρ`, every hole `dynamic`.
7. **B2** — a helper `bump r = { r | n = r.n + 1 }` over a model `{ m, n }`, called on
   `{ model | m = 1 }` and on a `Fresh` value. Golden (*aligned 2026-10-08, N7, with §4.2 and
   §3.4's full-record row*): `node ρ; value ρ.m; value ρ.n` for both — the first composes the
   two updates, the second is a record of two `Fresh` fields placed at ρ.
12. **N1** — `f s m = case s of Loaded (Just _) → { m | a = 1 }; _ → { m | b = 2 }` called as
    `f (Loaded Nothing) model`. Golden: `node ρ; value ρ.b` — not `value ρ.a`.
13. **N3** — a message type of three constructors whose `update` names two and ends in `_ →
    { model | seen = True }`. Golden: three leaves, `A`, `B` and `_`, the last `value ρ.seen`;
    and under L, a parent whose set holds the default's write.
14. **N2** — TodoMVC's `Toggle` as §10.5 prints it. Golden: `node ρ.todos[*]; value
    ρ.todos[*].completed`, with the row's `title` hole `static` under that key alone; and `Fill`
    (item 4) still `value ρ.todos[*]`.
15. **N6** — the C1 chain under the hidden `--writes-work=4096`. Golden: the key `(cap W)` as
    `value ρ`; the same program without the flag is item 9's golden.
16. **Foster-parenting** (§9.1's allowlist) — `<tr>{model.name}</tr>` with `init` giving `name`
    a plain string and no key writing it. Golden: the hole is `static` and **not** `literal`,
    mounted from its expression; the same hole under `<td>` is `literal`.
17. **One split per path** (§4.4) — an `update` with two sequential `case msg of`
    expressions over a type of three constructors, the first naming `A`, the second `B`, each
    ending in `_`. Golden: three leaves, `A`, `B` and `_`, not nine.
8. **B7** — a key that appends on one arm and writes `[*].f` on another. Golden: both
   `value ρ.xs ⟨append⟩` and `value ρ.xs[*].f` present.
9. **C1** — thirty `let aₙ = if cₙ then aₙ₋₁ else aₙ₋₁'` lines in a helper `update` calls,
   as a **`test-pending-perf` scenario** until the pass exists and a `test-perf` one after:
   the pass must finish within the budget and, hash-consed, within W; the golden is the key's
   set, which is `value` at the one field written, not `Fresh`.
10. **C2** — a page `update` of seventeen constructors behind `GotPageMsg`. Golden: seventeen
    exact keys, no `cap A`.
11. **C5** — a mutually recursive pair that lands (`stepA`/`stepB` each writing one field).
    Golden: `value` at the two fields, no `cap I`.

## 9. What the consumers may do, and what stays at run time

### 9.1 R3 — values that never change

A hole whose anchored reads (§3.6) conflict with no key's write set (§2.5) is **static**: R3
writes it at mount, with no group field, no test and no comparison. A static hole is **baked**
into the template's HTML, with no code at all, only when (*amended 2026-10-08, B5*) **its
expression is exactly a model path** (`tree.pathOf`, `boundary.md` §9.4.6: a local read
through field and tuple accesses and nothing more, anchored to `p`) **and `init` gives `p` a
plain string literal** — the one value the template can hold verbatim with no evaluator between
the source and the page — **and the hole stands alone in its text position**. *Plain* (*amended
2026-10-08, N4*): non-empty, with no character the HTML serialiser would escape or the parser
would alter — none of `&`, `<`, `>`, `"`, `'`, no control character or NUL, and no leading
newline — so that the bytes written are the bytes the page shows. *Alone*: the hole's neighbours
in its parent are elements or nothing, never a text run or another hole, **and its parent is
one of an allowlist of ordinary flow-content elements** (*amended 2026-10-08, third review*):
`div`, `span`, `p`, `h1`–`h6`, `li`, `a`, `button`, `label`, `td`, `th`, `caption`, `summary`,
`strong`, `em`, `b`, `i`, `small`, `code`, `section`, `article`, `header`, `footer`, `nav`,
`main`, `aside`, `figcaption`, `legend`, `option`, `dt`, `dd`. Nothing else qualifies — not
`pre` and `textarea` (the leading-newline rule), and not the table and select scaffolding
(`table`, `thead`, `tbody`, `tfoot`, `tr`, `colgroup`, `select`, `optgroup`), where the HTML
parser foster-parents or drops text that sits directly inside — so a hole the parser would move
is mounted from its expression into the node the template walk expects, exactly as today. An
allowlist, not a denylist, because the parser's exceptions are its business to extend and the
template's walk must be right for every parent. A baked string makes exactly one text node
where the hole's slot was, so the template's walk is unchanged. A hole with an empty read set whose expression is a plain
string literal, standing alone, is baked likewise. Every other static hole — empty, escaped,
adjacent, in a `pre` — is mounted from its expression, which `backend.md` §15.3 already
specifies and which is correct for every string. Nothing else is: `String.fromInt (model.count + 1)`, a `Float`, a `Bool`, an
`if` over literals (A6's `label`) would need a compile-time evaluator bit-exact with the
runtime (`-0`, `NaN`, `Int` past 2⁵³, float printing), and this slice names none (*open choice
O8*: widen to integer literals once the backend's printer is specified as the evaluator). A
static hole that is not baked is written once at mount from its expression, which costs the
code and nothing per render. R3 must still: write every other hole as today; treat a
hole inside a `For` row by the row's own rules (`backend.md` §15.5 — a row's item is an input,
not a path, and `static-key` is the per-row-instance reading of research 61 §2.3); and keep
`backend.md` §15.4's restate of slots, since a static hole may hold markup that is live.

### 9.2 R4 — per-key handlers

For each leaf key κ, R4 emits a handler that runs `update`'s arm for κ and **marks** the groups
whose anchored read paths conflict with `writes(κ)`; the flush runs marked groups, which
compare and write as today. A key of class `*` marks every group: today's path, with the
dispatch cost of the key's tag reads added and nothing else. R4 must still, at run time:
**compare** — a marked group tests its paths by `===` before writing, because the analysis said
"possibly" (research 58 §3.3's lesson from Svelte; `compile-away.md` §2); dispatch on the
message's tags along the key; handle a message whose key has no entry (a cap-coarsened key is
its parent's; a tag the tree does not know is a defect, not a fallback, because the key tree
covers the message type — every constructor at every split is under a named child or the
split's default child, §4.4); and keep every guarantee `compile-away.md` §2 lists. What R4 may not
do: skip the comparison for a `node` write (an object was rebuilt; a group reading it whole must
run), or decide "unchanged" from anything but a comparison.

A `node` write at ρ with nothing else (`Feed.ClickedFavorite`: `Model model` rebuilt
unchanged) marks only the groups that read ρ whole, which in Conduit is Main's page `case`: one
comparison of the block's kind, then a patch of the same kind, which is §15.4's "patch when `t`
is the same kind".

### 9.3 R5 — list edits

R5 reads the edit tags (§2.3) and the index symbols: `append`, `prepend`, `clear`, `set κ`,
`update κ` with the element's own write set, `swap`, `removeSome` (a one-pass merge),
`permute`, `kept` with `[*]` and a sub-write (the identity-preserving `map` plus slice C's
diff, research 58 §5(a)). It must still verify the edit against the lists at run time where the
tag's promise is conditional (`update` out of range returns `xs`: the handler compares the list
first, as a group would), and fall back to the keyed pass on `replaced`.

### 9.4 M3 — in-place update

`writes(κ)` is also the set of paths an in-place update of the top-level model would write; W4
(whether the model is held anywhere else) is a separate analysis `compile-away.md` M3 specifies
later, and nothing here assumes it.

## 10. Worked examples

Each example states the source, the abstract value of the result, and the write set, in the
dump's spelling.

### 10.1 Conduit's `Main.update` — the page union

```
( GotHomeMsg subMsg, Home home ) → updateWith Home GotHomeMsg (Home.update subMsg home)
( _, _ )                         → ( model, Cmd.none )
```

Key `GotHomeMsg · ClickedTag`. The scrutinee is `Tup([Same(μ), Same(ρ)])`; the arm's patterns
give `tag(μ) = GotHomeMsg`, `subMsg ↦ Same(μ.GotHomeMsg#0)`, `tag(ρ) = Home`, `home ↦
Same(ρ.Home#0)`. `Home.update subMsg home` instantiates `Home.update`'s summary with `π₁ =
Same(μ.GotHomeMsg#0)`, which splits the key at `ClickedTag`, and `π₂ = Same(ρ.Home#0)`; the
`ClickedTag` arm is `Tup([Rec(ρ.Home#0, { feedTab ↦ Con(TagFeed, [Same(μ…ClickedTag#0)]),
feedPage ↦ Lit 1 }), Fresh])`. `updateWith`'s summary is `Tup([App(Same(π₁), [proj(π₃, .0)]),
Fresh])`; with `π₁ = Fun(Home)` the application reduces to `Con(Home, [Rec(ρ.Home#0, …)])`.
The last arm is `Tup([Same(ρ), …])`. Result: `Alt([ (tag(ρ)=Home, Con(Home, [Rec(…)])),
(tag(ρ)≠Home, Same(ρ)) ])`. `diff` at ρ: under `tag(ρ) = Home`, `node ρ`, then `Rec` at
`ρ.Home#0`: `node ρ.Home#0`, `value ρ.Home#0.feedTab`, `value ρ.Home#0.feedPage`; under the
other alternative, nothing.

```
key GotHomeMsg · ClickedTag    exact    node ρ; node ρ.Home#0; value ρ.Home#0.feedTab; value ρ.Home#0.feedPage
```

Research 62 §3.1 classed this `root`; it is now bounded, and the Settings page's holes, which
read under `ρ.Settings#0`, do not conflict with it (§2.5: a `node` write at a proper prefix).
`ChangedUrl → changeRouteTo …` is `Alt` over routes of `Con(NotFound, …)`, `Same(ρ)` and
`Con(Editor, [Lit Nothing, Fresh])`, … with no tag fact at ρ, so `value ρ`: the one `*` key,
which is genuinely a new page.

### 10.2 `Editor.update` — a same-variant rebuild

```
EnteredTitle title → updateForm (λform → { form | title = title }) model
```

Key `GotEditorMsg · EnteredTitle`, reached through `( GotEditorMsg subMsg, Editor slug editor )
→ updateWith (Editor slug _) GotEditorMsg (Editor.update subMsg editor)`: `editor ↦
Same(ρ.Editor#1)`, `slug ↦ Same(ρ.Editor#0)`, and the placeholder is `Fun(λx → Editor slug x)`.
`updateForm`'s summary (§4.1) instantiated with `π₁ = Fun(λform → …)`, `π₂ = Same(ρ.Editor#1)`:
each `Saving`/`Editing`/`EditingNew`/`Creating` alternative becomes, for instance,
`(tag(ρ.Editor#1.status) = Editing, Rec(ρ.Editor#1, { status ↦ Con(Editing,
[Same(….Editing#0), Same(….Editing#1), Rec(….Editing#2, { title ↦ Same(μ….EnteredTitle#0) })])
}))`, and the three loading alternatives are `Same(ρ.Editor#1)`. Through `Con(Editor,
[Same(ρ.Editor#0), …])` under `tag(ρ) = Editor`: `node ρ`, `node ρ.Editor#1`, `node
ρ.Editor#1.status`, and under each form-holding alternative `node` at the form and `value` at
its `title`:

```
key GotEditorMsg · EnteredTitle    exact    node ρ; node ρ.Editor#1; node ρ.Editor#1.status; node ρ.Editor#1.status.Saving#1; value ρ.Editor#1.status.Saving#1.title; node ρ.Editor#1.status.Editing#2; value ρ.Editor#1.status.Editing#2.title; node ρ.Editor#1.status.EditingNew#1; value ρ.Editor#1.status.EditingNew#1.title; node ρ.Editor#1.status.Creating#0; value ρ.Editor#1.status.Creating#0.title
```

A hole showing `form.body` under `Editing` reads `ρ.Editor#1.status.Editing#2.body`, which
conflicts with nothing here: typing in the title field no longer compares the body. Research 62
§5 listed this as "exact at `status`", the whole editor. `ClickedSave`, by contrast, builds
`Saving slug form` under `tag = Editing` — another tag — and is `value ρ.Editor#1.status`, which
is right: the page's shape changes.

### 10.3 `Feed` — the opaque wrapper

`update msg (Model model)` binds `model ↦ Same(π₂.Model#0)` by the single-constructor rule
with no `case` at all; `ClickedDismissErrors` returns `Con(Model, [Rec(π₂.Model#0, { errors ↦
Lst(none, clear) })])`, which at a path `q` (`ρ.Home#0.feed.Loaded#0`, under `GotHomeMsg ·
GotFeedMsg` and `Home.update`'s `Loaded feed` arm) is `node q`, `node q.Model#0`, `value
q.Model#0.errors ⟨clear⟩`. `CompletedFavorite · Ok` is `List.map model.articles (replaceArticle
article _)`: the callback's summary is `Alt([ (…, Same(π₁)), (…, Same(ε)) ])` — the `if` on
`new.slug == old.slug` refines no tag, so both alternatives stay; the callback is not identity,
and the row gives `Lst(q.Model#0.articles, kept, *, Alt([Same(μ…Ok#0), Same(ε)]))`: `node … 
articles ⟨kept⟩`, `value …articles[*]`. Research 62 §5 called this "the map-by-id idiom,
hidden"; it is now the structural write R5's second item needs. `ClickedFavorite` returns
`Con(Model, [Same(π₂.Model#0)])`: `node q`, `node q.Model#0`, and no `value` — "nothing", with
the wrapper rebuilt, which marks only a hole that reads the feed whole.

### 10.4 The table app — `indexedMap` with an index guard

```
SwapRows → { model | rows = swapRows model.rows }
swapRows rows = case ( at rows 1, at rows 998 ) of
    ( Just a, Just b ) → List.indexedMap rows λi row → if i == 1 then b else if i == 998 then a else row
    _ → rows
```

`at rows 1` is `List.get`'s row: `Alt([ Con(Just, [Same(π₁[1])]), Lit Nothing ])`; the tuple
pattern binds `a ↦ Same(π₁[1])`, `b ↦ Same(π₁[998])` in the first arm. The callback's result
under the index facts: `ι = 1 → Same(π₁[998])`; `ι = 998 → Same(π₁[1])`; otherwise `Same(ε)`.
Only alternatives that fix ι differ from the element, so the `indexedMap` row gives
`Lst(π₁, kept, [1, 998], …)`; the second arm is `Same(π₁)`. At `ρ.rows`:

```
key SwapRows    indexed    node ρ; node ρ.rows ⟨kept⟩; value ρ.rows[1]; value ρ.rows[998]
```

— the exact edit research 60 §5.4 asked for, which R5 turns into two row patches. For R4 the
two `value` writes conflict with a row's `ρ.rows[*].label` by may-coincidence (§2.5: `[1]` and
`[*]`), so a positional `For`'s rows are marked and rows 1 and 998 repaint; a keyed `For`'s
move with their items. `Update`'s guard is `Int.mod i 10 == 0`: no index fact, so `[*]` with
the element's write `{ label }`:

```
key Update    structural    node ρ; node ρ.rows ⟨kept⟩; node ρ.rows[*]; value ρ.rows[*].label
```

which is what it is — the rows' identity is kept and a tenth of their labels change; a row's
`label` hole compares, the `class` hole (reading `ρ.selected` and the row's id) does not run.
The domain does not capture residues, and this document recommends against adding them: the
compare per row is the floor research 58 §4 (R1) accepts, and a residue step would buy the one
benchmark operation and nothing in an application.

### 10.5 TodoMVC — `List.map` with an `if` on the id

```
Toggle id → changed model (List.map model.todos λt → if t.id == id then { t | completed = not t.completed } else t)
changed model todos = ( { model | todos = todos }, save todos )
```

The callback is `Alt([ Rec(ε, { completed ↦ Fresh }), Same(ε) ])` — the `if` is on a value,
not a tag, so no fact — not identity; the `map` row gives `Lst(ρ.todos, kept, *, …)`;
`changed`'s summary places it at `.todos`:

```
key Toggle    structural    node ρ; node ρ.todos ⟨kept⟩; node ρ.todos[*]; value ρ.todos[*].completed
```

The row's `title` hole does not run; its `completed` holes compare, one per row, until R5's
identity-preserving map and diff make it one per changed row. `Destroy id` is
`List.filter`'s row: `value ρ.todos ⟨removeSome⟩`, R5's third item. Both are what research 61
§4.2 counted by hand.

## 11. Prior art, and exactly what is taken from each

- **Abstract interpretation** — Cousot, P. & Cousot, R., *Abstract interpretation: a unified
  lattice model for static analysis of programs by construction or approximation of fixpoints*,
  POPL 1977. The frame of §3 and §5: a concrete semantics, an abstract domain with a
  concretisation, monotone transfer functions, and fixpoints by Kleene iteration whose
  termination comes from finite height or a widening. Taken whole; the caps of §6.1 are the
  widening, applied as the paper's §8 allows (any operator that bounds the chain is one).
- **Interprocedural summaries** — Sharir, M. & Pnueli, A., *Two approaches to interprocedural
  data flow analysis*, in Muchnick & Jones (eds.), *Program Flow Analysis*, 1981. The
  **functional approach**: a procedure's summary as a function from input abstract value to
  output, applied at each call; the alternative (call strings) is not used. §4.1–§4.2 are that
  approach with summaries as symbolic terms and application as substitution. **IFDS** — Reps,
  T., Horwitz, S. & Sagiv, M., *Precise interprocedural dataflow analysis via graph
  reachability*, POPL 1995 — is the same approach for distributive problems over finite sets;
  write sets with `node`/`value` kinds over interned paths are such a set, and §4.3's
  callee-first fixpoint is IFDS's exhaustive tabulation restricted to summaries. IFDS's
  call-site specific summary edges are what the per-call-site treatment of lambdas (§4.2)
  corresponds to.
- **k-limited access paths** — Jones, N. D. & Muchnick, S. S., *Flow analysis and optimization
  of LISP-like structures*, POPL 1979. The k-limit of §2.2 and its soundness argument (a
  truncated path stands for every extension) are theirs; the `node`/`value` distinction is not,
  and is what an immutable language with identity-preserving update adds.
- **Path sensitivity on variants** — the tag facts of §3.2 are the standard "refinement by
  pattern match" of typed functional languages, as in GHC's case-of-known-constructor and the
  occurrence typing of Tobin-Hochstadt & Felleisen (*Logical types for untyped languages*, ICFP
  2010), restricted to constructor tags on paths. Nothing beyond tags is tracked, by design.
- **The incremental lambda calculus** — Cai, Y., Giarrusso, P. G., Rendel, T. & Ostermann, K.,
  *A theory of changes for higher-order languages*, PLDI 2014. The write set is a *change
  description* in their sense — a value in a change structure over the model's type — and a
  function summary could be the function's *derivative*. This document does not take the
  derivative: because beni's values are immutable and update is identity-preserving, the
  *result as a term over the old model* carries the change for free (§3.4 reads it off), and a
  derivative would add the machinery for change composition the renderer never needs. What is
  taken is the discipline that the change of a composite is composed from the changes of its
  parts, and that `nil` changes (`Same`) must be first-class.
- **Svelte 3's `$$invalidate`** — the compiler injected an invalidation at every assignment to a
  component's variables and guarded each DOM write with a per-component dirty bitmask (research
  58 §3.3, from svelte.dev's own account). It was a write-set analysis, and it was **unsound in
  the presence of aliased mutation**: an assignment through an alias in another file
  (`obj.x = 1` in a helper) invalidated nothing, so the screen could be stale. The analysis here
  cannot have that hole: beni has no mutation (§5.4, item 1), so every change is a *construction*
  the analysis sees, and a call it cannot see through is `Fresh`, which marks rather than
  omits. The second difference is the one research 58 §3.3 draws: Svelte's mask *decided*
  "unchanged"; here the set decides "possibly changed" and a comparison decides the rest, so an
  analysis error can cost a comparison and never a wrong page.

## 12. Open choices for the owner

Each with a recommendation; none blocks the read-only pass, which can be built with the
recommended values and re-run under others.

- **O1 — k = 8**, counted from the program's model root, with reads anchored and cut the same
  way (§2.2). Recommended: 8. The alternative, slice B's 4, cuts Conduit's pages at their
  status variants and loses the same-variant precision this slice exists for.
- **O2 — the caps** A = 16 (plain `Alt`s only), D = 8, I = 4, S = 4 096 (every term),
  W = 2²⁰ (work per summary and per key), L = 256 (§6.1). Recommended as stated; each is a top,
  never an error, and the dump marks when one fires, so they can be moved on evidence. W is the
  one that bounds the pass; the others name the shapes that reach it. W counts node visits only
  (§6.1, N6): the bound it gives is `(functions + L) · W · O(S)` steps, which is a bound and
  not a speed, and the fixture that reaches it runs under a hidden test-only `--writes-work`,
  never a raised test budget.
- **O8 — what R3 may bake** (§9.1): only a hole that is exactly a model path whose `init` value
  is a string literal. Recommended as stated; widening to integer literals needs the backend's
  number printing named as the evaluator, and is a later amendment.
- **O3 — no positions in `Dict` or `Set`** (§2.6). Recommended: none now. Conduit and research
  61's corpus hold no dict in a model that a view reads by key; a `Dict` step (`{key}`) can be
  added later without renumbering anything.
- **O4 — where core's rows live** (§3.7): a table in the compiler, each row beside its cited
  guarantee and fixture, against an annotation in `core/`'s source. Recommended: the table.
  Rule 6 makes `core/` privileged, but a row is a claim *about* a sibling's JavaScript that the
  compiler relies on, and the compiler is where every such claim (the identity list, the
  `foreign` arity check) already lives.
- **O5 — keys by model variant as well as message.** `GotHomeMsg · X` writes nothing when the
  page is not `Home`; a handler keyed by `(message key, model tag)` could skip the marks. Not
  recommended now: the handler runs `update`'s arm and can test what ran (research 58 §4, R1),
  and the marks it would save are the ones a `node ρ` write makes, which are few.
- **O6 — the dump's name**, `writes` (§8.1). Recommended as is.
- **O7 — a requirement to name in `backend.md` §9**: that the analysis is a second consumer of
  `language.md` §11.12's identity promise, beside the renderer, so that a future pass that
  weighs breaking it sees both (§5.4, item 2). Recommended: one sentence there when R3 lands.

*Amendments go below this line, dated, without renumbering.*

### *Amended 2026-10-08 (the owner):* the recommendations are taken; the limits, in plain words

The owner took every recommendation in §12 as written (O1–O8). This section says what each limit
means for someone writing a beni program. **No limit can make a page wrong.** When a program
reaches one, the analysis assumes more may have changed than really did. The page then does
today's work for that message, checking the affected parts of the view and writing only what
differs. It is slower, never stale.

- **A model nested more than 8 levels deep** (O1). A change deeper than eight steps from the top
  of the model (page → form → section → field → …) is treated as "everything below the eighth
  step may have changed". The view parts reading anywhere under it re-check on that message.
  Conduit's deepest paths are about nine steps, and only those last steps are affected.
- **A very large or tangled `update`** (O2). The analysis does a bounded amount of work per
  message. The things that reach the bound are:
  - a single `if`/`case` chain with more than 16 alternatives that isn't a `case` on a type's
    constructors (a `case` over constructors has no limit);
  - helper calls nested more than 8 deep inside `update`;
  - recursion over the model that doesn't settle in 4 rounds;
  - an expression of more than 4 096 parts;
  - a function or message whose analysis exceeds the work budget;
  - more than 256 distinct messages under one split.

  A message that reaches any of them is treated as "may change everything", which is today's
  behaviour. `beni dump --stage=writes` says which limit fired, so a slow message can be found.
- **What goes straight into the HTML template** (O8). Only a view value that is exactly a model
  field whose `init` is a plain, non-empty string, with no `&`, `<`, `>` or quotes, shown under
  an ordinary element (`div`, `span`, `p`, a heading, `li`, `a`, `button`, `label`, a table
  cell, …). Everything else that never changes is written once when the page mounts, and is
  never checked again. Numbers aren't baked yet.
- **Dictionaries and sets** (O3). A change to one key of a `Dict` or `Set` counts as a change to
  the whole collection. Every view part reading that dictionary re-checks on that message.
- **The model in the message's page** (O5). A message meant for one page that arrives while
  another is showing still marks the parts its `update` arm could have touched. That costs a
  few comparisons and changes nothing on screen.
- **Programs the pass doesn't recognise.** A program whose `update` is not a plain function
  reachable from `main` gets no analysis: every message is "may change everything" and every
  view value is dynamic. One example is an `update` wrapped by a helper the compiler can't see
  through.
- **`foreign` and `Js` calls** return values the analysis knows nothing about, so whatever they
  produce counts as changed.

The dump's name (O6) is `writes`; core functions' rules live in a table in the compiler (O4);
`backend.md` §9 gets its sentence when R3 lands (O7).

**Checking the "never wrong" claim.** Every consumer keeps the run-time comparison and the
full-render fallback (§9). Beyond the fixtures in §8.3, `plans/compile-away.md` §4 sends
adversarial agents to write beni pages that try to make a page show something the model doesn't
hold.

### *Amended 2026-10-09 (the read-only pass, as built; research 63):* what building it settled

The pass is `src/writes/Writes.zig`, the core table `src/writes/Core.zig` (O4), the dump
`src/dump/writes.zig`; its fixtures are `tests/corpus/writes/`, and the gate (§8.2) is
`writes/Conduit/`, 90 of 91 leaf keys bounded. It runs only for `beni dump --stage=writes`: nothing
reads it, so no build runs it and no emitted byte changed. Building it settled the following, each
a resolution of a place where this document was ambiguous or could not give its own examples;
research 63 §5 has the evidence for each.

1. **Depth (§3.1, C1).** A keyed `Alt` is not a level of depth, as it is exempt from A; a plain
   one is. The cut is applied top-down to every finished term — a summary, a call's value, a key's
   result — so that what is cut is the part below level k and never the root. Read the other way,
   Conduit's `GotHomeMsg · GotFeedMsg · CompletedFavorite · Ok` (nine levels with its keyed `Alt`s)
   was `value ρ`.
2. **The join a fixpoint climbs (§3.1, §4.3).** A plain `Alt` is kept in a normal form: an
   alternative that is itself a plain `Alt` on the same scrutinee (or on none) is replaced by its
   alternatives under both sets of facts, ⊥ joins as nothing, and equal alternatives are one.
   Without it every round of `bumpTimes` nested the last and no recursion settled before I.
3. **A record update of an `Alt` (§3.3).** `{ r | f = e }` with `⟦r⟧` an `Alt` is the `Alt` of the
   updates of its alternatives, as `proj` of an `Alt` already is. It is exact; the `base = none`
   rule wrote every field of the third review's own one-split-per-path fixture.
4. **`[]` placed (§3.4).** `Lst(none, clear)` at `p` is `value p ⟨clear⟩`, as §2.6 and §10.3
   print it; `clear` promises an empty list whatever the base.
5. **The type at a placement path (B2, N7).** "Every other field of the type" is read from
   `update`'s annotation, through aliases, constructor arguments and `List`'s parameter; when
   `update` has none, the write is `value p`.
6. **The dump's `literal` (§8.1, §8.3 items 5 and 16).** A hole is `literal` when §9.1 lets R3
   bake it (exactly a model path whose `init` value is a plain string, or an empty read set and a
   plain string literal; alone; under an allowlisted parent), not merely when its reads are literal
   at `init`. Items 5 and 16 require it; §8.1's sentence is superseded.
7. **A hole is a source position (§3.6, §8.1).** Its reads are the union over every call that
   reaches it, each the dependencies of the hole's value with the program's own functions inlined
   at their calls; a template is per position, so a consumer can bake or mount only what every call
   agrees on. (§8.1's example counts research 62's 507 call sites; Conduit has 145 positions.) An
   attribute with a value — braced or interpolated — is a hole; an event binding is not; a hole in
   `core/` or a platform is not printed.
8. **Key names.** The constructors along a key's path are printed even where no `case` split them
   (a single-constructor wrapper: `GotPageMsg · M1`); a program whose message is never split has one
   key, `(any)`; an unrecognised program prints its declaration, `program <unrecognised>
   (Main.main)`; a program mounted by `Browser.programs`, `Browser.mountAt` or a top-level value
   holding the call is recognised and named by that declaration.
9. **Classes and research 61 (§8.1, §8.2).** §8.1's classes stand: `value ρ` is `*` whatever its
   tag, and `⟨replaced⟩` is indexed. They name some sets differently from research 61's prototype
   (a root write of an `Int` or `List` model; a list replaced), which §8.2's "no coarser on every
   constructor" did not foresee: the comparison is of write sets, and on research 61's corpus no
   write set is coarser (research 63 §3).
10. **The W fixture (§8.3 item 15).** Shared terms and the normal form of item 2 make C1's chain a
    few hundred visits, below `--writes-work=4096`; the fixture writes the chain in `update` over
    the model under `--writes-work=256`. A cap that fires in a summary is printed for I as well as
    W and S.
11. **Not built, coarse and sound.** A method call whose evidence is a `where` parameter is `Fresh`
    rather than an application node (§3.3, *Static dispatch*); recursion is found on demand from
    `update`'s walk rather than from a precomputed call graph (the order is the program's text, so
    §7 holds), and a component that does not settle makes every member `Fresh` (§4.3); `diff` skips
    an alternative whose facts contradict its context.

### *Amended 2026-10-09 (review of the read-only pass):* five defects, and what the pass is

The pull request's adversarial review found two unsound rules in the pass, one cap that errored and
one that truncated; each is fixed with a fixture that failed before the fix.

1. **No tag fact at a `[*]` or `[?]` path** (§2.3, §3.2). `[ …init, a, b ]` binds `a` and `b` to
   one path, `ρ.items[?]`: two different elements. A fact about one is no fact about the other, so
   a tag fact is never added, consulted, carried through instantiation or used for a negation at a
   path that holds a `[*]` or `[?]` step; `Γ ⊢ tag(p) = C` there holds only by the
   single-constructor rule. A callback whose result is ⊥ (`Alt([])`) is not "identity" for the
   `map` row. (`writes/UnknownElements`.)
2. **Each program is analysed as if alone** (§7). `diff`'s memo, the summaries, their caps and the
   memoised top-level values are cleared for each program of a dump: a write set depends on the
   program's model type (§3.4's full-record row), so a memo shared with another program could drop
   a field that program does not have. (`writes/TwoPrograms`; `ordering_test.zig` dumps each
   module alone and the two together.)
3. **W in `init` is `init`'s** (§6.1). The keys start with a budget of their own; a program whose
   walk spends W outside every walk that catches it is the top — one key writing `value ρ`, its
   view cut short — and the dump never exits with an error for a cap. (`writes/CapWInit`.)
4. **A view that reaches W says so** (§6.1, §8.1). The program prints `view (cap W)` and every hole
   the walk met reads ρ and is `dynamic`; the hole list of a capped view is not complete, and a
   consumer reads the line as "no hole of this view is known static". (`writes/CapWView`.)
5. **Smaller.** An index symbol (§2.3) is an integer literal or a `Same` of a path rooted at μ, ρ
   or π with no `[*]`/`[?]` step; a computed index (`[i + 1]`, a `foreign`'s result) is `[?]` —
   coarser than §2.3 allows, never wider. `summary` lines are sorted by their text (`ordering_test`
   reverses `writes/CapI`'s two). The core rows apply to `core/` only, never to a platform module
   of the same name. A `case` over an `Alt` scrutinee is a plain `Alt` (it was marked keyed,
   exempting it from A; precision only).

**The pass is single-threaded.** §6.3 and §7 describe summaries computed per module on the
checker's schedule; as built, the whole pass — summaries, keys, `init`, `view` — runs once, on one
thread with the checker's stack, after every module is checked, and summaries are computed on
demand from `update`'s walk. That is deterministic by construction (§7's other bullets hold
unchanged) and costs 4.8 ms on Conduit (research 63 §4); per-module parallelism waits until a
measurement asks for it.

**A capped view's hole list is incomplete** (review of the pass, V1). When the dump prints
`view (cap W)`, the holes it lists read ρ and are dynamic, but holes the walk never reached are
not listed at all. A consumer must treat `view (cap W)` as "the hole list is unavailable" and
keep that program on today's whole-view path. It must never patch only the holes the list names.

### *Amended 2026-10-09 (S0, the direct platform's stats gate):* three reads the pass dropped

Building `browser-direct.md`'s S0 stats found three places where a view hole's anchored reads
(§3.6) left out a model path the hole's value depends on, so that a key writing only that path
did not conflict with the hole: the hole read as `static`, and a consumer would have left the
page showing another model's value. Each is fixed, and `writes/ReadsOfShape` pins all of them
(every one of its holes was `static` before):

1. **A list's shape reads what decided it.** `List.filter`'s predicate, `filterMap`'s callback,
   `sortBy`'s and `sortWith`'s functions, and the counts of `take`, `drop` and `slice` decide
   which elements the result keeps and in what order, so the result reads what they read.
   TodoMVC's `<For each={List.filter model.todos (visible model.filter _)}>` read `ρ.todos`
   alone, and `SetFilter` did not conflict with it; it now reads `ρ.filter` and
   `ρ.todos[*].completed` too. A non-`kept` list term carries those reads as one `Fresh`
   element; `diff` never looks at an element of a list whose edit is not `kept` (§3.4: the
   write is `value p ⟨tag⟩`), so no write set moves.
2. **An element read through a model index reads the index.** `List.get model.rows model.sel`
   reads `ρ.rows[model.sel]`, and that path's index is itself a read of `ρ.sel`, which the
   anchor now adds (§3.6): `Select` conflicts with the hole.
3. **An element read through a computed index reads what the index read.** `List.get
   model.rows (model.sel + 1)` is `ρ.rows[?]` (§2.3, as amended by the review), and is now
   `Fresh` of `ρ.rows[?]` and of the index's reads.

None of the three changes a write set; on the corpus only TodoMVC's holes move (they gain
`ρ.filter` and `ρ.todos[*].completed`). Research 64 has the context.

### *Amended 2026-10-09 (the owner): tag reads*

The S0 stats gate (research 64 §4) found Conduit's header reading the whole model. The header
shows the session through `toSession model`, a `case` over the page variant, and since A6 an
`Alt`'s anchors include its scrutinee's: a read of ρ. A read of ρ conflicts with every `node ρ`
(§2.5), and every page key writes one, so every key marked the header. What the `case` reads of ρ
is **which constructor** it holds, and that is exactly what a `node` write keeps. The owner
approved telling the two apart. This amendment adds a second kind of read; nothing about writes
changes.

**1. The read kind.** An anchored read (§3.6) is either a **value read** of a path `r`, as
before — it sees `M@r` and everything below it — or a **tag read** of a path `p`, written
`tag p`: it sees only which constructor `M@p` has. A tag read of `p` *sees a change* in
`(M, M')` when `M@p` and `M'@p` have different tags or `p` is defined in one and not the other
(§1.3). Tag reads arise from pattern matching, and only there:

- **A `case`'s scrutiny.** A `case` whose scrutinee is not an `Alt` reads what matching each
  arm's pattern against the scrutinee's abstract value reads, over **every** arm (an arm the
  facts skip included, which only adds reads): a constructor pattern on `Same(p)`, at a type of
  two or more constructors, reads `tag p`, and its sub-patterns read, by this same rule, at
  `p.C#i`; at a type of one constructor it reads nothing at `p` (the single-constructor rule:
  the tag cannot change) and its sub-patterns are read as before. A tuple pattern reads its
  components'; a variable, wildcard, unit or record pattern reads nothing — a variable that is
  used is read where it is used, as every local is. A **literal** or **list** pattern reads the
  value it meets **whole** (it tests a string, a number, a length, not a tag). A constructor
  pattern against a `Con` reads nothing at that level, since the constructor is known, and
  reads its parts by the same rule. Against anything else — `Fresh`, an `Alt`, a value the
  k-limit cut (§2.2) — a pattern reads that value's dependencies whole.
- **A tag fact's path.** A6's "the path of every tag fact of every alternative" is a tag read:
  a fact `tag(p) = C` or `tag(p) ≠ S` (§3.2) holds or fails on the constructor at `p` and on
  nothing else.

So for a `case`, A6's anchor is: **the pattern reads above, the tag reads of the alternatives'
facts, and every alternative's anchors**, and `deps(Alt(s, alts)) = reads(patterns, s) ∪
tag(paths(Γᵢ)) ∪ ⋃ deps(aᵢ)`. For every other `Alt` — a `case` whose scrutinee is itself an
`Alt` (a value chosen by control flow, such as `toSession model` matched by `Session.viewer`),
an `if` over a value that is not a path, a join of summaries, `List.head`'s `Maybe` — A6 stands
unchanged: the scrutinee's dependencies, read whole, because what chose there is not a pattern
on a path. In a summary (§4.1) a tag read `tag πᵢ.s` is a term like any other: instantiation
(§4.2) makes it `tag q.s` when the argument projects to `Same(q.s)`, nothing when it projects to
a `Con` (the constructor is known), and the projection's dependencies, whole, otherwise.

**In the dump** (§8.1) a tag read is printed `tag ρ.status`, and sorts right after the path it
names. A tag read of `p` is left out of a hole's list when the same hole has a value read of `p`
or of a prefix of `p`: that read already conflicts with every write the tag read does (below).

**2. The conflict rule.** A tag read `tag p` conflicts with a write set `W` when

> some `value` write `w ∈ W` has `w ⊑̃ p`,

with `⊑̃` §2.1's may-prefix order — a `value` write at `p` or at any prefix of it, list positions
coinciding as §2.5 says. It **never** conflicts with a `node` write, and never with a write
strictly below `p`. Value reads keep §2.5's rule. Write by write, what that means:

| write | conflicts with `tag p` | why |
|---|---|---|
| `value p` (a `Con` whose tag `Γ` does not know, a `Lit`, a nullary constructor, `Same(q ≠ p)`, `Fresh`, `Fun`, a `Rec` of another base) | yes | the constructor may be another |
| `value w`, `w` a proper prefix of `p` (a record replaced above, `value ρ` of a page switch or of cap W) | yes | everything below `w`, the tag at `p` included, may be new — or `p` may no longer be defined |
| a list edit, `value l ⟨append⟩ … ⟨replaced⟩`, `l ⊏ p` | yes, a `value` write at a prefix | the elements' positions, hence what `l[κ]` names, may move |
| an element write `value l[κ]`, `value l[*]`, `value l[?]`, `p = l[κ'].s` | yes when `[κ]` may coincide with `[κ']` | the element at that position may have another constructor |
| the k-cut: a write below depth k, `value` at its k-prefix (§2.2) | yes when that prefix is `⊑̃ p` | a cut write is a `value` write |
| a cap: `Fresh` where it lands (A, S, D, I), `value ρ` for a key past W (§6.1) | yes, as a `value` write | the top of the lattice |
| a join: `node` and `value` at one path join to `value` (§2.4) | yes | the join is a `value` write |
| `node p` | no | only a rebuild with the same constructor writes it (item 3) |
| `node l ⟨kept⟩`, `l ⊏ p` | no | length and order are kept; each element write is an entry of its own (B7), and is in the rows above |
| any write strictly below `p` | no | §2.4's invariant puts `node` or `value` at `p`, and those rows decide |

**3. Soundness.** §5.2's conflict lemma, extended: *if the constructor at `p` differs between `M`
and `M'`, or `p` is defined in only one of them, then some `value` write `w ∈ writes(κ)` has
`w ⊑̃ p`.* A tag read is made only at a path of a custom type of two or more constructors
(item 1), and positions are read concretely, as A3–A4's proof reads them:

- *The constructor at `p` differs.* Then `M'@p` is not `M@p`, so `p` is changed and §1.3 covers
  it: a `value` write `w ⊑ p`, which is the claim, or `node p ∈ W` (the third clause, a path
  longer than k, cannot hold: a tag read is never at a cut path, item 6). **`node p` keeps the
  constructor.** `diff` (§3.4) writes `node p` in five rows and the prefix closure. `Rec`, the
  full-record `Rec`, `Tup` and `Lst … ⟨kept⟩` are rows for a record, a tuple and a list — not a
  custom type, so never at a path a tag read names. The `Con` row writes `node p` only under
  `Γ ⊢ tag(p) = C` for the very constructor `C` it builds; `Γ` holds of `M` (§5.2's claim), so
  `M@p` has tag `C` — by a fact, by negation leaving `C`, or because `C` is the type's only
  constructor — and so does the value placed. The prefix closure puts `node q` only at a proper
  prefix of a written path, and `diff` reaches a path below `q` only by descending through `q`
  from one of those rows in the same alternative (`diffChild`), or by the `kept` row's rebasing
  of writes the same rows produced at the root εⱼ, whose facts are the element's own; so every
  `node` the closure adds is one a row already wrote. Joins only raise `node` to `value`, and
  every cap and cut writes `value`. So `node p` with a changed constructor is impossible, and a
  `value` write `w ⊑ p` exists.
- *`p` is defined in only one model.* Some step of `p` cannot be followed in the other: a
  constructor step `q.C#i ⊑ p` where the tag at `q` differs, or a list step `l[κ] ⊑ p` out of
  range in one. The first is the case above at `q`, a path of a custom type of several
  constructors: a `value` write `w ⊑ q ⊑ p`. The second changes `l`'s length, which no `node`
  write at a list path allows (`⟨kept⟩` keeps it), and every other write at `l` is `value`: so
  `value w ⊑ l ⊑ p`.

So every write that can change a constructor is a `value` write at or above it, which the tag
read conflicts with; and a write strictly below `p`, or a `node` write anywhere, cannot change
it. Pattern reads are sound for the reason A6's anchors are: the arm that ran was chosen by the
tags its pattern tests, the values its literal and list sub-patterns test, and nothing else
(§5.2's `case`), and each of those is read; what the arm then computes is its alternative's
anchors, read as before.

**4. With A6** (control dependence): A6 is refined, not withdrawn. Every path A6 anchors is still
anchored; the scrutinee of a `case` on a path and the facts' paths are now tag reads where only
the tag decided, and value reads where more did. `label = if model.on then "On" else "Off"`
reads `tag ρ.on` (`Bool` is a type of two constructors): `Toggle`'s `value ρ.on` still
conflicts, and a hole reading `tag ρ.on` with nothing writing `ρ.on` is still `static`, never
`literal` (§9.1: it is not a path expression). A `case` on a value that is not a path keeps A6's
whole read, and so does every `Alt` no pattern made — which is why `Session.viewer (toSession
model)` reads each page's session whole, and sign-in, which replaces it, reaches the header.

**5. With A1, A2 and N1** (refutable patterns): a `case` on a nested path reads the tag at each
path it tests — `Loaded (Just x)` reads `tag ρ.status` and `tag ρ.status.Loaded#0` — and a
literal sub-pattern reads its value whole: `Loaded (Named "")` reads
`ρ.status.Loaded#0.Named#0`, so renaming, which keeps both constructors, still reaches the hole.
Arms are read whether or not §3.2 or N1 skips them, and negation facts, which come only from
single-path tests (A1–A2), are tag reads like positive ones. Nothing about which facts an arm
gets changes.

**6. With the k-limit and the caps.** A tag goes no deeper than its path, so `tag p` is
represented for every represented `p`, `|p| = k` included. A path past the cut is not
represented (§2.2): a pattern that tests it meets a `Fresh` of the k-prefix and reads that
prefix **whole** — **a cut path is a whole-value read, never a tag read** — and a summary's tag
read rebased past k (§4.2, §3.6's εⱼ anchors) is cut to its k-prefix and read whole. A cap's
`Fresh` (A, S) carries every read of what it replaced, tag reads included, which are reads
only; a view past W reads ρ whole (§6.1, as amended).

**7. What R3 and the direct platform may conclude.** For **R3** (§9.1): a hole whose tag reads
meet no `value` write at or above their paths, and whose value reads conflict with nothing, is
`static` — it shows the same thing for the page's life, by §1.2 with this conflict rule — and
R3 writes it once at mount. A tag read never makes a hole `literal`: baking stays the exact-path
rule of B5. For the **direct platform**'s handlers (`browser-direct.md`, R4 §9.2): a key whose
writes at and above `p` are all `node` need not mark a group whose read at `p` is a tag read, and
a key with a `value` write at or above it must. Nothing else changes at run time: a marked group
still compares before it writes (§9.2), and a `*` key still runs `patchAll`. A tag read is a
claim about what decides the group's *choice*; what the chosen arm shows is read by its own
paths, so a group's code may read below `p`, and those reads are in its set.

Fixtures, each failing before this amendment: `writes/TagHeader/` (Conduit's header in small:
typing leaves it `static`; navigation through a helper and sign-in make it `dynamic`),
`writes/TagSwitchHelper` (a page switch joined in a helper), `writes/TagNested` (a nested
variant), `writes/TagRefutable` (a literal sub-pattern), `writes/TagAbove` (a `value` write two
levels above), `writes/TagListElement` (an element's tag, `[i]` against `[*]`) and
`writes/TagCut` (a tag read at depth k, a whole read past it). Each but the last has a hole the
rule keeps `dynamic` and one it makes `static`. Every existing `writes/` golden was re-checked:
no hole changes class; reads gain `tag` where only a tag decided (A6's two fixtures,
`SameVariant`, `ReadsOfShape`, `N2Toggle`, TodoMVC, `Pages`, Conduit), `StatsSites` loses a read
of a type of one constructor, `Pages` loses a tag read a whole read covers, and Conduit's and
`SameVariant`'s `pairs` fall. Research 64's addendum has the gate's numbers.

*Added after the soundness review of the same day.* Item 3's load-bearing step is checked in the
pass under runtime safety: `diff` descends through a constructor step only where it has written
`node p` under `Γ ⊢ tag(p) = C`, and the prefix closure never adds a `node` directly above a
constructor step. Either check fails a build that compiles the pass with safety on, so every
corpus program the gates dump is checked. Four more fixtures pin paths the argument relies on.
`writes/TagThroughParameter` covers `Maybe.map`'s summary, a `tag π₁` instantiated and a lambda
matching on its argument; it failed first. `writes/TagTuple` covers a tuple scrutinee with a
literal component and with a known constructor; it failed first. `writes/TagLastElement`
covers `[ …init, last ]`'s `tag ρ.items[?]` against `List.set` at a computed index. The list
pattern's whole read covers the tag read, and the hole was `dynamic` before and after; only the
printed reads changed. `writes/TagEquality` checks that a derived `==` reads the whole value; it
is a regression guard and passed before.

### *Amended 2026-10-09 (the owner): O8 widened — what is baked*

Kill criterion 3 of `browser-direct.md` fired on bytes at S1 (research 66 §3): a hole no key
writes but §9.1 would not bake was written by mount code, about 3.5 B a hole. The owner widened
O8, before S1 merges. §9.1's rule now reads: a static hole is **baked** — its value written into
the template, with no code — when its expression is exactly a model path `p` (`tree.pathOf`),
`init` gives `p` a value the template can hold exactly, and the hole is either a **text hole**
standing alone under an allowlisted parent (unchanged: the parent allowlist and the *alone* rule
stand, so no text sits directly in `table`, `tr`, `select` and the rest) or an **attribute**. A
text hole whose expression is a string literal and reads nothing is baked as before. What the
template can hold exactly:

- **A `String`**, any string but one holding NUL (which the HTML parser replaces with U+FFFD).
  The lowering escapes what the parser would read as markup: in text `&`, `<` and a carriage
  return (`&amp;`, `&lt;`, `&#13;`); in an attribute also `"`, quoting the value where it holds
  whitespace, a quote, `` ` ``, `=`, `<`, `>` or ends in `/` (`dom`'s `bakeAttribute`, the same
  escaping a constant attribute gets). *Plain* (N4) is withdrawn: escaping makes the bytes the
  page shows the bytes `init` gave.
- **The empty string, as an attribute value only.** A text hole's node exists, empty, when the
  mount writes `""`; a template holding no text there has no node, so the page's structure would
  differ. An empty text hole stays mount code.
- **An `Int` whose magnitude is at most 2⁵³**, printed in decimal (a negative literal, which is
  `Basics.negate` of one, included; the pass folds it to a literal, §3.5). Every integer in that
  range is a double exactly, and JavaScript's `Number`-to-string conversion prints such a double
  as exactly its decimal digits, with no exponent below 10²¹ and `-0` as `0`, so the page shows
  what the mount's `String(n)` would. An `Int` past 2⁵³ is not baked: the literal's digits and the
  double's are not the same.
- **Not a `Float`**, a `Char`, a `Bool` or anything else: printing them exactly would need §9.1's
  bit-exact evaluator, which this amendment does not build.

An attribute is baked only where the template writes it as text: not a property, not `raw`, not
`stateful`, not a namespaced name (written with `setAttributeNS`); a URL attribute's text goes
through the same check a constant URL does, so a `javascript:` URL is baked as `""` and one the
check cannot decide without Unicode's whitespace stays mount code. `beni dump --stage=writes`
prints such holes `literal`. Fixtures: `browser/direct/BakedValues` and `emit/direct/BakedValues`
(an `Int`, a negative one, a string with `<&"'` in text and in an attribute, an `Int` attribute,
an empty attribute, a `javascript:` URL baked; an `Int` past 2⁵³, a `Float` and an empty text
not); `writes/InitLiteral`'s golden moves (`note`'s `&` and `count`'s `Int` are now `literal`).

### *Amended 2026-10-09 (PR #36's review): quoting a baked attribute*

O8 widened's attribute escaping left a value unquoted unless it held space, tab, LF, CR, a quote,
`` ` ``, `=`, `<` or `>`, or ended in `/`. The HTML standard's unquoted-attribute-value state also
ends the value at **form feed (U+000C)**, so `data-ff=a<FF>b` was the value `a` and a second
attribute `b`. The rule is now that state's set, in full: a value is quoted when it holds tab,
LF, FF or space (which end it), `>` (which ends the tag), `"`, `'`, `<`, `=` or `` ` `` (parse
errors there), or CR (LF after preprocessing; escaped as `&#13;` either way), or ends in `/`; `&`
is escaped quoted or not, and NUL, replaced by the parser quoted or not, is never baked. Quoting
every value instead was measured on the release bundles (terser, then brotli 11). On the holes
sweep, whose quoted values are its baked `class` attributes, it moved 10, 1 000 and 10 000 holes
by 0, −2 and 0 B, for 10% more raw template at 10 000. The width sweep bakes no attribute; quoting
its four constants moved 4, 16 and 64 by +1, +2 and −48 B, which is brotli's context at that size
rather than a property of quoting. Quoting constants too would change the template a constant
attribute gets on `browser`, whose output stays byte-identical, and quoting only baked values
would put two rules in one template, so the standard's set stays the rule. Fixture:
`browser/direct/BakedQuoting`, one attribute to each character.

### *Amended 2026-10-09 (the direct platform's S2):* which `[*]` is a row's own

§3.6 anchors a read of a `For` row's item to the list's `[*]`: a row's `{row.label}` reads
`ρ.rows[*].label`. So does a read the row makes of the whole list — `List.map model.rows .label`
inside the row, whose callback's root εⱼ is anchored to the same `[*]` (§3.7). The two mean
different things to an edit script (`browser-direct.md` §6.2): a write at `ρ.rows[k].label`
changes the first only in row `k`, the second in every row. A consumer that visits only row `k`
must know which it has, so a hole's anchored read now says it.

- **The row's item is a root of its own.** The view walk binds a `For` row's item to a fresh
  root ε_row whose base is `p[*]` (`p` the list's path, or its dependencies for a derived
  list), as a callback's element root is, instead of to `Same(p[*])`. Anchoring is unchanged
  (§3.6: ε_row rebases to `p[*]`), so every read set, every class, every dump line and every
  write set stays as it was; `writes/` goldens do not move.
- **A read's bound prefix.** Anchoring a hole's read also gives the longest prefix of the
  anchored path that came through enclosing rows' item roots: through ε_row, the whole base
  `p[*]` is bound, and so is whatever the base's own anchoring bound; through a callback's
  εⱼ, its base's bound prefix and nothing of the `[*]` εⱼ adds; through ρ, nothing. A hole
  whose path is read both ways keeps the shorter prefix. A row of list `p` may be visited alone
  for a write at `p[κ]…` exactly for its reads whose bound prefix reaches `p[*]`; every other
  read is the whole list's, and a write it conflicts with visits every row.
- **Soundness.** A read bound through `p[*]` is computed from the row's item and from paths
  outside the list; the row's item at position `j` is `L'[j]`, so a write whose path at the
  list's step is `[κ]` changes it only where `κ = j` — at row `κ` — and a write that does not
  pass through `p` cannot change it unless it is a `value` write at or above `p`, which is the
  list's own edit (its rows made again) and not a row visit's business. A read not bound is
  conflict-checked against every write as §2.5 says, and visits every row.

*As built:* the bound prefix is kept as a depth — how many enclosing rows a read came through the
item root of (`Hole.bound`, beside `Hole.reads`) — and the dump does not print it, so no `writes/`
golden moved. Fixture: `browser/direct/RowReadsList` (a row showing its label and every label of
the list; a label written at one index is shown by every row, which the development verify mode
reported at the first click when every `[*]` was taken for the row's own).

### *Amended 2026-10-10 (the direct platform's S3):* a hole's facts per call

The view walk (§3.6) walks a helper's markup once per call, with the call's arguments, and records
its holes by their position — so a hole of a helper called twice holds the union of what both
calls read, which is what the dump prints and what every count of §8 and of the stats gate is
made of. A consumer that writes the helper's markup in place at each call (`browser-direct.md`'s
S3 amendment) has one copy of the hole per call, and each copy reads only what its own call reads.
So the pass now also records every hole **per call path**: the chain of markup holes and component
nodes whose evaluation reached it, outermost first — empty for a hole of `view`'s own markup, one
entry for a helper's hole called from it, two for a helper's helper — with the same facts per path
that a hole has: its anchored reads and their bound depths, its innermost `For` (a hole of the
same path), its row path, its key paths, an `each` hole's path and K3's rows.

- **Nothing printed moves.** The facts by position are what they were, and the dump, the gate and
  the stats gate read only them; the facts per path are the consumer's.
- **Baking per path.** §9.1's literal rule is read per visit: a path whose one visit shows a
  literal — a string literal, as before, or now any literal term the walk computed, an argument
  `"Create 1,000 rows"` or `1` given to the helper's parameter — bakes that literal by §9.1's text
  rule (a text hole alone under an allowlisted parent, or an attribute; a string with no NUL, an
  `Int` within 2⁵³), as the facts by position bake an `init` literal.
- **Soundness.** Each path's facts are those of a subset of the visits: the union over every path
  is the facts by position, so a read a path's copy makes is in its path's reads, and a conflict
  the facts by position find for one copy is found by that copy's path. A consumer that writes the
  call in place evaluates exactly that call's arguments in that copy, so the copy's value is what
  its path's visit computed. A path is never shared by two calls: each entry is a node of one
  module's markup, and the walk enters each call once per visit of its node.


### *Amended 2026-10-13 (the direct platform's S4):* a `let`'s facts per call

The direct platform computes a constant `let` of `view` that only markup reads once per key whose
writes conflict with what it reads (`browser-direct.md` §5.4), so the pass records that read set,
as it records a hole's (§3.6) and once per call path (*a hole's facts per call*): in view mode, for
the app's modules, every `let_def` with no parameters the walk evaluates adds the anchors of its
value's term to an entry keyed by its module, its value's instruction and the call path, kept apart
from the holes (`Program.vlets`) so that nothing printed moves. The consumer numbers their read
sets with the holes' (`boundary.md` §9.4.6, version 1.10's `programLet`); a view cut short reads
ρ for them as for every hole. Soundness is a hole's: a value that reads the `let` reads its term, so
its anchors are in the hole's read set too, and a key that changes the `let`'s value conflicts with
both.


### *Amended 2026-10-13 (the direct platform's S4 review):* a `Show`'s arms, and a handler's reads

Two read sets the pass under-recorded, each found by a page that went stale on `browser-direct`:

- **A `Show`'s arms.** The `Show`'s `each` hole (its `when`) is the direct platform's branch facts
  for the `Show`: what chooses its arm again. Its fallback and its body are its arms, and a body or
  fallback that is a markup value (a lambda computing markup, `Html.text model.status`) is redrawn
  only when the `Show`'s facts conflict. The pass now folds the fallback's term and the body's
  result into that hole too (`browser/direct/ShowValueArms`). It over-calls the arm computation by
  the arms' reads, as an `Alt`'s facts do (§3.6).
- **A handler's reads.** An event item's value is no hole: the direct platform reads a handler's
  arguments when the event fires. But markup that is a value — a `let` holding a button, a value
  slot — holds its handlers' values, made when it is made. The handler's term now joins the markup's
  dependencies (`d`), so a derived value or a value slot holding it is made again when what its
  handler sends changes (`browser/direct/LetMarkupHandler`); no hole is recorded for it. Conduit's
  `writes/` golden widened by exactly those reads.

### *Amended 2026-11-27 (#2729):* a `Show` keyed by identity

A `Show` keyed by identity (`keyed`, `keyed={True}`) remounts its body when its value is another
object (`language.md` §11.18). A runtime may not keep a value that holds a record or a list to
compare it (`boundary.md` §9.4.8), so the pass says instead when the value may be another
object. The `Show`'s edge (*Producer-entry facts*) records a **selector**, as a branch hole's
is (`Hole.selector`): the anchored reads of the `Just`'s payload alone — the value term the body
is applied to, not the `when`'s other reads, its fallback or its body
(`Writes.recordEdgeSelector`). By §1.3, a key whose write set does not conflict with it leaves
the payload the very same object; one whose write set does may make it another, an arm's write
in place included, since the write set is the source's and not the build's. The emitter numbers
it as a group of its own (`Direct.Hole.selector_group`), and `programHole` hands it to the
lowering for a `Show`, though for no other producer (interface 1.45; `browser-inline.md` §8.2,
amended 2026-11-27). A `Show` keyed by a key function records none: its key is primitive-`eq`,
compared by value.

### *Amended 2026-10-14:* subscription conflicts

An effectful program records the anchored reads of its subscriptions result,
including the model values captured by taggers. A key settles subscriptions
when any of those reads conflicts with its model writes. Initial subscriptions
always settle. A computed function or an analysis cap conservatively reads ρ;
a result independent of the model records no reads. These facts are consumed
by the compiled command host, not by the rendering groups, and do not change
any existing key or hole verdict.

### *Amended 2026-10-14:* dispatcher access paths

Constructor tests for dispatch keys follow the complete anchored message path:
constructor arguments, record fields and tuple components. A tag-read marker
is not a value projection. In particular, `UrlChanged url` followed by a case
on `url.fragment` tests the fragment, not the outer message. Such paths use
the normal release record-field names. An event's constructor shortcut applies
only to constructor-only paths; a record or tuple path uses the value dispatcher.

**Nullary methods (2026-10-15).** Static-dispatch-spike.md §1.1's checked-form
invariant applies here: a resolved `x.m` method is an ordinary zero-argument
`method_call`, never a field path. Record `x.f` retains its path and identity.

### *Amended 2026-10-15 (the owner):* parameterised template reads survive lowering

A markup producer's summary preserves the reads of each hole/group as terms
over its parameter roots πᶠᵢ and captured roots. It is not replaced by the
union of all of the producer's arguments just because its result is markup.
At a call, §4.2 substitutes the actual arguments, including projections,
constructed records/tuples, control dependencies and row-item bindings. A
producer calling another producer composes substitutions. An imported
producer has the same contract as a local one; the whole-program consumer
has both checked bodies. Source identity and the call path distinguish two
uses of the same summary, even when their argument types are equal.

A template's holes retain these facts through lowering. For message key κ,
instance I and group G, its predicted visit is

`live(I) && eligibleByEdits(I, κ) && (every(G) || conflict(writes(κ), subst(I, reads(G))))`.

Branch selection, list edits and newly mounted instances retain
browser-direct.md §4.1's ordering and exclusions. A selection change mounts
the new site once; it does not manufacture a second visit. Group identities
include the site/call/instance, not just an interned read set: equal reads at
two sites predict two visits. A renderer's necessary source-order group
merge retains the union of the merged reads explicitly in its plan. A
read-set identifier alone is not an instance identifier.

Dynamic markup whose producer cannot be resolved retains an explicit
fallback boundary and reason in the consumer plan. Its conservative subtree
cost is stated in browser-direct.md's amendment of the same date. A known
producer's function, module or return shape is not a fallback reason. The
consumer cannot broaden write sets, relabel actual visits, or change the
summary prediction to excuse a less precise lowering. Development verification
compares the independently predicted and observed visits on every direct
page, including the paired corpus and fuzz runs.

*Implementation gap found 2026-10-15, before the dependent fix:* the existing
`DocumentHelperBranch` regression exposes an omitted control dependency:
`case model of Open n → page "open" n; Closed n → page "closed" n` records
`page`'s label read as empty on both visits, although switching arms changes
it. Passing an argument through a call does not discharge the active choice's
control dependency. In the view walk, a parameter bound under Γ carries that
Γ with its argument (an `Alt` of one guarded alternative); projections and
nested calls preserve it by §3.6/§4.2. This corrects the missing read, not the
message's write set. Literal text written inside a template and reading no
parameter remains literal. The existing pre-fix runtime golden is the
regression; the writes dump must pin the tag read as well.

*Producer-entry facts, 2026-10-15:* a template's `For`, `Show` or component
operation needs the dependencies of that **whole operation**, including its
row/body captures and event captures, to decide whether to enter it. Its
`each` hole alone describes only the collection, not those captures. The
view walk records these producer-entry facts separately from its ordinary
holes and list-edit facts, per source and call path. Consumers use the entry
fact to reach the operation, then the existing leaf/row facts within it.
This neither widens `each` nor changes message writes or the S0 leaf-pair
statistic. A prefix-only update must enter a helper-owned list even when its
collection is unchanged; `TemplateOwnedRows` pins this distinction.

*Root entry facts and unbound placements, 2026-10-15:* the whole view result
also has an anchored read set. It gates entry to a root value producer or
root branch, independently of the per-hole sets; it is a consumer fact, not
an extra hole in S0 statistics. Observable debug or effect work still enters
on every render. An unbound markup value inherits the read mask of the slot
where it is placed. When that slot is reached, its fallback visits all of
that value's dynamic groups; otherwise it visits none. Creating the same
producer both inside the view and outside it must not turn the bound use
into a fallback. Placement metadata belongs to the mounted instance, never
to the immutable markup value shared by different placements.

*Path arguments under a choice, 2026-10-15:* `Same(p)` may retain a control
read set Γ alongside its path. Its value dependencies are `{p} ∪ Γ`; a
projection keeps Γ and extends `p`, and a tag query reads `tag p ∪ Γ`.
Substitution substitutes both parts. Binding a helper argument under a choice
unions that choice into this control set. This preserves path identity,
including list and row paths: converting a path argument to an unstructured
alternative would unnecessarily collapse projections and row-edit facts.
The control set is analysis metadata, not a runtime value or a model write.
Non-path arguments retain the guarded-alternative rule above.

*Invariant path substitutions, 2026-10-15:* control reads introduced by a
parameter binding are conditional on that binding varying across alternatives
at the same producer call path. If every visit binds the same anchored path,
that parameter does not read the choice: switching from `page "open" model.n`
to `page "closed" model.n` changes the label, not the numeric input. If visits
bind different paths, such as `model.left` and `model.right`, the numeric
input also reads the choice. The walk retains a deferred control root per
formal parameter/call path, resolves it after all alternatives have been
walked, and preserves it through derived expressions and nested calls. This
is a read-summary refinement; it does not change message write sets.

The same discharge applies to an identical closed literal, constructor or
function with closed captures bound on every alternative. Unknown computed
values retain the conservative control read: equality of dependency sets is
not proof that `n + 1` and `n + 2` are the same argument. Function identity is
not an observable equality in beni; the function and its closed captures must
agree. This prevents fixed message constructors from acquiring dependencies
on whichever page happened to pass them to a helper.

*Host-dependent parameter values, 2026-10-15:* a view call whose result is
opaque to this analysis and whose checked effect is impure carries the read
`ω`, meaning the host may supply a different value at each render. This read
propagates through computations and helper parameters like other dependency
reads, and conflicts with every dispatch, including an empty write set. It
is not a model write and never widens a key's write set. Pure opaque calls
retain their argument dependencies. Debug's explicit every-render handling
is unchanged. Thus passing a clock reading to a pure view helper cannot
turn the reading into a constant. Only holes depending on `ω` are selected.

### *Dispatcher consumption, 2026-10-15*

The browser-direct consumer may share adjacent keys' identical constructor
steps in a decision tree. This does not merge keys or their write sets: each
leaf still selects its original handler and parameter convention. Defaults
retain source priority and the final fallback is unchanged. Update bodies
that have no constructor-specialised arm may be shared across handlers;
the consumer matrix and expected group visits are independent of that choice.

### *Amended 2026-10-17 (`browser-inline`'s S1, #297):* split sites and per-path write sets

Two new outputs of the pass, for a consumer that writes each key's arm in place and writes
another module's code as pieces (`browser-inline.md` §8.4–§8.5). Nothing printed moves, and no
key's write set changes: both are refinements a consumer may read, of facts the pass already
computes.

**Split sites.** Every `case` at which §4.4's key tree splits μ is recorded with its module, its
declaration and its instruction, and per branch the key steps under it: the branch whose pattern
names constructor `C` holds every leaf below `· C`, and a default branch every leaf of the default
child. A leaf's **path of split sites** is the chain of branches its steps were taken at, from
`update` down. What a consumer may rely on: each leaf is under exactly one branch of each site on
its path, and the branch's pattern variables bound to `Same(μ.s.C#j)` are, at the leaf, the
leaf constructor's fields or what holds them — so a branch whose arm is written as a function of
its pattern variables (an *arm piece*) is called, for a leaf, with the leaf's fields, or with the
message the key's fields rebuild when the arm reads it whole (`message_read_whole`). A leaf whose
path has two sites in functions of one module other than the program's, the second reached from the
first branch's arm, is marked `deep_split`: no arm piece of the first can be written without the
sub-message.

**Per-path write sets.** §3.4 reads a key's write set off `diff` of `update`'s result, and an `if`
or a `case` whose arms are not one value makes that result an `Alt` of its arms' values (§3.3),
which `diff` joins. The pass now also keeps, per key, each alternative **before** the join, by its
**tail**: the instruction of the arm result it came from, in a function of the program module that
the key's arm reaches by calls the consumer writes in place — through any depth of such calls, an
`Alt` of an arm's own `Alt`s being its alternatives' tails. A call of another module's function is
one tail, its whole result. Each tail's write set is `diff` of that alternative alone; the key's
write set is the join of its tails', as before. What a consumer may rely on: on every run of the
key's arm, the value returned is the value of exactly one tail, and what that run writes is in that
tail's set — so a write pass placed at each tail, of the groups that tail's set conflicts with, is
sound (§1.2), and is exact where the tails' sets differ. The `cap_alt` cap does not apply to the
tails: they are as many as the arms the key's arm is written with, which the consumer writes anyway
(`browser-inline.md` §8.5).

**The caps** (the owner, 2026-10-17): the leaf cap `L`, the alternative cap `A` and the size cap `S`
(§6.1) are lifted for a program built for a platform whose lowering refuses a capped key
(`browser-inline.md` §8.7); `k` and the round cap `I` stay until #286's precise folding replaces
them, and a key they cut is refused there as a limit of the compiler.

*Amended 2026-10-18 (the owner, S1):* for the same platforms, a pattern of a constructor of a type of
one constructor gives its positive fact too (`Input.follow_single`), though it tests nothing: in a
summary and in a key alike, so the key tree splits on a message part of such a type into its one
child. A key's leaf is then that constructor — `W2Msg · WriteVenue`, not `W2Msg` — and its
handler takes the constructor's fields, as for any other leaf. The number of keys does not change.

### *Amended 2026-10-18 (`browser-inline`'s S1, the owner's split of `*` keys):* an approximate write is marked

A write the pass makes because it could not see into a value — `value p` for a `Fresh` term (an
opaque call's result), for an application through a function-valued parameter, or for a record
whose type at `p` it could not read — is marked **lost** (`Write.lost`). A `value p` the pass knows
exactly — another path's `Same`, a literal, a constructor, a record of another base — is not. Two
writes at one path join with `or`. Nothing printed moves, and no write set changes but for the
bit. A consumer reads it to tell a `*` key of lost precision (a limit of the compiler) from an
exact write of the whole model (`browser-inline.md` §5). The program also records how many
fields its model's type has (`Program.model_fields`, 0 for a model that is not a record), which
tells a model of one value from a record of several.

*Amended again 2026-10-18 (the owner: the message is what the author acts on).* `Write.lost` is
not a bit but the term the pass could not see into, and every term records the instruction being
evaluated when it was first made (`term_origin`): an application's result is recorded at the call
of the parameter, `g m`, and not where the summary is used. Two lost writes at one path keep the
first in source order and count the others (`Write.more`), so a consumer names the place, quotes
it, and says how many more there are. `Program.model_fields` is read from `update`'s annotation,
or else from what `init` makes — a record literal of every field, a literal, a constructor — and
is `none` when neither says, which a consumer refuses as a limit rather than guess.

*Corrected 2026-10-18 (the review of #350).* Every place the pass gives up precision marks the
write lost, not two of them: a path the depth limit cuts (`extend` past k, below a record, a
constructor, a record's other fields or a list's element), a constructor of fields placed where the
facts do not know which constructor `p` holds, and `Same` of `p` itself through `[*]` or `[?]`,
which the pass cannot tell is the value already there. A constructor of no fields, another path's
`Same`, a literal, a function value and an index guard's `Bool` are whole writes it knows exactly,
and the term tags are each named, so a new one is decided where it is added. None of the newly
marked places can be the model's own write of a record of several fields — the depth limit cuts
below the model, a constructor at the model is a model of one value, and the model's path has no
`[*]` — so no `*` key's kind moves; the writes dump marks each lost write `≈`
(`writes/ApproxConstructor`, `writes/ApproxDepth`). Two lost writes at one path keep the set of
every term joined (`Write.lost_set`, interned, sorted by id), the first in source order naming
it, a lower term id first among terms one instruction made, and the "N more" counts the other
places the set's terms were made at, each once (`Writes.lostMore`). A write set being built finds a
path's write by a map, not a scan.

### *Amended 2026-10-23 (`browser-inline`'s root closures, #668):* what a root plan reads

Four outputs, for a lowering that holds a root's slice (`browser-inline.md` §8.4, amended
2026-10-22). They are made only when the build passes `Input.in_place`, which it does for such a
lowering alone; no dump passes it, so nothing printed moves.

- **Which objects a key keeps** (`Key.replaced`). Each key's result, before `diff`, is walked from ρ:
  a path keeps its object where the result is `Same` of it, or `Rec` whose base is that path — a
  record update, which is written into the object it updates (`ownership-checker.md` §31.10) — and
  every field of such a `Rec` is walked in turn; an `Alt` is each of its alternatives; any other
  term may be a new object at that path, and so may everything below it. The minimal such paths
  are `Key.replaced`. A record update is written in place only in a module whose updates are
  (`Input.in_place`: a clean module of a build that enforces); when the pass walked an update of
  any other module, `Key.replaced_strict`, which trusts no `Rec`, holds instead (`spreads`).
- **The view's parameters** (`Program.view_params`). For each parameter of a function the view
  walk entered, per call path: the one exact model path it was handed every time, with no choice
  controlling it, or a value closed over nothing the model holds, or neither.
- **The maps** (`Program.map_ctors`). Each `Html.map` of a constructor the view walk evaluated,
  with its call path.
- **Routes** (`Program.routes`, `findRoutes`). Before any key is read, `update`'s body is walked to
  its tails through `case`s, `let`s and calls of the program module's functions that hand the
  model on — and, for `Tea.element`, the model of each pair whose command is `Cmd.none` — none of
  them reading the model on the way. A tail that gives fields of the model `F x model.f`, `x` a
  path of locals and `F` another module's function whose body is `Result.withDefault D old`, `D`
  not reading `old`, is a **route site**: one `record_update` of the model, one record of every
  field of the model, or a `case` on a key whose string-literal branches are each such an update
  of one field with one `x` and whose default is the model. Every declaration the walk entered
  must be called only where the walk called it, by its own module and by every other. A route site is lowered as a copy of `F`'s result
  into the field's old object (`browser-inline.md` §8.4, amended 2026-10-23, *as built*), so the
  pass reads it as that copy: the old object, `Rec` over its own path, with each field of its
  record type written `Fresh` of `F`'s result's dependencies — and each record-typed field the
  same copy one level down. Its writes are the fields', which every read under the field conflicts
  with, as it would with the field's `value` write.
  *Amended 2026-10-23 (#896):* `F` is any function of another module, `λx old → e`, that reads
  `old` only as a whole tail of `e` — through `let`s and `case`s, none of whose definitions or
  scrutinees reads it — or as the default of a tail `Result.withDefault D old`, `D` not reading
  `old`; every other tail reads nothing of `old`. So `F`'s result is `old` itself or a value that
  holds nothing of it, which is what the copy needs; `Result.withDefault D old` is the one-tail
  case. S1's second shape, `case Json.decodeValue state of Ok new → { … from new … }; Err _ →
  model`, is a route; `Ok new → { model | f = new.f }` reads `old` and is not.

### *Amended 2026-10-25 (`browser-inline`'s S2, #298): positions in a `Dict` (O3 lifted)*

*Specified, not built.* §2.6 and O3 said a `Dict` has no positions: a write into one was a
`value` write of the whole dictionary, and a hole that read one read it whole. `browser-inline`'s
keyed rows (`browser-inline.md` §9) need to know which key a write touched, so this amendment gives
a `Dict` positions and edit tags, exactly as §2.3 gives them to a `List`. It describes the ordered
`Dict` of `language.md` §6.8 (insertion order, `Int` or `String` keys). Its rows take effect with
that representation (#294's storage work); the pass may build and dump them earlier. `Set`, a
wrapper over `Dict t ⊤`, gets the same rows through its wrapper; no consumer reads them yet.

**Steps.** Two new steps, typed by §2.1's rule (the type at the path is a `Dict k v`):

| step | written | follows |
|---|---|---|
| key, exact | `{κ}` | the value at key κ, defined when κ is present |
| key, any | `{*}` | some value, key unknown |

κ is an index symbol of §2.3: a handler-evaluable expression (printed as its source text,
`{id}`), or `?`, which means `{*}`. Equality and may-coincidence are §2.1's and §2.3's, word for
word: two `{κ}` steps may coincide unless both are literals that differ, `{*}` may coincide with
every key step, and a key step never coincides with a list step (the types differ). The dump prints
`ρ.t1.rows{id}.label`.

**Edit tags at a `Dict` path.** A write of a dictionary path carries a tag that says how its
**storage** — which keys, in which order — relates to the old one's. Values are the entries below
the path, written as `{κ}` or `{*}` writes, as a list's elements are.

| tag | promise about the result `D'` of the old dictionary `D` |
|---|---|
| `kept` | `D'` has `D`'s keys in `D`'s order; a value differs only where a write below names it |
| `at κ k` | `D'` is `D` changed at key κ only, and κ does not move: κ removed, or appended after every other key if it was absent, or its value replaced in place; every other key keeps its value and its position. The **kind** `k` says which of these may happen: `ins` (append or replace), `del` (remove, or nothing for an absent key), `any` |
| `swap κ₁ κ₂` | `D'` is `D` with the positions of κ₁ and κ₂ exchanged, or `D` itself |
| `grow` | `D'` keeps `D`'s keys in `D`'s order, values at any of them may be replaced, and new keys follow them |
| `prune` | `D'`'s keys are a subsequence of `D`'s, in `D`'s order, with `D`'s values |
| `permute` | `D'` has `D`'s keys and values, in another order |
| `clear` | `D'` is empty |
| `replaced` | nothing: `D'` is another dictionary |

**Joins.** Equal tags stay; `kept` joined with any tag is that tag; `at κ k₁` joined with `at κ k₂`
(the same symbol, §2.3's equality) is `at κ` of the joined kind (`ins` with `del` is `any`); `at ?`
is `grow` for kind `ins`, `prune` for kind `del`, and `replaced` for `any`; `grow` with `grow` is
`grow`, `prune` with `prune` or `clear` is `prune`, `swap` with `swap` or `permute` is `permute`;
any other pair is `replaced`.

**Sequences** (two edits one after the other in one arm) are stricter, because a removal followed
by an insertion of the same key moves it to the end: `kept` followed or preceded by a tag is that
tag; `at κ ins` followed by `at κ ins` is `at κ ins`, `at κ del` by `at κ del` is `at κ del`; `grow`
by `grow` is `grow`, `prune` by `prune` is `prune`; every other sequence is `replaced`, which a
consumer reconciles. As for lists, neither a join nor a sequence removes an entry below the path:
a `value d{κ}.f` stays beside the tag, and a consumer edits it whatever the tag (*corrected
2026-10-25, the review of #973*: the first text let `at` move a key and sequenced `at κ ; at κ` to
`at κ`, which a remove-then-insert breaks).

**The core rows** (§3.7), replacing the `Dict.*` line of the table. `p` is the dictionary's path
when the argument is `Same(p)`; a dictionary that is `Fresh` gives `Fresh` as before.

| call | abstract result |
|---|---|
| `Dict.insert d κ v` | `Dkt(p, at κ ins)` with `value p{κ}` = ⟦v⟧; κ = `?` gives `grow` |
| `Dict.remove d κ` | `Dkt(p, at κ del)`; κ = `?` gives `prune` |
| `Dict.update d κ f` | `f` is applied to each alternative of its argument, `Con(Just, [Same(p{κ})])` (κ present) and `Lit Nothing` (κ absent), separately. When the present alternative gives `Con(Just, …)` and the absent one gives `Lit Nothing` — `Maybe.map g`, whose `Nothing ↦ Nothing` writes nothing — the result is `Dkt(p, kept)` with the value's writes below `p{κ}` (so `Maybe.map λr → { r \| done = … }` is `node p{κ}; value p{κ}.done`, the rebasing of `List.update`'s row), whatever κ is. Otherwise `Dkt(p, at κ k)`, `k` `ins` when every result is `Con(Just, …)` or the absent alternative's is, `del` when every result is `Lit Nothing`, `any` else, with the same writes; κ = `?` as for `at ?` |
| `Dict.swap d κ₁ κ₂` | `Dkt(p, swap κ₁ κ₂)` |
| `Dict.insertAt d i κ v` | `Dkt(p, replaced)`: it may move κ; `value p{κ}` = ⟦v⟧ |
| `Dict.sortBy d f` | `Dkt(p, permute)` |
| `Dict.filter d f` | `Dkt(p, prune)`: fresh storage holding `D`'s values (`ownership-checker.md` §32.3), so a consumer reads it as a new object with old values |
| `Dict.empty ⊤` | `Fresh`; written at a path that held a dictionary, `Dkt(p, clear)` |
| `Dict.map d f` | `Dkt(p, kept)` with `value p{*}` = `f`'s result; fresh storage |
| `Dict.get d κ` | `Alt([Con(Just, [Same(p{κ})]), Lit Nothing])`, as `List.get` |
| `Dict.size`, `member`, `isEmpty`, `keys`, `values`, `toList`, `foldl`, `foldr`, `fromList`, `union`, `intersect`, `diff`, `merge`, `partition`, `copy` | `Fresh(deps)` scalars or collections, as before |

**A fold that edits its accumulator.** `List.foldl ℓ acc f` and `foldr` stay `Fresh(deps)`, except
when `acc` is `Same(p)` of a `Dict` type and `f`'s result, on its accumulator parameter, is that
parameter edited by the rows above: the result is then `Dkt(p, T)`, `T` being `f`'s tag with
every key symbol made `?`, sequenced with itself, and every write below `p{κ}` moved to `p{*}`.
So a loop of `Dict.update acc k (Maybe.map …)` over a list of keys is `kept` with `value p{*}.f`,
a loop of `Dict.remove` is `prune`, a loop of `Dict.insert` is `grow`. A recursive function of the
program that threads a dictionary through `insert` reaches the same tags through §4.3's fixpoint.

**Reads.** A hole that calls `Dict.size` or `member` reads the dictionary path, as before. A
`For` over a dictionary binds each row's value to a root ε_row whose base is `p{*}`, as the
amendment of 2026-10-09 binds a list row's item to `p[*]`, and its bound prefix reaches `p{*}`. The
row's key is not a path: it is the row's constant, fixed for the row's life, and a read of it is
no read of the model. Conflict is §2.5's, unchanged.

**What this does not add.** No key sets: a write at keys drawn from a list is `{*}`. A consumer
that must touch only the written keys edits at each write instead, where it writes the code that
makes it (`browser-inline.md` §9.4, *Edits at the write*); the tag is what it uses for a write in
code it does not write.

### *As built 2026-10-25 (S2a, #298):* positions in a `Dict`

The amendment above, built in the pass (`Writes.zig`'s `applyDictRow`, `applyFold`, `diffDict`;
`Core.zig`'s `Dict` and `fold` rows). What the build settled:

- **How a tag is written.** A tag rides on a **`node`** write of the dictionary path, beside the
  writes below it: `at κ` adds `value p{κ}`, `grow` and `prune` add `value p{*}`, `kept` adds its
  value writes, `swap` and `permute` add nothing (the values do not change, the order does, and a
  read of the order reads `p` itself, which a `node` write of the same length conflicts with, §2.5).
  `clear` and `replaced` are `value` writes of the path, as a list's are, and a join that gives
  `replaced` makes the write a `value` write. The dump prints `node ρ.rows ⟨at id ins⟩; value
  ρ.rows{id}`, and `ρ.rows{*}` for the any-key step.
- **The steps** are §2.1's index steps with a mark (`PathKind.index` and `.star`, second word 1),
  so may-coincidence, conflict and the k-limit are a list step's unchanged; the type walk reads a
  `Dict`'s value type through them.
- **Key symbols** are §2.3's as the pass builds them: an integer literal, or a read of the message,
  the model or a parameter. A `String` literal key is `?`, as it is for a list index: coarser, never
  wider.
- **The fold row** applies only when the accumulator is a path whose type is core's `Dict`: a model
  path by the model's type, or a summarised function's parameter by its annotation. Any other fold
  is `Fresh`, as before, and its callback is not walked, so no fold of a `List` moves.
- **`Dict.empty`**, a value today, is the empty storage (`clear`), and `init`'s literal check reads it
  as the empty literal it was. `Dict.empty ⊤` gets the same row when #961 makes it a function.
- **Corrected the same day (the review of #986).** Two things the first build lost, each a stale
  hole in emitted code: a sequence kept only the last step's writes below the path (`insert 1`
  then an update of key 2 dropped `{2}`), and a `Dict` term made in `view` forgot what it read
  (the stored value, the callbacks' results, a fold's list). Every step's writes now stay beside
  the tag, whatever the tag but `clear` and `replaced`, and an element with no index carries
  what an edit read without writing (`writes/DictSequence`).
- **Coarser than the text, and sound:** `Dict.swap` with a `?` key is `permute`; `Dict.get` of a
  dictionary an edit in the same expression made is `Fresh` of it (it reads the whole path).
- **Not yet pinned:** `swap`, `sortBy` and `insertAt` have rows, but `core/Dict` has none of the three
  until #294's ordered storage (#681, #961); their fixtures come with them. `Set` keeps `Fresh`,
  since no consumer reads it. The `For` row's value root (*Reads*) waits for `For` over a `Dict`
  (S2b).
- **Fixtures:** `writes/DictSequence` (the correction above), `writes/DictEdits` (every tag `core/Dict` has today, a sequence, an identity update,
  two choices), `writes/DictFold` (a fold of updates, removals and insertions, through a helper's
  annotated parameter, and a `List` fold that stays `Fresh`), `writes/DictReads` (a one-key read that
  a write at another literal key does not reach). Red against the previous pass, which wrote every
  `Dict` write as a `value` write of the whole dictionary. No emitted output moved: no `emit/`,
  `browser/` or run-hash golden changed.

### *Amended 2026-10-25 (#989):* what a list edit reads, and a `Dict` edit in a recursion

- **A list edit that is not `kept` carries what it read.** `List.push`, `cons`, `append` (`++`),
  `insertAt`, `removeAt` and `swap` made `Lst(p, tag)` with no element, so a term built from one
  forgot the values it added and the indices it was given: a hole reading
  `List.last (List.push model.ids model.x)` read `ρ.ids` and not `ρ.x`. Each now carries one
  element that writes nothing (§3.4's `diff` does not read an element of a tag other than `kept`)
  and holds those reads, as `filter`'s already did (`writes/ListEditReads`). In emitted code this
  was not reachable today: such an edit of a model list in `view` is the ownership checker's
  `view_changes_model`. It is the domain's promise, that a term reads what made it.
- **Such an element mints no root.** A root minted at each evaluation kept a recursion's rounds from
  meeting, so a function that threads a `Dict` through `insert` hit the instruction cap; the
  `Dict` steps of a sequence also keep one read-only element, merged, and each write below the path
  once.
- **Sequences and joins of insertions and removals.** `at κ ins` sequenced or joined with `at κ' ins`
  or `grow` is `grow`, and `at κ del` with `at κ' del` or `prune` is `prune`, whatever the keys: an
  insertion keeps `grow`'s promise and a removal `prune`'s. This widens *Sequences* above (where
  different keys gave `replaced`), soundly; the write set's own join of two `at` of different keys does the same
  (*corrected the same day, the review of #992*: it gave `replaced`, so the join depended on the
  order of the alternatives). A recursion of `Dict.insert` or `Dict.remove` is `grow` or `prune`
  (`writes/DictRecursion`). A recursion through `Dict.update` (or `List.update`) still reaches the
  instruction cap: its value element needs a root, minted at each evaluation (#998).

### *Amended 2026-10-25 (#998):* a recursion through an update settles

A recursion that threads a list or a dictionary through `List.update`, `List.map` or `Dict.update`
reached the round cap (`cap I`) and was `Fresh`. Two things kept §4.3's rounds from meeting:
- each round minted the callback's element root afresh, so its term was new even when its value was
  not;
- a composed `kept` update appended its elements again in every round.

An element root is a bound name, and it stays minted afresh at each evaluation, as N5 asks: the
review of #1002 found that sharing one root per row site lets a fold through a function value read
its inner callback against the outer one's facts and drop a write. Instead, two terms are compared
**up to the renaming of the element roots minted since the recursion began** (`alphaTerm`):
- a round that equals the last one up to such names is the fixpoint;
- two elements of a composed update that write the same, each against its own root (`sameElem`),
  are one element.

A renamed root must stand for the same thing as its partner: the same kind, row and control, and a
base equal under the same renaming. Two elements are compared with every root minted from the
earlier one on renamed, so a callback nested inside an element (a map inside a map) settles too.
A comparison that cannot decide answers "differs", which costs precision and never soundness. One
such case remains: a deps set is compared by position, and a renaming can reorder it, so a map
whose callback folds into the element still reaches the cap (#1004). No cap moved. Such a recursion is now `kept`, with writes
at the indices or keys it names, and `?` where a later round computes them
(`writes/UpdateRecursion`). `writes/NestedFoldValue` and `browser/inline/NestedFoldValue` pin the
fold the review found.

### *Amended 2026-11-06 (#1004):* a callee's `Fresh` element over the argument's

The amendment above names one case that still reached the cap, a map whose callback folds into the
element, and gives the order of a deps set as its cause. That is not the cause. A fold's result is
`Fresh` of its arguments, and `deps(Fun)` is the closure's whole environment (§3.6), so the
element of `ff xs ys n = if n ≤ 0 then xs else ff (List.map xs λv → List.foldl ys v λy a → a + y)
ys (n - 1)` depends on `xs`. In a composed `kept` update the callee's element is substituted with
`xs ↦ List.map xs f`, and that adds the argument element's own root to it:
- the argument's element is `[ε₂: Fresh{xs, ys, n, ε₂}]`;
- the callee's element becomes `[ε₁: Fresh{xs, ys, n, ε₁, ε₂}]`.

They are not one element under any renaming, so each round added one more element, and one more
alternative, and the rounds never met.

Now **a callee's element and an argument's element, both at `[*]` and both `Fresh`, are one
element**: the argument's, `Fresh` of the union of the two deps sets, with every path of the callee
element's own root replaced by the deps of the argument's elements. The callee's root stands for an
element of the argument list, and that element's value depends on nothing outside those deps, so
the union holds everything the composed value reads. Both elements write `value p[*]`, so the write
set does not change; deps are never used to decide a write (§3.6). No cap moved. `addAll` in
`writes/UpdateRecursion` (the issue's recursion) is now `kept` with `value ρ.xs[*]`.

The order of a deps set is a defect of its own, hidden by another: an `Alt` keeps alternatives that
are equal up to the renaming of their roots, so a recursion whose base case maps its list also
reaches the cap. Both are #2102.

### *Amended 2026-11-23 (`browser-inline`'s commands, #966):* code that never returns, and `bracket`

Two rows of §3.7 change, each because the command half of an arm could not be read through it
(`browser-inline.md` §4, amended 2026-11-23). No cap moves.

- **`Debug.todo` is ⊥**, not `Fresh(∅)`. It never returns, so no value comes out of it, and ⊥ —
  the empty alternative of §4.3, which joins as nothing and instantiates to nothing — is its exact
  value. An arm that is `Debug.todo`, or that ends in it under `Log.annotate` or `Task.bracket`,
  writes nothing and has no command; an `Alt` one of whose alternatives is it keeps the others.
  Before, the `Fresh` made the key a `*` (§3.4), an approximation, and its command unreadable. The
  answer is sound because evaluation is eager: an argument that is `Debug.todo` throws before the
  call it is passed to runs. Pinned: `browser/inline/DefectInUpdate`.
- **`Task.bracket acquire release use` is `use (acquire ⊤)`**, and **`Task.onExit work cleanup`
  is `work ⊤`**: each answers what its use, or its work, answers, or does not return
  (`core/Task.beni`; `run/BracketRelease` and `run/OnExitSeesOutcome` pin the value they answer).
  The release and the cleanup answer `⊤`, so they are walked for what they read and their answer
  is dropped. `Task`'s other functions stay `Fresh`. Pinned: `browser/inline/BracketInUpdate`.

The command reader is stricter in two places (`browser-inline.md` §4, amended 2026-11-23). An
`Alt` with one alternative that is unread is unread as a whole, also beside an alternative that
suspends. And only `[]` (`Lst(none, clear)`) is an empty list of commands. A `Lst(none, replaced)`
with no elements is the value of a list that substitution lost (§4.2), and it is unread.
A list of commands that `List.map` makes stays unread, waiting on #2617.

### *Amended 2026-11-23 (`browser-inline`'s keyed commands, #2615):* four more command readers

For a lowering that sets `Lowering.Effects.keyed` (interface 1.33), the command reader of the
amendment above reads four more of `Cmd`'s values by name (`browser-inline.md` §4, amended
2026-11-23). No cap moves, and no write changes: a command's bodies run after the write pass and
are read only for whether one may suspend.

- **`Cmd.keyed k policy body`** is the command of `body`, as `Cmd.perform body` is. The key and the
  policy are evaluated, as every argument is, and dropped: the runtime's table reads them.
- **`Cmd.cancel k`** and **`Cmd.cancelAll`** are a command with one part that is not a body, the
  cancel marker, a literal no program can write. A command of nothing else is `runs`, not `none`:
  the runtime must read it. A log scope's result holds a body only through a part that is not the
  marker.
- **`Cmd.map cmd segment tag`** has `cmd`'s parts. The segment and the tagger act when the command
  runs.
- **A chosen command** — an `Alt` of commands, as an element of `Cmd.batch`'s list or as
  `Cmd.map`'s command — has the parts of every alternative. Before, an `Alt` was read only as the
  whole command half of the pair, and `Cmd.batch [ if c then x else y ]` was unread. The union is
  exact for what the reader answers: whether the command has work, and whether a body may suspend.
  An alternative that is not a command makes the whole unread, as before. A chosen set of
  subscriptions is not read so: §3 of `browser-inline.md` refuses a set that depends on the model.
  This last reading holds for every lowering that reads commands, keyed or not.

### *Amended 2026-11-23 (#2641):* a list of commands that `List.map` makes, read again

The third row the amendment *code that never returns, and `bracket`* withdrew is back, as first
written: **`List.map xs f` whose callback answers a command** — an effect term of `Cmd`'s, or
alternatives each of which is one — is a list built afresh (base none, edit `replaced`) holding
one element at `[*]`, `f`'s answer, and the reads of `xs`. `Cmd.batch` reads it as the bodies of
that element's command, each alternative's; it is the batch's whole question, which bodies may
run, not how many. As a model value it is a `value` write, as any built list is. It waited on
#2617, a lowering defect: a body nested in the callback read a field that the same arm writes in
place after the store. #2623 fixed it (`ownership-checker.md` §31.6, amended), and
`browser/inline/BatchMapOldValue` pins the old value at depths one to three.

The two stricter readings stay. The `[*]` element is what tells this list from one that
substitution lost: a `Lst(none, replaced)` with no element at `[*]` is still unread
(`build/bad/inline/CommandHelperList`). Other list functions whose callbacks answer commands
(`indexedMap`, `concatMap`, the folds) are unchanged, and a batch of them stays unread
(`build/bad/inline/CommandFolded`). Pinned: `browser/inline/CommandsOverModelList`,
`SettlesManyFibers`, `RespondSettlesEachChunk`.

### *Amended 2026-12-11 (slice A11 of `plans/966-port.md`):* a function of the program handed a command

A command a function of the program builds from a **parameter** was unread. Conduit's
`updateWith toModel toMsg ( subModel, subCmd ) = ( toModel subModel, Cmd.map subCmd ⊤ toMsg )`
is summarised once, before any call, with `subCmd ↦ Same(π₂.1)`; `Cmd.map` of a value that is no
command is `Fresh` (its row is read only from a command term), so the summary's command is
`Fresh` at every call, and `Tea.application`'s `init` — `changeRouteTo`, whose every page arm is
`updateWith … (Page.init session)` — was a class-4 refusal of `browser-inline`, *"could not read
this command"*, even with `Cmd.none` as the page's command. Now a call of a function of the
program's own modules **whose argument is a command, or holds one in a tuple's component or an
alternative** (four levels down at most), is walked with its arguments (`direct`), as `update` is
in a key and every function of the program is in the `view`, never through its summary; the
command it builds is then built from the command it was handed, and read as any other. It is
the same analysis the summary approximates — a summary over-approximates its walk with the
arguments (§5.3) — so nothing is lost, and the walk's recursion and depth guards are the
summary's (`active`, D); a recursive call of a function so walked keeps its summary, whose
fixpoint holds the command its parameter is handed (`direct` would make it `Fresh`; the review of
this slice, `browser/inline/CommandThroughRecursion`).
Functions handed no command keep their summaries, so every program
whose commands were read before is read the same, and its write sets are the same. Pages:
`browser/inline/CommandThroughHelper` (a page's `init` and `update` whose commands go through
such a helper, each mapped, checked against `browser-tea`'s transcript of the same source).
Conduit's `init` is read: what still stops Conduit on `browser-inline` is `plans/966-port.md`'s
B6 note of slice A11.

### *Amended 2026-12-23 (#3104):* `Set`'s writers have rows

The amendment of 2026-10-25 (*positions in a `Dict`*) said that `Set`, a wrapper over `Dict t ⊤`,
gets the `Dict` rows through its wrapper, and its *As built* note kept `Set` `Fresh`, since no
consumer read it. The ownership checker now judges `Set`'s writes as `Dict`'s, and a write it
accepts is to be made in place (`backend.md` §4, *Ordered dictionaries*; today `core/Dict.js`
copies, and only the hidden in-place oracle, `--lists-in-place`, edits the base): the new set can
then be the old object, so only the write set can say that a hole over it is stale (CLAUDE.md
rule 8). A `Fresh` set at the field was still a `value` write of it, sound but coarse; the rows
give the field its tag and its keys, as a `Dict` field has. The five writers now have
rows (`src/writes/Core.zig`, `set_*`; `Writes.zig`, `applySetRow`). Each is the `Dict` row of the
call that `core/Set.beni`'s body makes, through the wrapper:

| call | abstract result |
|---|---|
| `Set.insert s κ` | `Con(Set, [Dict.insert d κ ⊤])`: `Dkt(p.Set#0, at κ ins)` |
| `Set.remove s κ` | `Con(Set, [Dict.remove d κ])`: `Dkt(p.Set#0, at κ del)` |
| `Set.swap s κ₁ κ₂` | `Con(Set, [Dict.swap d κ₁ κ₂])`: `Dkt(p.Set#0, swap κ₁ κ₂)` |
| `Set.insertAt s i κ` | `Con(Set, [Dict.insertAt d i κ ⊤])`: `Dkt(p.Set#0, replaced)` |
| `Set.sortBy s f` | `Con(Set, [Dict.sortBy d λk _ → f k])`: `Dkt(p.Set#0, permute)`, reading what `f` reads |

`d` is the set's storage: `Same(p.Set#0)` for a set at `p` (§2.6, the single-constructor rule),
or the storage of a `Con(Set, …)` that an earlier write in the same arm made, so a sequence of
writes sequences as a `Dict`'s does. A set that is `Fresh` gives `Fresh`, as before. A write of a
model set is therefore `node p; node p.Set#0 ⟨tag⟩`, and a hole that reads the set (`Set.size`,
`member`, `toList`) reads `p`, which that write reaches (§2.5). The value written at a key is
`⊤`, so `at κ` adds `value p.Set#0{κ}` over a constant. The other `Set` functions stay `Fresh`
(`union`, `filter`, `map`, `partition`, the folds, `copy`). Pinned: `writes/SetEdits` (every
row's dump), `browser/inline/SetHoleRefreshes` (a hole over a model set after each writer, also
in place).

### *Amended 2026-12-26 (#3227):* a site watches the effects it runs

§3.6 anchors each site of the view walk — a hole, an attribute, a `For`'s or a `Show`'s list,
fallback and body, a component node (its edge), a `let` or a statement of the `view` — to the
reads of its value's term. A term may drop what its evaluation read: a `let`'s value is its
body's, so a binding the body does not read is gone; a `case` whose arms ignore the scrutinee,
a call of a function that ignores an argument, a method that ignores its receiver, a component
that ignores a prop and a projection of one field of a record drop theirs; `Debug.log`'s term
is its value, not its message. Where the dropped expression is pure, nothing the
program shows depends on it. Where its evaluation may have an effect (a call the checker marks
impure or suspending, `Debug`'s included), the lowering runs the effect again only when what
the site reads changes, so the effect's reads must be the site's: a statement
`x = (y = if model.a > 1 then Debug.todo "boom" else 0; 3)` had no reads and never threw
(`browser-inline.md` §8.2, amended 2026-12-26).

The view walk now keeps, while it evaluates a site's value (`Writes.evalCounted`), the reads of
each effect that evaluation runs, in the value and in every function the walk enters for it,
since own functions are inlined in `view` (§4.2). Two rules make them:

- **What an effect is handed** (`countCall`): a call the walk does not enter — a core row, a
  platform's or a `foreign` function, a summary, a function value of the model, a core function
  handed as a value, a return-type dispatch, a recursive call or one past the depth cap — that the checker marks impure
  or suspending counts the deps of every argument. A call of a choice of functions counts the
  callee's deps too, which hold the choice; a local function the walk stops entering counts what
  it captures. A call the walk enters counts nothing itself: the effects in the body it walks
  count.
- **What decides whether an effect runs** (`countChoice`): a `case`'s scrutinee, a `?`'s
  operand and the left operand of `&&` and `||`, when the code they choose between may have an
  effect. For a `?`, that code is the whole declaration, its local functions included, since the
  `?` may sit in a local function the declaration hands back uncalled.

A site nested in another's value counts for both. The reads join the site's reads, never its
term, so they decide no write, as `D` never does (§3.6); and pure code adds nothing, so a
helper's `{ a, b } = model` does not make the hole that calls it read the whole model. Pinned:
`browser/inline/StatementNestedUnreadLet` and the fixtures that amendment lists.

### *Amended 2026-12-27 (#3240):* two calls that give the same facts

*A hole's facts per call* (S3) keeps a hole's facts once per call path, and the view walk
inlines every call of an own function. A page whose pieces show other pieces therefore walks
every path of its call tree: a 489-line generated page made 104 011 call paths and about
380 000 per-path facts, and the emitter read each one. Many of those paths walk the same
call: a call of the same function, with arguments of the same shape, in the same context.
Such paths give the same facts, except for the names of the roots the arguments carry.

The view walk now walks such a call once and shares its facts with the other calls
(`Writes.memoCall`). The pass is exactly as precise as before. A hole's call of an own
function (`callTop`'s `direct`), on the call path the hole extends, is the unit:

- **What must agree.** Two calls are the same when they call the same function, their
  arguments, path facts and row item are the same with each `ε` and `ι` root renamed
  (`alphaTerm` with no floor), and the walk's context is equal: the row, list and key it is in,
  its `each` holes, its markup site, its innermost holder, whether a count is open, the arms
  of each `case` on an `Alt` and each application of an `Alt` of functions it is inside (the
  loop, and the arm or function it is at), and the depth cap and recursion checks the walk made
  (each answered as it was for the first call).
- **What is shared.** The later call records no fact on its path. `Program.path_aliases`
  names the path and the path whose facts it has; a path that extends a shared one has the
  facts of the same extension of the other. The emitter and the lowering look up a path's facts
  through it (`Lower.Direct.Aliases`), and the consumers that count calls count every path
  that has the facts. What the walk adds outside the path (site visits, the facts of holes by
  position, the work count, the caps, a count's reads) is added again for the later call.
- **Calls made again.** A `case` on an `Alt` walks its arms once per alternative, and the
  application of an `Alt` of functions applies each, so a path can have several calls. A path
  that shares another's shares each call: its k-th call must be the same as the other path's
  k-th, and both paths have the same number of calls, each call renaming the roots as the
  others do. The arm or function each loop is at is part of what must agree, so two paths in
  the same loops are mostly called in step; the checks below, not that part of the key, are
  what makes it so.
- **The work cap.** A shared call adds the work its walk counted. Where that would pass the
  cap, the call is walked, so the cap cuts the walk at the same point as before.
- **Where calls are seldom alike.** A call's key and the frame of its walk cost more than
  sharing saves when few calls are alike. Past 4 096 framed walks, while fewer than one call
  in four was shared, a call that no path shares is walked and kept for none. Any call may be
  walked rather than shared, so this changes no fact.
- **What is checked.** A call whose walk records a fact by position that names one of its own
  roots is not shared, since another call's walk would name another root. When the walk is
  done, each shared root pair must anchor to the same reads, now that every control root's
  base is final. A path that changed after another shared its facts, a call that is not the
  other path's, a pair that does not anchor the same, or a root that one call of a path
  renames otherwise than another call of it, makes the walk run again, and the
  paths involved, and every call with the same arguments as one of them, are never shared
  again. After 16 such rounds the walk shares nothing. A walk the work cap cut short that fails
  a check runs again sharing nothing: a path can have fewer calls than the path it shares only
  because the cut came between them, and each round that shares less finds other such paths.

A template plan (`parameterised_templates`) and `_direct-plan.json` list each hole once per
path that has its facts, in place order: the walk that shares nothing records holes in that
order, and its edges in the order its calls return, so both lists are sorted, with sharing or
without. No in-tree lowering sets `parameterised_templates`. The hidden, test-only `--writes-no-share` makes a build share nothing; a black-box test builds a
page both ways and compares every byte.

The rule never makes a fact less precise and never drops a refresh. Two calls are shared only
where the walk of the later one would have given the same facts with its roots renamed. The
emitted JavaScript is byte-for-byte the same. Pinned: `test-perf`'s *a tree of pieces is linear
in its width* and *pieces that branch to other pieces*.
