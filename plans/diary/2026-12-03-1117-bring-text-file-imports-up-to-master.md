## 2026-12-03 11:17 CET — bring text-file imports up to master

**What I did**

- Merged `origin/master` into `feat/text-file-imports` (#1283, #1275), a month behind. Conflicts:
  `backend.md` (the text-import paragraph now stands at the end of §15, before the new §16),
  `diagnostic.zig` (`text_import_failed` appended after `trusted_types_sink`, never inserted),
  `artifact_bytes.zig` (master had reached 30; the feature is 31), two platform tests (both sides
  kept), and `tests/blackbox/run-hashes.txt` (kept deleted, with the fixture's `_expected.run-hash`:
  run hashes live outside git since #875).
- Bumped `Key.key_version` 6 → 7: the checked key's `source_hash` term hashes the text files of a
  module that has any, which is a recipe change (`fast-compiler.md` §8, amended).
- Moved `text_import_failed` from the head of `language.md` §10's catalogue to its last line, with
  a row in the layout table.
- Found why CI was red on 2026-10-30: the PR took the watch digest AFTER the first build, so an edit
  made right after `beni: built in` could be folded into the digest and never rebuilt — the
  `build --watch rebuilds after an edit` test raced it. Now the trees are polled before each build,
  and each text import is stat'ed by the session before it reads the bytes; the watcher's "before"
  digest is the trees plus those stats (`frontend.md` §10.3, added).
- The diagnostic now spans the whole path literal and says "I cannot find the file" or "is a
  folder" in words. Corpus fixtures `check/bad/TextImportMissing` and `TextImportNotUtf8`.
- `skills/beni/`: a *Text files* section in `project.md` with a gated `refused=text_import_failed`
  block, pointers from `syntax.md` and `webgpu-render.md`, and "text files" in SKILL.md's entry
  for `project.md` (SKILL.md had 4 bytes left under its 8 000 cap; `websocket.md`'s entry paid).

**What I learned**

- A watcher's digest must be the state the build READ, not the state after it: polled after, it
  swallows any edit made between the build's read and the poll, and a test that edits as soon as it
  sees the status line hits that window.
- SKILL.md is at its size cap (7 997 of 8 000 bytes) and `syntax.md` at its 300-line cap (296):
  a new feature's text goes into a topic file with room.
