## 2026-12-28 00:15 CET — CLAUDE.md says what the ownership checker does now

**What I did**

- Rewrote three paragraphs of `CLAUDE.md` for the head that round sets U and
  V confirmed (`451ce8439f`): *`List` is a plain array* (the trie is gone, a
  view is never written, `$plain()` stays until #3131), *The ownership
  checker* (every build enforces, records in place on `browser-inline` only,
  the `dom` and copying-oracle exemptions, core checked, platform words
  trusted, the reserve rule and the `entry` exemption), and rule 8's line on
  field identity.
- Rewrote the description of #2585: what it is now, the deletions, the
  measured gains, round sets U and V, the owner's decisions and the issues
  left for after the merge.
- Changed no file under `src/`, `core/`, `platforms/`, `build.zig` or
  `tests/`, so the build id stays the same.

**What I learned**

- `--records-in-place` is still a hidden flag. A record is written in place
  only where the markup lowering takes a key's leaf fields
  (`Session.recordsInPlace`), so on `node` a record update is still a spread
  (#3114).
- The `"lists"` manifest key is not refused: `Manifest` ignores it as an
  unknown key.
