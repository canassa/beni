## 2026-12-31 21:47 CET — a declaration tagger is proven as a lambda is

**What I did.** #3514: the direct send leaves out a subscription tagger that `Writes.funTotal`
proves. A lambda or local function was walked by `bodyTotal`, which takes a record update or a
`++` since #3502. A declaration was read only by the checker's total bit, and Totality calls a
write in place not total, and a core writer (`List.push`) never total. So a safe declaration
tagger, or a lambda that called `List.push` by name, was class 4 in a `Tea.application`. New
`Writes.declProven`: the total bit, a `foreign pure`, or a function whose body `bodyTotal` proves,
with a memo that makes a cycle no proof and a depth bound of 256. `funTotal`'s `.top` and
`bodyTotal`'s call and method targets ask it; reads still need the total bit. Page
`browser/inline/ApplicationTaggerDeclWrites` (class 4 on master). A generated sweep of 134
`onResize` pages moves 14 from class 4 to building, and nothing else.

**What I learned.** Core's writers need no list of names: walking their bodies gives the answer
the checker would give without its writer rule. `List.push` is a `Js.pure` body, `Dict.insert` a
`foreign pure` row, and `List.update` and `Dict.update` call the function they are handed, so the
walk refuses those on its own.
