## 2026-12-18 20:56 CET — check a call to a local annotated below it

**What I did**

Fixed #3027. A lambda or local function above a local annotated below it
called it unchecked: `w = λ⊤ → f "x"` above `f : Int → Int` checked and
printed `x1`, and a `Ref` version threw a TypeError in `Ref.get`.

The cause is in `src/check/constrain/Decl.zig`. An annotated `let_def` is
never an edge target of the `let`'s SCC, so the group that uses it can come
before its own group. Its scheme was read only when its own group was
declared, so at the earlier use `localVar` was empty and the use read as
`<error>`. `letExpr` now reads every annotation's scheme of the `let` before
it generates any group (`declareAnnotation`); `declareBinding` keeps only the
rigid reading in the binding's own frame. `checker-v2.md` §6.6 had the wrong
moment ("when the `let` group's frame is pushed"); it has a dated amendment.

Fixtures: `check/bad/ForwardAnnotatedLocalFrom{Lambda,LocalFunction,
MutualGroup,NestedBlock}`, the well-typed twin `run/ForwardAnnotatedLocalCall`,
and `run/ForwardAnnotatedLocalSuspends`. All five new red ones fail on the
parent. The twin needs one `ownership-v2-known.txt` line of the #1704 class
(v1 and v2 disagree on its `Ref.make`, unrelated to this fix).

A generator (`~/.cache/beni-agents/fix341/gen/`) swept 3 648 programs:
11 callee kinds (mono, polymorphic at two types, record, return type,
non-function value, higher-order, mutual, annotated chain, unannotated,
suspending, suspending mutual) × 12 use forms (value, lambda, local function,
annotated local function, nested block, block in a local function, `case`
arm, `if`, record, tuple, list of functions, pipe) × 4 enclosing
declarations (plain, `where`, polymorphic, unannotated) × use before/after ×
top level or nested block × well/ill typed. Fixed against parent: 752 newly
refused (all ill-typed), 64 newly accepted (all well-typed: the parent
crashed on them with "an `err` without a message"), 136 accepted with
changed output (all suspending callees: the parent printed
`[object Object]`, the fix prints the right number), 40 refused with another
code (ill-typed; the parent crashed), the rest unchanged. The fixed compiler
accepts no ill-typed case, refuses no well-typed one except the 32 that
read a non-function value above its definition (`let_forward_reference`,
the same on the parent), and gives every case the same verdict and output
with the use above or below the definition, save those 32. The parent
differed by order in 600.

**What I learned**

- The `<error>` fallback for a `.local` with no variable is silent, so any
  generation-order slip there makes code unchecked rather than refused.
- The hole was a miscompile of well-typed code too: an earlier lambda that
  calls a later annotated local that suspends was emitted as synchronous,
  because its effect class came through the same `<error>`.
- For a non-function value callee the same hole made the parent panic in
  ReleaseSafe ("an `err` without a message") on well-typed programs.
