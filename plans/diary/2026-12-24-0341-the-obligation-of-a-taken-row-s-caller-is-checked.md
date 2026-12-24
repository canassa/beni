## 2026-12-24 03:41 CET — The obligation of a taken row's caller is checked

**What I did.** Blind round LA found that a `taken` row's obligation (the body reads the list only
through the row, once for each position) was checked by no rule, and that programs and platform
modules can reach it: any platform may declare a `taken` row. Since #3100 the list's own atoms are left
out of the tests at every call, and since #2569 accepted writes run in place, so a second take at one
position, a read through `elemAt`, `List.head`, `List.map`, an alias, a pattern's rest or an identity
helper gave a wrong answer with exit 0. I wrote the rule into the kernel (§4.3, §6 rule 10, amended
2026-12-24) and built it: `src/own/Taken.zig` reads, off the declaration's code, whether a call meets
the obligation (a top-level declaration, the list a parameter, every other mention of it a `borrowed
shallow` row's argument or the next step of a call of itself, at most one such call on a run, the position
moving one way). Only such a call leaves the list's own atoms out; at any other the whole run is read.
A take at an integer literal is read at that position of a match of the list, so two takes at two
literals stay two cells. Fixtures: `run/TakenObligation` (twins accepted), `run/TakenObligationBroken`
(15 refusals, red on the base), `build/bad/TakenTwice`.

**What I learned.** Every loop of `core/` that calls a `traverseAt` meets the rule as written, so the
check changes no verdict of core, and the gates were green but for one thing: Zig 0.17's wasm backend
miscompiles a function that returns `?i2` (`not enough arguments on the stack for i64.load`), which
only the playground's wasm tests show. `?i8` failed the same way, so `stepOf` answers an enum
now. The dead twins that read the list through `elementof` (`elemAt b 1` beside `takeAt b 0`) stay
refused: `elementof` without `position` names no position, so refusing them is what the words ask. An adversarial reviewer found that a
`borrowed shallow` row is no harmless mention when its answer holds the list's cells (`Dict.copy`,
a `shallow` `elementof`): the check now asks that its answer hold no cell of any parameter. It also
found that a row that reads a view's base outside the view breaks "once for each position": the
kernel now says a row answers no cell at an index outside the list.
