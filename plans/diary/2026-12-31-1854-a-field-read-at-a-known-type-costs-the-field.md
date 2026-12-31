## 2026-12-31 18:54 CET — a field read at a known type costs the field

**What I did.** #2759: a record alias of 2 000 fields, read field by field in 14 functions, took
3.1 GB and 8.4 s to check. #795 had made a read cost the field and not the row, but only for a
result that was still a plain variable. In `List.push r.f1 1` the callee is known first, so the
result is already `List a`, and each read copied the row. A call of a field (`r.f 1`) had its own
copy of the slow path. Both now go through `Unify.readField`, which unifies the result with the
field and makes the open record of the report only when that fails. The same program takes 111 MB
and 0.7 s. Two `test-perf` scenarios and two `check/bad` fixtures hold it.

**What I learned.** `check` and two dumps gave the same bytes on all 7 409 corpus files while the
first version still changed a message: a schema endpoint that meets an unnamed record shows its
expansion only because the full path writes a merged row. No fixture had that shape. I found it by
reading what the skipped steps leave behind and writing a program for each, not by the corpus. My
first comparison of those programs also said "same" for the wrong reason: the diagnostics go to
stderr and I had compared stdout.
