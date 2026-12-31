## 2026-12-31 08:34 CET — three ready branches take master again (#3401, #3394, #3381)

**What I did**

- Merged `origin/master` (`97d0372052`) into three pull requests that conflicted, with a merge commit and no
  rebase.
- #3401: seven worker goldens. Each takes master's file with the build part masked, and is then the file that the
  branch already had.
- #3394: the interface format. Master used 26 and 27, so the `native_table` column is format 28.
- #3381: two ownership goldens. Master removed the `runs-on` mark, and the branch moved the fresh ids. The merged
  files have both changes.

**What I learned**

- A golden that both sides changed can be merged by hand when each side changed another part of the line. Write the
  expected file first and let the harness compare it. A pass then proves both changes, and a blessing proves nothing.
- Master builds with `zorg` since #3365. A gate command from before that names `zig`, which the shell of a merged
  tree does not have.
