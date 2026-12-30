## 2026-12-22 23:12 CET — delete the ownership checker v1

**What I did**

- Deleted `src/own/`, the checker v1. v3 now runs wherever v1 ran: in every build that enforces ownership, in `dump --stage=ownership`, in the playground's Ownership tab, and in the determinism test.
- Removed every flag whose only job was to pick a checker or to feed one of v1's instruments:
  - `--ownership`, `--ownership-flips`, `--ownership-skew-sites` and `--ownership-records-lost`;
  - the manifest key `"ownership"`;
  - `-Downership-full-cross-check`, `-Downership-record-mutation`, `test-record-mutations` and `test-records-lost`.
- Kept the oracle flags: `--ownership-everywhere`, `--sanitize-lists`, `--sanitize-records`, `--lists-in-place`, `--records-in-place`, `--ownership-totals` and `--allow-debug`.
- Bumped the cache entry to v16: an entry no longer holds a v1 block.
- Judged again every fixture whose outcome is v1's:
  - The ownership goldens were blessed from v3's report.
  - v1's sanitiser markers were re-derived from v3's verdict.
  - Six `build/bad/` fixtures that v1 refused and v3 accepts became `browser/inline/` pages, each with a sanitised run as its proof.
  - 24 met `tests/pending/ownership/` fixtures moved to the corpus. The other 15 pin v3's report, with the wanted lines written as `accepted`.
- The ledger (`bench/ownership-v2-review.mjs`) now runs v3 only. It compares v3 with a frozen file of v1's list-write verdicts (`bench/ownership-v1-writes.tsv`).

**What I learned**

- A worktree based on a commit that was amended later cannot be merged with the amended commit. Every file of the slice conflicts with itself. Rebase the unpushed commit onto the new base instead.
- v1's limits (32 rounds, hoisted record reads) were refused builds of safe pages. v3 has neither limit, so those fixtures are now proofs that run.
