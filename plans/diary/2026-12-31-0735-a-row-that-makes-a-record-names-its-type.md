## 2026-12-31 07:35 CET — a row that makes a record names its type

**What I did**

- #2579: `--release` broke two sweep programs that read a record from the `foreign` row `mkG`.
  The renamer is correct. A record that an annotation names keeps its field names: direct, in a
  `List`, a `Maybe`, a record, a tuple, or through an alias. `mkG` was typed `Int → a`, so it
  named no record.
- The owner's decision: the row must name the type, and a wrong row is the platform's defect.
  `boundary.md` §4 now says so.
- `mkG` in `worded-twice.mjs` now names `PR` in an unused parameter and still answers a type
  variable, the case that the sweep needs. Of its 64 programs, 34 threw in release and now print
  the development output. The other 30 are refused, as before.

**What I learned**

- Read the row's annotation before the renamer. The issue said "a record a `foreign` answers", but
  the compiler sees only what the annotation names.
- My first comparison showed 30 refusals gone. The generator had failed (backticks in a template
  string) and my script counted a missing result as an output. A comparison must check its counts.
