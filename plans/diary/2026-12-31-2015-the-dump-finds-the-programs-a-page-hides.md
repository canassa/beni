## 2026-12-31 20:15 CET — the dump finds the programs a page hides

**What I did** (#2872). `beni dump --stage=writes` (and its `--msg-types` form, which the page
fuzzer reads) found a program only where `main` was the constructor's call, or a value of the same
module. It now traces `main` through values of the program's other modules and platform layers,
locals, blocks, the arms of an `if` or a `case`, and the functions the program calls. The rule that
says which platform layer is the program's own code moved from the emitter to
`Session.programCode`, so the dump and the lowering use one rule. The message type is read from the
checker's type of the `update` field. Eleven pages left the `no-value-fuzz.txt` lists and their
value fuzz passes; `LocalMountedTwice` stays, for its own reason. Four pages that stop at the load
by design joined it (`DefectAtLoad` twice, `DefectAtMount`, `InitThrows`): their value fuzz had
passed without a message, because the dump gave `null` for an `update` written `λ_ m → m`.

**What I learned.**

- The issue named nine pages, and master had twelve: later merges had added three more with the
  same number. A search for the issue's number in the tree was the full list.
- An `if` gives two lines for one mount, and the fuzzer pairs lines with mounts by place. The line
  needs the arm (`"when"`), and the fuzzer sends only when all arms agree.
- The checker already keeps a type per expression in a dump, so one read of the `update` field
  replaced two special cases and also gave the types of a `_` parameter and of a program whose
  `view` is a parameter.
