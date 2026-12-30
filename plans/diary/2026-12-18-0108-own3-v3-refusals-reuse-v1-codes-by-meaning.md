## 2026-12-18 01:08 UTC — own3: v3's refusals reuse v1's codes by meaning

**What I did**

- E2 step 3 (#2904), the codes only. A refused v3 write now takes v1's code for the same meaning. A function value is the new `writing_function_refused`. A top-level base is `top_level_*_changed`. A holder that the checker cannot see is `*_may_be_shared`. A later read or a capture keeps `*_still_used`. `Dict` and `Set` take the list codes. The `language.md` table of codes was changed first.
- 49 `.diag` goldens and 252 hand-written `sanitize-lists-v3-refuses` files change their codes and nothing else. A script checked each file: the same positions and ops, only the codes differ. The v3 dumps of all 3 443 roots are equal to the base.
- #2853: CI was red. One fixture of the review head depends on the order of two timers (#3017), and three tests of 10 s use half of their guard on the base too (about 5 s), so a slow runner stops them.

**What I learned**

- **A correction of my diary entry of 2026-12-17 and of my question own3-speed-q18.** q18 named v1 codes `list_changed` and `record_changed`. They do not exist. v1's code for a later read is `list_still_used` / `record_still_used`. q18's option A also said those two codes go, and that came from the same error. With the real names, only one mapping keeps exactly one new code. I asked the owner to confirm it (own3-speed-q21). Before a question names codes, grep `src/diagnostic.zig` for each name.
- The bless run (`BENI_WRITE_EXPECTED=1`) does not write the `-refuses` files. They are hand-written lists, and a change of codes needs a script that checks each file.
- A skill topic file must stay under 300 lines (`skill_test`). Check `wc -l` before the gates.
- Before you call a CI timeout runner load, time the test's programs on the base and on the head, in turn, on a quiet machine.
