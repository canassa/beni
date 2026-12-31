## 2026-12-31 21:09 CET — an update of a `Record.copy` is one spread

**What I did.** #2889: `{ Record.copy app | tag = 2 }` was emitted as two spreads, `{ ...copy(app), tag: 2 }`.
A direct call of `Record.copy` is now the spread `{ ...r }` written in place, with no import of
`core/Record.js`, and an update takes the operand of that spread: `{ ...app, tag: 2 }`
(`backend.md` §4, *`Record.copy` is a spread*). `bench/corpus` under `--release` went from 18 109 to
18 044 bytes brotli.

**What I learned.** The copy is also a snapshot. When a field value needs statements, they come before
the object, and where a build writes records in place they can write the copied record. So the copy stays
bound before them there, and only a build that writes no record in place reads the record itself
(`run/RecordCopyBeforeWrite`).

`Reach` and `Lower` must agree on which calls name the sibling. Only the update knows that a copy is its
base, so a rule for "the base of an update" needs the parent of a call in both. A rule for every direct
call needs only the call, and one test (`JsIntrinsic.recordCopied`) serves both.

The size bench has two programs that grow after brotli while their raw bytes fall. In
`run/WideRecordDerivedEq` (+129) the optimiser now sees the fields of the copy and folds 300 comparisons
with constants: 697 raw bytes less, but 300 different numbers compress worse than 300 equal calls. In
Conduit (+30) the code itself is 4 bytes larger, and the rest is the later short names, which shift when
one top-level function goes.
