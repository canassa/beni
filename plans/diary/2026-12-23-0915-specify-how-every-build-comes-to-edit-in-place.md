## 2026-12-23 09:15 CET — specify how every build comes to edit in place

**What I did**

- Amended `backend.md` §4 (*Every platform edits in place*), `boundary.md` §5.2, the kernel's §7 and
  `ownership-checker.md` §30.7, dated, no section renumbered, for #2569: with one ownership checker left,
  what O4a and O5 become. Three slices in order: list demands enforced in every `check` and `build`, with
  core and the platforms judged and the flags and the key gone (nothing emitted moves); `Dict` and `Set` in
  place; lists in place with the trie gone. Records stay O4b's: enforced and in place where the lowering's
  `arm_fields` says (#3114 for the rest).
- Decided the flags: `"lists"` is read no more; `--ownership-everywhere` goes; `--records-in-place`
  stays as the record lowering's switch, beside the lowering's `arm_fields`; `--sanitize-*` stay as the
  reference leg; `--lists-in-place` goes with the list slice. `--library` and the playground enforce like
  any build; `dump` reports and never fails on a verdict.
- Measured the real roots at `015e94940e` (`bench/ownership-ledger.mjs --roots=real`): 33 of 1 686
  refused, Conduit 30, `NotesApp` 1, `browser-base` `Http` 2. Wrote them into the amendment as what
  slice 1 waits for.

**What I learned**

- On `browser-inline`, the one chain that enforces today, lists and dictionaries are not in place
  either: only records are. The list writers copy (and turn into a trie above 32 or 256 elements) on
  every chain; an accepted write is in place only under the oracle's `--lists-in-place`. So "lists in
  place" is the whole representation slice, not a routing change.
- Once the public writers write in place, nothing but the walk stands between a writer call and an
  unchecked write, so the amendment asks a safe build to check that every writer call has a line.
- The adversarial review found three blockers in the first version: enforcing everywhere would have put
  records in place on every chain (the record lowering follows the enforcement switch, not `arm_fields`);
  letting core and the platforms authorise writes in slice 1 would have written their records in place
  with no read-first rows, and trusted worded bodies' writes that no call judges; and §28.10's copying
  twin cannot exist once every build enforces. Each is answered in the amendment.
