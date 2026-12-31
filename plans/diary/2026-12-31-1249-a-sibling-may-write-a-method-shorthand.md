## 2026-12-31 12:49 CET — a sibling may write a method shorthand

**What I did**

- #2690: check 3 of a sibling `.js` file refused `write(chunk, encoding, callback) { … }` in an object
  literal or a class body. It read the name and each parameter as a reference. Reproduced on master.
- `src/js/Sibling.zig` now makes one pass over the brackets and decides what each brace opens. No
  statement stands directly in an object literal or a class body, so `name(…) {` there is a method.
- Only the names that a parameter binds are bound. A default value and a computed key are still read
  as references, and the method's name is a key that covers nothing.
- `async` counts as a keyword now, and a name after `#` is no reference. `async (a) => a` was refused too.
- Fixtures: `run/ForeignMethodShorthand` runs each form in both modes, and `build/bad/ForeignUnboundInMethod`
  has six real unbound references in and around methods. `boundary.md` §4 and §8 state the rule.

**What I learned**

- `js/Minify.zig` already decides object literals, class bodies and methods for the worker realm check, by
  the same rule. It refuses a file it cannot read; check 3 must answer for every file.
- The older code for `function`, arrows and `catch` binds every identifier between the parentheses. So
  `p.catch((e) => process.exit(1))` and a default value `= process.pid` pass the check. That is #3481.
- Class fields and `function*` parameters are still refused: #3482.
