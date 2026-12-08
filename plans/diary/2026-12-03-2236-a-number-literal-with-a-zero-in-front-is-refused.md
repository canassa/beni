## 2026-12-03 22:36 CET — A number literal with a zero in front is refused

**What I did**

- The owner answered `int-leading-zero-q1` with B: the compiler refuses `01`,
  as Elm does. The entry of 20:19 describes the other rule (`01` is decimal
  1). That rule did not merge. This entry corrects that entry: `numberText`
  in `src/bir/Lower.zig` is gone, and so are the fixtures
  `run/NumberLeadingZeros`, `bir/NumberLeadingZeros`,
  `fmt/NumberLeadingZeros` and `run/MarkupNumberConstantZeros`.
- I restored `src/bir/Lower.zig`, `src/js/JsIr.zig`, the design documents and
  the skill from master. Then I wrote the new rule from that state.
- The rule came first: `language.md` §2.5. The grammar has a `decimal`
  production (`0 | [1-9] [0-9]*`), and a new row says that a `0` in front of
  a digit is `invalid_number`. `backend.md` §9 has one dated paragraph: "a
  subset of JavaScript's" is true now, because the lexer refuses the one
  form that made it false.
- The lexer change is in `scanNumber` (`src/lex/Tokenizer.zig`): one boolean,
  read before the scan and applied after it. The token still covers the
  whole literal, so the parser reports nothing more.
- The message is new. It shows the number to write (`007` gives `7`, `00.5`
  gives `0.5`), but only when the zeros are the one defect. `01abc` and `01e`
  keep the old message.
- Fixtures: `parse/bad/NumberZeroInFront` has seven refused literals, two of
  them in patterns, and a line of valid forms that must not be reported.
  `run/NumberZeroForms` prints the valid forms with a zero in the two builds;
  I wrote its expected output by hand. With the change of `src/lex` reversed,
  the `parse/bad` fixture fails with `UnexpectedExitCode`.
- The program of #2747 now stops at `beni build` with exit 1, in development
  and with `--release`, and the build writes nothing.

**What I learned**

- The tag cannot be set to `invalid` at the start of the decimal branch. The
  fraction and the exponent set the tag again, so `00.5` and `01e3` pass. The
  decision must be applied after the scan.
- The refusal is smaller than the first rule was: about ten lines in one
  function, against four call sites in lowering and amendments in three
  documents. Each later phase keeps its old guarantee with no change.
- A number that a message tells the reader to write must be valid itself.
  For `01abc`, "write `1abc`" gives a second error. The helper returns a
  number only when the rest is a whole decimal literal.
- The skill's `references/syntax.md` can have 299 lines at most
  (`skill_test.zig`). A `refused=invalid_number` block put it at 304 lines,
  so the skill has only the sentence. In the red run that block failed too:
  such a block is a good second proof where a file has room.
- The tuple index had this rule already, under its own code: `.00` is
  `invalid_tuple_index` (`language.md` §6.4). I did not find that when I
  wrote the first rule. A search for the same rule in a neighbour part of
  the grammar comes before a new rule.
- I implemented the recommended option while the question to the owner was
  open, and the answer was the other option. The cost was a second round of
  gates and review. When an issue rests on a claim about another language,
  and that claim is false, the question goes out before the work starts.
