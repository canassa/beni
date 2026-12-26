## 2026-12-07 07:37 CET — merge master's number text and chain lowering into own3

**What I did**

- Merged `origin/master` (5ba76060da) into the ownership v3 branch (b2328fef22): #2756 (a
  number literal with a zero in front of a digit is refused), #2766 (a `case` compares integer
  patterns by value), #2767 (a number constant in markup is the text of its value,
  `numberText`) and #2761 (`--release` lowers a chain of functions called once in linear time).
- Three files conflicted, all on the markup interface version. Both sides had added 1.42: the
  branch for `keeps_let` (then 1.43–1.45), master for `numberText`. `numberText` is now 1.46,
  the higher number + 1. `Interface.version` is 1.46, and `ssr`, `dom` and `inline` target
  1.46. `boundary.md` §9.4.6 keeps both sides' paragraphs, and `language.md` and `backend.md`
  name version 1.46. No other format version moved on master, so nothing else is bumped.
- No emit golden moved: the gates pass on the merged tree with every golden as committed.
- Evidence: `zig build gates` exit 0. The v3 dumps of all 2 991 ownership roots are
  byte-identical before and after, master's new fixtures included. All 458 `browser/inline`
  pages under the five legs of `--mode=both`: 432 SAME, 26 REFUSED (each pinned by a
  `sanitize-lists-v3-refuses` file), 0 faults. The ledger (`--checkers=v1,v3 --roots=real`) is
  the same before and after: 1 108 v3 demands, 1 071 accepted, 37 refused.

**What I learned**

- A call that #2761 leaves standing goes through the same `suspension` path as every call, so
  v3's store mark (`v3WritesAt`) reaches it; the release optimiser keeps it.
- When both sides of a merge add the same minor version of an interface, the paragraphs and
  the doc comments that name the number must move too, not only the constant.
