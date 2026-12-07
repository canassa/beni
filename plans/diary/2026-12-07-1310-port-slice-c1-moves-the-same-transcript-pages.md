## 2026-12-07 13:10 CET — Port slice C1: the groups A and B pages move

**What I did**

- Moved the 189 pages of the plan's §2.2 groups A and B (less the four example
  pages) to `browser/inline/`, each ledger line changed from `blocked C1` to
  `moved <target>` with the way it moved in its state cell.
- 170 pages needed no new file. 55 `inline/` pages had the same source as the
  old page; 99 more had it but for the leading comment (and some of those `dom/` pages differ also in `Browser.program`
  written `Tea.sandbox`), 6 were project directories. Their sources, steps
  and goldens were compared by a script (comments stripped, then the exact
  golden for group A and a form-normalised golden for group B). A `dom/` page
  and a `tea/` page of one name were both merged where they have one source.
- 7 pages with no same-named inline page were copied, and 12 whose
  same-named inline page is another page (different source, or steps with
  cases the inline page lacks) were copied under `<Name>Dom` or `<Name>Tea`.
- Group B goldens of the three new pages (ControlledRemoved, PressMovesFocus, KeyedInPlaceDom) were blessed after reading each
  diff against the old golden: only `<!---->` markers, an empty text, a
  joined text. The ten added `ownership-v2-known.txt` lines are the
  `entry` demand v2 does not make, the reason the old pages' lines carry.

**What I learned**

- A name is no proof of coverage, and neither is the absence of a name: five
  group A pages looked new because the `inline/` copy is a project directory.
- With the v1/v2 parity net on, no page failed for another reason than its
  missing `ownership-v2-known.txt` line.
- The reviewer caught two mistakes of mine: `tea/InlineRouter` was already the project `inline/Router/` (I had copied it again), and `tea/Router` took the stem of that project. I looked for an existing directory of the page's name only for pages with no `.beni` of that name; a new page now also must not share a stem with a project.
