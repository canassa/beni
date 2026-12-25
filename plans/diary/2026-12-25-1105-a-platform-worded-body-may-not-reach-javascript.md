## 2026-12-25 11:05 CET — A platform's worded body may not reach JavaScript

**What I did.** Built the owner's reserve rule of 2026-12-25 (#3184): outside
core, a declaration with ownership words whose beni body reaches JavaScript
(`Check.reachesJs`) is refused at its name with a new code,
`worded_body_calls_javascript`. The message names the callee through which the
body reaches it (`Mod.js_via`), or says that it is code the checker cannot see,
and tells the author to write a `foreign` or drop the words. Core keeps its 40
mixed rows and is judged as before. The five shipped rows of that shape:
`Hosted.compare` and `Ssr.render` are `foreign`s again (siblings `Hosted.js`,
`Ssr.js`); `Node.print`, `Node.printLines` and `Node.exitWith` lost their words,
and `printLines` reads its list's length with `List.length`. One shape is
exempt, and that is my reading for the owner, not a decision: a row whose only
word is `entry` on its record (the runtime's protocol, rule 13), which covers
`Browser.program`/`hosted` and the `Tea` constructors of `browser-tea` and
`browser-inline`. Kernel §6 rule 10 has the amendment, with the list of core's
mixed rows and why no #3178/#3183/#3184 route reaches one; language.md,
backend.md §4, boundary.md §4 and the skill have the code. The skill test
learned `package=platform` blocks. The test-platform fixtures of the mixed-body
readings are now refusals with the new code; #3183's two top-level forms joined
`run/WordedRowJsNestedLoan`. The first adversarial review found that the
exemption let an `entry` row of two parameters hand its record to JavaScript
(a wrong answer, older than this change): it now needs one parameter
(`build/bad/WordedEntryRowJs`, #3189 for the part that stays).

**What I learned.** Dropping the words is not free: `Hosted.compare` without
`borrowed` newly refused two writes in `browser-inline`'s `Inline.beni`, and
`Ssr.render` without them failed two `run/` fixtures, so both went back to
`foreign`. A `foreign` that names `Order` makes the type JavaScript-visible and
keeps its string tags in release; a beni wrapper that hands a polymorphic
`foreign` the three orders costs more bytes than that, and a parameter of a type
variable with no word counts as unseen code, so the wrapper itself was refused.
Making `browser-inline`'s `Tea` constructors `foreign impure` pulls the Task
runtime into every release page; the `entry` exemption avoids that. A body that
calls a row of a module with no contract (a layout past its limit) is "reaching
JavaScript" for `reachesJs`, so the message has to say "code the checker cannot
see" there.
Only a one-parameter `entry` row goes through the runtime's protocol
(`Frame.entryCall`); `Prepass.entryProtocol` accepts any arity, so "entry" in a
contract does not mean the call reads it as one.

Four adversarial reviews in all:
- The second found that an `entry` row called through a function value (`apply Ep.keep`) reads its record as `borrowed`. The hole is older than this change, and a `foreign` entry row has it too. Reading the record as wordless in the row's contract closed it, but that contract is also what the row's own word check compares against, and every `browser-tea` `Tea` row failed. So it went back out, and is #3190.
- The fourth found a function that a wordless `foreign` answers (`k = later ⊤; k λ⊤ → … xs`). The reference to `later` was handed nothing with a cell, and its type holds none, so the rule missed it. Only the false-word comparison refused it. Such a reference now counts (`Check.answersFn`). Core's 40 mixed rows did not change, and no dump moved.

A "no cell in the types" test misses functions: a function value has no location, yet it is what keeps a loan.
The fifth review found the same shape behind a method call (`k = h.getK`): a dispatch site is no `top` reference. A method call is now read by its own type, which is its answer.
