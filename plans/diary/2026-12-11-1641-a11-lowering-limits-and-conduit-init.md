## 2026-12-11 16:41 CET — A11: the lowering limits A7 left, and Conduit's init

**What I did.** Slice A11 of `plans/966-port.md` (#2883, #2884, #2886, #2917), spec first in
`browser-inline.md` §8.2, §8.4, §8.7 and `write-sets.md` §4.2 and its end. Steps side by side:
`MsgTrack` holds a part of the message by its access from the root, not by a depth on the leaf
path. A `Debug.log` `let` of a branch's `view`: one entry of its own computes it into a slot
(interface 1.45). A function a message carries: the write-set pass lists every function the
program puts in that field. A whole write by a `foreign`: class 3, since no analysis sees into
one. Conduit's `init`: a function of the program handed a command is walked with its
arguments, not through its summary. Moved `SyncKeyedPolicies`, `TemplateValue`, `LetInMarkup`
(as `LetInMarkupDom`), `StarOpaque` (from `build/bad/`); retired `dom/InPlaceAttributes` into
`InPlaceAttributesFields`. Conduit now builds on `browser-inline` under `--ownership=v2`.

**What I learned.** An effect term is a tuple headed by its marker: a walk that looks into
tuples must ask `effectParts` first, or it never sees a command. A constructor's naming in a
`case` pattern is a `ctor` instruction too, so counting namings must count patterns apart.
`Record.copy` writes every field, so a page that wants a precise write set must build its
record from its fields. A `let` an arm's root takes is evaluated with the arm and must not get a
slot. The shared build lock makes one build cost up to 40 minutes: `zig ast-check` before each
build saved two of them, a type error cost one.

The adversarial review found two defects, both fixed with a fixture: walking a recursive helper
handed a command made its recursive call `Fresh`, and a program that built before was refused
(`browser/inline/CommandThroughRecursion`: the recursive call keeps its summary); and a statement
in a `view` computed at run time crashed the compiler, older than this slice but reachable through
it (`build/bad/inline/ValueViewStatement`, class 1). Master carried conflict markers in
`plans/966-port.md` from the A10 lane; the rebase resolved them to that lane's last text.
