## 2026-12-31 19:21 CET — the Chrome corpus follows the platforms its pages are built for

**What I did**

- `ci.yml`'s `runtime` list selects the Chrome corpus on a pull request. It named
  `platforms/browser` alone. It now names `browser`, `browser-inline`, `browser-base` and `html`
  (#2824).
- Ran the job's own pathspecs over merges on master. #3305, #2911 and #2891 changed
  `browser-inline` and were not selected; #3400 and #3434 changed only `browser-base` among the
  platforms and were not selected either. All five are selected now.

**What I learned**

- A git pathspec names a directory, not a prefix: `platforms/browser` does not match
  `platforms/browser-inline/`. When a platform is split, as `browser-base` was on 2026-11-09, each
  path list in CI needs the new directory.
- `browser-tea` stays out of the list on purpose: a pull request runs `browser/managed/` and
  `browser/inline/Worker*` only, and none of these pages is built for it.
