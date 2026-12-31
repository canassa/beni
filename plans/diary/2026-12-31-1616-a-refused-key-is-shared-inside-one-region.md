## 2026-12-31 16:16 CET — An expansion with a refused key is shared inside one region

**What I did.** A diamond of aliases over a body with a refused `Dict` key (#2716) expanded 2^n
bodies: `checker-v2.md` §7.4 shared only clean expansions, so that each application got its
message. All issues of one expansion have the region of one written type, and the module reports one
message for each region. So `Types.Builder.apply` now shares such an expansion inside its region, and
reads it again at another region. The key also has the key heads of the hidden and forwarded
arguments, because a requirement that was not lifted can refuse one of them. 66 small programs (11
forms, depths 1 to 6) and three two-module programs give the same bytes as master in `check` and in
the interface dumps. The new perf scenario costs 28.8 M / 39.7 M instructions at depth 100 / 200.

**What I learned.** `TypeStore.resolved` writes: it compresses the alias chain that it reads. The
only `err` of a type can be in a link of that chain, and publication scans the links. My first
version looked up its key with `resolved`, and a type that master published as `<error>` was then
published as readable. The messages of `check` were not enough to see it; the interface dump was. I
also ran an exponential program on master with no memory limit, and it used 10 GB of a shared
machine. A probe of such a program needs a time limit and a memory limit, also when its only purpose
is to show that it does not end.
