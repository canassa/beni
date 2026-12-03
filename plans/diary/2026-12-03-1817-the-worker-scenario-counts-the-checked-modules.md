## 2026-12-03 18:17 CET — the worker scenario counts the checked modules

**What I did**

- Answered the fourth review pass on pull request #2722 (issue #2124). It
  found no defect. It said that the worker scenario held less than its
  comment said: the warm run did not show which modules were checked, and
  the run after the edit could be a repeat of the warm run.
- The scenario "worker Wire says nothing about a type that its module
  reported as too deep to read" now reads `modules_checked` from the
  profile of each run: 1 in the warm run (the module with the error), 2
  after an edit of the importer.
- Added a fourth run to it, after a probe that the advisor asked for. The
  type holds a function behind the too-deep part. When the type is fixed
  (250 levels), the importer is checked again and `Wire` refuses the
  function. So the cache does not keep the quiet answer about the hole. I
  measured the same with a module whose record is equal before and after
  the fix.
- Corrects the entry of 17:44 today: the scenario has four runs with one
  cache, not three.

**What I learned**

- A check that says nothing can be kept by the cache. Before I make a
  check quiet, I must test the run after the cause is fixed, with the same
  cache. The dangerous result is exit 0.
- A test with a warm cache must count the checked modules. The messages
  alone do not show which run took a module from the cache.
