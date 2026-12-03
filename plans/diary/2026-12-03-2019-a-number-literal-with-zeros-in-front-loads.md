## 2026-12-03 20:19 CET — A number literal with zeros in front loads

**What I did**

- Issue #2747: `String.fromInt 01` built `String$fromInt(01)`. An ES module is
  strict code, so Node stopped at load with `SyntaxError: Octal literals are
  not allowed in strict mode.` The build exited 0. I reproduced it on master
  (`7088ffdf00`), in development and with `--release`.
- The same defect had two more forms: a float (`01.5`, `00.5`, `01e3`) and a
  pattern (`007 →`, which gave `n$1 === 007` or `case 01:`).
- I wrote the rule first: `language.md` §2.5 (a new row), §0, §8 and §9. A
  decimal literal can have zeros in front. They do not change its value, and
  the literal is never octal.
- The fix is one function in `src/bir/Lower.zig`, `numberText`. BIR lowering
  drops the zeros in front of a decimal literal at the four sites that copy a
  number token: an expression, a pattern, a negative pattern and a negated
  markup constant. It drops bytes and computes no value.
- Fixtures: `run/NumberLeadingZeros`, `bir/NumberLeadingZeros` and
  `fmt/NumberLeadingZeros`. With the change of `src/` reverted, the `bir`
  fixture fails on its golden, and the `run` fixture fails in the two builds.
  With the change, they pass. The `fmt` fixture pins that the formatter keeps
  `007`; it passes without the change too.
- A fourth fixture, `run/MarkupNumberConstantZeros`, runs a markup constant:
  `tabindex={010}` and the negated `tabindex={-01}`. With only the line of
  the negated constant reverted, it fails on its golden (`tabindex="-01"`).
  With the whole change reverted, the program does not load.
- I asked the owner if `01` is decimal or refused (`int-leading-zero-q1`).
  The answer was open when I wrote this entry.
- I opened #2752 and #2753 for two defects that I found on master on the way.

**What I learned**

- The issue said "`01` is 1, like Elm". Elm refuses `01`: `Parse/Number.hs`,
  `chompZero`, `Err pos E.NumberNoLeadingZero`. A claim about another
  language needs a look at that language's source before it goes into the
  specification.
- `backend.md` said that beni's numeric syntax is a subset of JavaScript's.
  Thus no phase checked the text of a number. The sentence was false only in
  strict code, and each emitted module is strict code.
- The right place for the fix was the first copy of the text, not the last.
  The emitter has four readers of BIR's number text, and the decision tree
  compares integer patterns by spelling. A fix in the printer leaves `10` and
  `010` as two edges of one `case`.
- My first three fixtures stayed green when I reverted one of the four
  changed lines, the one for a negated markup constant. A review found that.
  "Red without the fix" must hold for each changed site, not only for the
  change as a whole.
- That comparison by spelling is wrong on master for `1` and `0x1`. The
  branches `( 1, True ) → "A"`, `( 0x1, _ ) → "B"`, `_ → "C"` give `C` for
  `pick 1 False`. The comment on `sameLiteral` says that the first label
  wins, "so the answer is the same". That holds only for a `case` with one
  column (#2752).
- A markup hole with only a number literal is a constant, and a lowering
  writes the constant's text into the template. Thus `tabindex={0x10}`
  renders `tabindex="0x10"`, and the dynamic path gives `16` (#2753). The
  `dom` lowering also gives that text to a JavaScript number node, so `{007}`
  in a page had the same load failure as on Node.
- To prove a fixture red, I reverted the change with `git apply -R` of a
  patch of `src/`. All worktrees share one stash stack, so `git stash` is a
  risk there.
- A blessing run of a filtered corpus prints a `failed command` line for the
  part that wrote a golden. The step still exits 0.
