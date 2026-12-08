## 2026-12-04 00:49 CET — A number constant in an attribute is the text of its value

**What I did**

- Reproduced #2753 on `origin/master` (`5e804b31a1`): `<p tabindex={0x10}>` rendered
  `tabindex="0x10"` on the `ssr` lowering.
- Ran a scratch vocabulary with an `Int` and a `Float` attribute. The defect was
  wider than hex: `-0`, `1.50`, `1e3`, `1E3`, `1e21`, `-0.0` and `1e999` showed
  their spellings too. The dynamic attribute showed `0`, `1.5`, `1000`, `1000`,
  `1e+21`, `0` and `Infinity`.
- Added `numberText` to the lowering interface (`src/markup/Interface.zig`,
  version 1.42). It gives the text of `"" + n` for the number that a literal
  names. `Constant.text` stays the JavaScript spelling.
- Changed four writers: the attribute in `ssr`, `dom` and `inline`, and the
  content of a `raw` attribute in `ssr` (`<i inner={0x10} />` gave
  `<i>0x10</i>`). The issue did not name the fourth.
- Added `run/MarkupNumberConstants`, `browser/dom/NumberConstants` and
  `browser/inline/NumberConstants`. Each shows a constant beside the same value
  written at run time. Each failed with the changes under `platforms/` removed
  and passed with them.
- Compared `numberText` with Node 24 on 1 087 980 random literals in a one-time
  test: 0 differences. The test and its data are not in the repository.
- Amended `boundary.md` §9.4.2 and §9.4.6, `language.md` §11.5, `backend.md`
  §15.3 and §15.6, and `browser-inline.md` §8.2.
- `zig build gates -j2` gave exit 0 on the final tree. The two pages passed in
  headless Chrome (`zig build test-browser -Dcorpus=NumberConstants`). The three
  fixtures passed on the LLVM build of the compiler
  (`zig build test-blackbox -Dllvm -Dcorpus=NumberConstants`).
- Opened #2764 for a defect beside this one, which I did not change.

**What I learned**

- The oracle for a constant attribute is the dynamic write, `"" + v`
  (`backend.md` §15.3), not `String.fromFloat`. The two differ for a whole
  `Float`: `1000` and `1000.0`. Cesar decided on the dashboard
  (`markup-number-const-q1`) that a `Float` attribute keeps `"" + v`.
- One text cannot serve the literal in code and the text in markup. `{-0}` is
  `-0` as a literal and `0` as text, and `{1e999}` is `1e999` and `Infinity`.
  Thus the interface keeps the spelling and adds a function for the text.
- No shipped vocabulary declares a `Float` attribute. A fixture that needs one
  carries its own `platform/` with a vocabulary module.
- A `raw` attribute in the root package is the warning `raw_markup_attribute`.
  A fixture that must build clean puts the markup in a module of its platform.
- Neither mode of `std.fmt.float.render` is JavaScript's layout. `.scientific`
  gives the shortest digits and the exponent, and ECMAScript's
  `Number::toString` rule places the point.
- Zig 0.17 has no `**` operator. A test builds a long string with `@memset`.
- The bake path (`Writes.bakeText`) makes its text from the `Int` value and
  bakes no `Float`, so it never had this defect.
- ECMAScript lets an engine round a decimal literal of more than 20 significant
  digits at digit 20. V8 reads the whole literal, as `numberText` does.
- A long literal is evidence of that only when a late digit decides its
  rounding. My first one, `0.1234567890123456789012345`, gives the same double
  when it is cut at digit 20, so it could not fail. The fixtures now hold
  `9007199254740993.00000000001`: it is `9007199254740994`, and
  `9007199254740992` without its last digit.
- On `ssr`, a `Bool` constant in a `raw` attribute writes nothing, and the
  dynamic one writes `true`. That is #2764. I did not change it here.
