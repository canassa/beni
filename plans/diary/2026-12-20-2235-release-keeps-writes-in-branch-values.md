## 2026-12-20 22:35 CET — `--release` keeps a write inside an unread `if` or `case` value

**What I did**

Fixed #3049: `y1 = if c then { a = Ref.set r v, b = 0 } else { a = ⊤, b = 1 }`,
unread, lost its write under `--release`. Lowering had listed the binding
correctly (`mayHaveEffect` walks `case`, records, tuples, lists, calls, any
depth). The loss was in `Spec.foldAt`, which rewrites `const x = c ? A : B; R`
into one declaration per branch and listed neither new declaration, so the
scalar replacement of each arm moved the call into an unlisted temporary and
`Opt` dropped it. The fix lists both when the replaced statement was listed;
`continuation`'s binding of a fused call's result follows the same rule.
`backend.md` §9 item 1 has the amendment (a pass that replaces a listed
statement lists what it writes). Fixture `run/ReleaseKeepsBranchValue`.

A generator (scratch, not committed) built 16 000 programs, an unread or
once-read binding with a `Ref.set`, `Ref.update`, `Ref.modify`, `Debug.log` or
a suspending call at depth one to four in `if`, `case`, record, tuple, list,
constructor, lambda applied in place, pipe, field read, call argument, block
bind, record update and a helper function's result, built dev and
`--release`: before the fix 112 to 119 programs per 8 000 differed and 21 to 49
`Debug.log` lines went missing; after it, none.

**What I learned**

The first bisection tried `Opt`, `Spec.dropKeys` and `deadWrite`; each was
right. The unlisted declarations were found by printing a stack trace at
node creation in `Mod.addNode`: a `--release` binary prints one, `core_pack`
does not unwind. A pass that replaces a statement must carry its listing.
