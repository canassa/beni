## 2026-12-22 21:11 CET — the documents land true for v3

**What I did**

- Wrote the documents for the state after #2585 merges and v1 and v2 are
  deleted (PR #3089, into `ownership-v2-design-review`). Renumbered the
  branch's research reports 125 to 128 as 167 to 170, because master's own
  125 to 128 had the numbers first; every live reference follows, the diary
  does not.
- Added research report 171: the bar, the four faults fixed before it, and
  the ten lanes of the two clean round sets on `c54e78b7ac`.
- Kernel: §0 says what v3 is after the merge, the header says that §6.14 is
  rule 14 of §6, §8's false sentence (#2973) is replaced by code reader
  CR37's argument, §10 points to the ledger and reports 166 and 171.
- Corrected the old `Dict` text in `language.md` and `backend.md`, wrote
  why `Dict` is `foreign` JavaScript, and said everywhere a user reads
  (core docs, skill) that a `Dict` or `Set` write copies until #2569, with
  finProduct's measurement (40 000 inserts in a fold: 95 ms before, about
  55 s now) and `fromList` as the way out.
- Skill: a `dicts.md` reference, the `Ref` loan and fiber rule in
  `effects.md`, the summary-size attribute marked as doing nothing.
  `CLAUDE.md`: a paragraph on v3, the kernel in rule 1, rule 8 made true.
- Opened #3068 (try `Dict` over `Js`) and #3069 (owner decision: an
  annotation that lifts a v3 limit).

**What I learned**

- A skill topic file has a 300-line limit and `SKILL.md` an 8 000-byte
  one; a new table pushed `lists.md` over, so it split.
- A reference split over a line break ("report\n-- 128") hides from a
  one-line grep; the reviewer found the one I missed.
- A lane's headline count and the sum of its theme table can differ by a
  third; a committed report must say which one it quotes.
