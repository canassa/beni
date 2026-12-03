## 2026-12-03 17:44 CET — a late depth note is asserted, and the cache keeps the error

**What I did**

- Answered the third review pass on pull request #2722 (issue #2124). It
  found no defect and asked me to confirm two things.
- First: does an importer still know the error of its dependency when the
  dependency comes from the cache? Yes. A module with an error is checked
  again in each run: a warm `check` reports `modules_checked` 1. The
  scenario "worker Wire says nothing about a type that its module reported
  as too deep to read" now runs three checks with one cache: cold, warm,
  and after an edit of the importer only.
- Second: can a reader note a depth after the last report of P8? I found no
  such reader. A safety build now asserts it
  (`Module.assertDeepNotesReported`): a note after the last report must
  repeat a place that has its message.
- Changed one sentence of `checker-v2.md` §7.4. With an error in a
  dependency, `Wire` knows that an error is there. It does not know that
  the error is the one of this hole.

**What I learned**

- "I found no path" is the answer of a reader. An assert in a safety build
  is the answer of each gates run after this one. When the reviewer and I
  can only read, add the assert.
- A warm cache is a second program. A rule about what an importer knows
  needs a test with a cold run, a warm run and a run after an edit of one
  module.
- The words "the message is there" said more than the code knows. Write
  what the test in the code proves, and no more.
