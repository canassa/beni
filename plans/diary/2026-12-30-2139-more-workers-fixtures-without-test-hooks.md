## 2026-12-30 21:39 CET — more workers/ fixtures without test hooks

**What I did.** #2357. 14 more `workers/` fixtures begin with `{"hooks": false}`, so 15 of 22
are built as a user builds them. The 7 others drive a hook and keep `--test-hooks`:
`CrossRequest`, `DefectIsolation`, `ObjectAlarmTooFar`, `ObjectCounter`, `ObjectHibernate`,
`ObjectIsolation` and `ObjectWake`. For a Worker with no mark, the driver now prints the
lines of `out` before those of `err`, and `"until"` counts only a line that came since its
step began. Each step that causes a console line names it with `"until"`.

**What I learned.** With the fix of #2019 taken out of the compiler, 11 development cases fail;
before this change only `ObjectDevImport` did. I ran the scripts of the 7 hook fixtures without
their hook steps, on a build with the flag and on one without it. The answers and the console
lines are the same, except in `ObjectCounter`, whose 50 ms tick fires for real on the plain
build. Miniflare destroys the Worker's two pipes in `dispose()`, and they give no `end` and no
`close` event. So nothing can wait for the last console line at the end of a run: the step that
causes the line must wait for it.
