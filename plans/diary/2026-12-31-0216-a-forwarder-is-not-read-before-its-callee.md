## 2026-12-31 02:16 CET — a forwarder is not read before its callee

**What I did.** A `--release` build could throw `Cannot access 'b' before initialization` as it
loaded (#2568). `Opt.eta` writes a lambda that only forwards as its callee (`backend.md` §9 item 6).
`const pong = (k, a) => ping(k, a)` reads `ping` when it is called; `const pong = ping` reads it
as the module loads. The rule had an order test for a local `const` and none for a top-level one.
Now an arrow that no function encloses becomes its callee only when that callee is a function, a
`const` of an earlier statement, or a name of a module that this one imports from. Fixtures:
`run/EtaReduceTopForwardRef`, `emit/release/EtaReduceTopOrder`.

**What I learned.**

- The pair in the issue no longer failed on master as an application: specialisation writes the
  forwarder where it is called. The defect was still there with `--library`, and in an application
  when the forwarder is taken as a value. One green program does not show that a defect is gone.
- It needed no recursion. Derived functions are sorted by name and come before all declarations, so
  `type Alpha = Alpha Beta` compared through a `where` clause threw too.
- An `import` is the only thing that orders two modules. A body that `Spec` copied can name a module
  that is evaluated later. My first rule asked for an import of the name itself. The size run showed
  it: a program that already worked grew by 6 raw bytes. The module is the right question.
