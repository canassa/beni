## 2026-12-25 13:50 CET — the page fuzzer's copies are safe across processes

**What I did.** Fixed #2167 and #2189. `pagePath` in `tests/browser/fuzz.mjs` pruned a
build's copies by the age of its `.used` file with `rmSync`, while other fuzzer processes
copied into, renamed into and read the same directory. I found five routes: two prunes of one
directory, a prune against a copy being made (the `ENOTEMPTY` of the issues), a prune of a
copy another process had just handed to its page (no error there, the page loses its files),
a catch on the rename that took any error, and a directory with no `.used` that was never
pruned. The code is now `tests/browser/page-copies.mjs`, with the root, the age and the clock
as parameters. A copy lives under the hour it was made in, `<root>/<hour>/<hash>/<n>`; a prune
removes only an hour two back or older, and first takes each directory by an atomic rename to
a name of its own. The rename into place names `ENOTEMPTY` and `EEXIST` and re-throws the
rest. Two tests in `browser_test.zig`: six processes for forty rounds on one root (31 faults
on the old code, 0 on the new), and what one prune removes.

**What I learned.** A test of a prune must read the pages after it, not only check that nothing
threw: the most common fault of the old code was a page whose files went after `pagePath` had
returned, and no call failed. Without a lock, the safe rule is that a prune never touches a
name that a live process can still make or use, and a time level in the path gives that for
the price of one cold compile cache an hour. Its one assumption is that a page is used for less
than an hour after it is made, so each page takes the hour of its own time, not the process's.
