## 2026-12-24 03:38 CET — A worded body that reaches JavaScript writes no parameter

**What I did.** I built the rule of kernel §7, *A worded body is not trusted for a write*, which was
written down on 2026-12-23 but had no code. Code reader cr63 found the hole: a platform row whose words
call a parameter `borrowed`, and whose beni body calls a foreign with no words (`peek ys`) and pushes onto
that parameter, edited the caller's list in place. The plain and release builds printed `1,2,3,2;4`. The
rule 10 check skips such a body, the walk accepted the push on the parameter's ground, and callers read
only `borrowed`. `Check.untrustedWrites` now refuses each line of such a body that the walk accepted on
ground `param`, with the new cause `words`, in every package (#3134). The fixtures are
`run/WordedBodyJsWrite` (five rows: a push, a helper that writes, a spread, a field, `map` over the
elements), `build/bad/WordedBodyJsWrite` (cr63's pair) and `run/WordedBodyJsFresh` (writes of what the
body made, accepted and sanitised). No dump of the 3 515 roots of `bench/ownership-dumps.mjs` changed, so
`core/` and the shipped platforms had no such line.

**What I learned.** The first version also refused `callback-param` lines, and it refused eight lambdas
of `browser-tea`'s `Tea.element`, whose `state` the runtime hands them. A lambda's parameter does not
rest on the worded declaration's callers. The walk judges every call of the lambda and every callee that
gets it (`call go xs` and `call List.map xss[*]` are refused where they rest on a parameter). A lambda
that writes its parameter and escapes is refused already. cr63's other lead, a body that reaches
JavaScript and answers its parameter as `fresh`, is a real hole (`1,2,3,9;1,2,3,9`). The same fix does
not apply, because the body makes no write. I also tried to compare the walk's answer sources with the
words. Twenty rows of core were then refused (`List.copy`, `push`, `Ref.get`, `Task.spawn`, …), because
worded callees such as `Js.from` and `Js.to` bring their words into the walk. So the walk is no lower
bound for answers. The adversarial reviewer found the keep twin: `Ref.set r xs` in such a body, worded
`borrowed`, and the caller then pushes onto `xs`. Rule 10 applied per location (compare the words at
every location that no JavaScript sees) would close both. The second reviewer found the rest of the
class: what such a body hands its callbacks, and how often it runs them (`cellupdate`, `once taken`),
which a caller also trusts when it writes in its lambda. So every contract fact of a worded body that
reaches JavaScript, other than its lines, is trusted. A fix needs a provenance for each fact, and that
needs a decision: #3135. The third reviewer found that the rule refused a send of a parameter, which
is no write (a send asks nothing of the sender, kernel §6.13); the rule now leaves a send's line alone.
The fourth found a real hole in the `callback-param` exemption: the ground maps every `.param` of a
lambda frame to `callback-param`, a capture and the answer of a captured function included
(`f i = List.push (g ⊤) i`, with `g` the declaration's function parameter). `Frame.restsOnCapture`
now marks such a line, and the rule refuses it. Only a lambda's own parameters stay exempt. The fifth
found that the mark costs n³ on a chain, uncharged, in every program; it now runs only in a worded
declaration and reads each run once while it finds nothing. It also refuses a local function's write
of what another local function answers, which is safe: #3146, precision.
