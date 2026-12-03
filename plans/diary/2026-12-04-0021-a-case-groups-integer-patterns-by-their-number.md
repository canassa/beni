## 2026-12-04 00:21 CET — A case groups integer patterns by their number

**What I did**

- #2752: `case ( a, b )` with the rows `( 1, True )` and `( 0x1, _ )` printed
  `A, C, C`. It reproduced on master (`5e804b31a1`) in development and in
  `--release`.
- `src/js/Decision.zig`: `sameLiteral` and `HeadContext.hash` now use one
  key, `IntKey`. The key of an integer pattern is the JavaScript number that
  its spelling writes: the nearest double, with `-0` as `0`. Before, the key
  was the text, so `1` and `0x1` were two labels of one `switch` and the rows
  under the second label were never tried.
- `nearestDouble` reads the digits with integer arithmetic only, for a
  spelling of any length.
- The checker's `parseInt` moved from `Exhaustive.zig` to `Bir.intValue`. A
  unit test in `Decision.zig` holds the two readers together.
- `tests/corpus/run/CaseIntSpellings`: ten functions that were wrong before
  (decimal and hex, three hex spellings, a nested column, a list head, a
  negative, the three zeros, a `Float` scrutinee, two integers that are one
  double, two spellings of 2^128) and three pins of what was right.
- `backend.md` §7 has the rule. `src/beni.zig` lists `js/Decision.zig`.
- I opened #2763: past 2^53 the checker and the write-set pass compare the
  integer, and the program compares the double.

**What I learned**

- Zig 0.17's `std.fmt.parseFloat` rounds a hex integer of more than 16
  digits wrong. `0x` and 34 `f` gives `0x486ffffffffffffe`; the correct
  double is `0x4870000000000000` (2^136). I saw it in Debug and ReleaseSafe,
  with and without LLVM. The decimal path was correct for each vector that I
  tried. My first version used it, and the gates caught it.
- `-Dtest-filter` compiles only what `src/beni.zig` lists. A test in a file
  that only another file imports is not in the run, and the run exits 0. Two
  filtered runs "passed" a test that the full gates then failed.
- A `case` of one column cannot show two spellings: the checker refuses the
  second one as `redundant_pattern`. A fixture needs a second column.
- On the safe compiler, a `case` of 20 000 literal rows costs 2 337 M
  instructions on master. An `i128` parse per key added 8.6%, a limb reader
  6.1%, and a reader with a one-limb fast path 3.3%. Ordinary programs moved
  by 0.01%.
- Zig 0.17 has no `**`. A comptime function with `@splat` makes a repeated
  string.
- `docs/design/backend.md` has double-encoded text (#886). Anchor an edit
  there on ASCII text.
