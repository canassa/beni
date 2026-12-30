## 2026-12-30 09:35 CET — a read of a thunk runs its evidence

**What I did.** Lane sound447 took #2834 from the issue triage: a read of a
top-level `where` value (a thunk) was no switch point. The probe showed the
root is in the effect checker, not the ownership walk: the read joined
nothing into the code it is in, so `getZ ⊤ = zeroV` over a logging `make`
was `pure`. Two visible faults followed. `--release` dropped an unread
`z = zeroV` and an unread `getZ ⊤`, so the log line went missing from the
release build only. And the ownership walk accepted a loan held across the
read beside a writer fiber, where `make 0` written out is refused.

The fix (transparent-effects-proposal.md §14.3 rule 1, amended): the
generator notes each reference that may read a thunk with its ambient; the
solve joins the use's copy of each `where` method into it
(`Solve.thunkRead`); `Effects.run` joins the thunk's own evaluation class
for one of this module, and for an imported one an `impure` class where its
new published bit says the evaluation is above `pure`
(`Interface.Scheme.eval_impure`, interface format 26). The read is then an
effect site: `Lower`'s reach walk asks it, and the ownership walk takes it
as a switch point with no operands.

**What I learned.** The first cut seeded every imported thunk read as
impure, and the pure twin fixture was refused at once: a new refusal of a
safe program. Publishing the one bit was the cheap way to keep the pure
case precise. `checkCovered` caught the missing ownership question on the
first program, as designed. The old probes of blind round EV were gone;
only their generators remained.
