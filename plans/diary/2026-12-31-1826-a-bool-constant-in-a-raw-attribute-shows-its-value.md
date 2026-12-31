## 2026-12-31 18:26 CET — A Bool constant in a raw attribute shows its value

**What I did**

- Reproduced #2764 on `origin/master` (`ceac1cd541`): on `ssr`, `<u inner={True} />`,
  `<u inner={False} />` and `<u inner />` each gave `<u></u>`, and the dynamic values gave
  `true` and `false`.
- Changed the `raw` arm of `attributeItem` in `platforms/node/zig/ssr.zig`: a `Bool` constant is
  the content `true` or `false`.
- Added `run/MarkupRawBoolConstants`. It fails without the change, in the development build and
  in the release build, and passes with it.
- Added the page `RawBoolConstants` for `dom` and for `inline`. Those two lowerings write the
  constant as a JavaScript literal and needed no change.
- Amended `language.md` §11.5 and `backend.md` §15.6.

**What I learned**

- A `Bool` constant of the lowering interface has an empty `text`. Its value is in `bool`, so a
  lowering must not read `text` for each kind of constant.
- #2764 says that `inline` refuses a `raw` attribute. That was true when it was written; `inline`
  builds one now.
- A new page under `browser/dom/` needs a line in `tests/corpus/browser/ported.txt`, and the
  `moved` target of that line needs its golden first. The ledger check runs before
  `BENI_WRITE_EXPECTED=1` writes a golden, so I wrote the two goldens by hand.
