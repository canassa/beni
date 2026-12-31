## 2026-12-31 15:52 CET — a constant parameter keeps an argument that throws

**What I did.** #2713: `--release --allow-debug` printed `1,2,5,5` where the development build
throws `TODO: boom`. `Spec.rewrite` drops a parameter that every call passes the same literal. A
call that never gives a value is ⊥, and ⊥ joined with `5` is `5`, so `List.push`'s element counted
as the constant `5` and `boom 200` went with it. The rule for a parameter nothing reads asks
`argEffects` first; the constant rule did not. Now `argEffects` also says `stops` (an argument
that may do something and is ⊥), and such a parameter stays. Four `run/` fixtures, each red before;
`backend.md` §9 amended. No `emit/release/` golden moved, and `bench/corpus`, the examples and
every `run/` and `browser/` program that builds are byte-identical, the four new ones aside.

**What I learned.** The issue says no user can reach it, because `--release` refuses `Debug`. A
recursion with no end is ⊥ too: `List.push l2 (deep 0)` printed `1,2,5,5` under plain `--release`,
where the development build overflows the stack. `arg_effect`, the solver's own column of the same
question, was filled and never read since the rounds of the pass went away.
