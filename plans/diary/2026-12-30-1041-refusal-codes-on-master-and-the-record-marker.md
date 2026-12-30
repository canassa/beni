## 2026-12-30 10:41 UTC — refusal codes on master, and the `[record]` marker

**What I did**

- #3019 (#2904) moved to master after #2585. I merged the review head `451ce8439f`, then master `796251b0cb`, and followed #3109's renames (`src/own/`, `.sanitize-lists*`).
- Master gives one message to the refused lines of one cause, so the mapping by meaning moved from `Enforce.zig` into `Refusal.codeOf`, one code for each message. `writing_function_refused` is appended after `impure_callback` and `borrow_escapes`.
- The ownership dumps of all 3 779 roots are byte-equal to master's: no verdict changed.
- 69 `.diag` goldens, about 500 refuses goldens, 13 `check_test` asserts and 2 skill examples take the new codes. A script checked each line: the same position and writer, only the code (and the title) changes.
- The harness left a record's line out of a list-only plain build by the code `record_still_used` alone. It now knows the three record codes. A function value that writes only record fields is `writing_function_refused` (q20), so its golden line ends in the marker `[record]` (own3-speed-q23 = A). One reader, `refusalLines` in `corpus_test.zig`, takes the marker off and filters; `tests/corpus/README.md` describes it.

**What I learned**

- A marker word in a refuses golden must not be a word that a writer can be: the first marker, `record`, took the writer off `105:9 list_may_be_shared record` in `run/RenewPathsOldNameCoveredLive`. `[record]` cannot be a beni name.
- A refuses golden can hold lines that a pass does not show: the plain pass on `node` drops record lines, so their old codes show only in the records-in-place pass, after the plain pass is green. Rewrite the codes in two rounds, or read both passes.
- The harness compares refusals in the order that the build prints them. Lines at one position can change order when their codes change, because one cause is one message.
