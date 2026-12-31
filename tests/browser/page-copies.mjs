// The page fuzzer's copies of a build (`fuzz.mjs`, *The run*). Its own
// file so a test can run it on a root of its own, in several processes at
// once (`browser_test.zig`).
//
// Many fuzzer processes share one root, so nothing here may remove a
// directory another process can still use or make. A copy lives under the
// hour it was made in, `<root>/<hour>/<hash of the build>/<n>`, where
// `<hour>` is the time of the page divided by `age`. A prune removes only an
// hour that ended at least `age` ago, and each directory it removes it
// first takes for itself, by an atomic rename to a name of its own, so two
// prunes never remove one directory together. The one assumption: a page
// is used for less than `age` after it is made (an hour; the gates stop a
// case after 120 seconds), so no page is in an hour a prune can remove.
// A run inside
// one hour finds the copies of the runs before it at the same paths, which
// is what the driver's compile cache needs; the first run of an hour makes
// them again.
import { cpSync, existsSync, mkdirSync, readdirSync, readFileSync, renameSync, rmSync, statSync, writeFileSync } from "node:fs";
import { createHash } from "node:crypto";
import { basename, dirname, join, resolve } from "node:path";

// The wall clock, read from the file system: in the fuzzer's process `Date`
// is the pages' virtual clock (the driver's prelude, `fuzzInstall`).
function touch(file) {
  writeFileSync(file, "");
  return statSync(file).mtimeMs;
}

// `<hour>`, and `.trash.<hour>.<pid>.<i>`: a directory a prune in `<hour>`
// took, which that prune removes and, if it died, a later one does.
const hourName = /^(\d+)$/;
const trashName = /^\.trash\.(\d+)\.\d+\.\d+$/;

// A function from a page's entry file to the entry file of a fresh copy of
// its build under `root`. `age` is the length of an hour; `clock` is the
// time now in milliseconds, the file system's by default.
export function pageCopies(root, { age = 60 * 60 * 1000, clock } = {}) {
  const pagesUsed = new Map();
  const buildKeys = new Map();
  let hour;
  let pruned = false;
  let taken = 0;

  // Take `name` (an hour or a dead prune's trash) and remove it. Another
  // prune that took it first leaves this one nothing to rename. A dead
  // process with the same id may have left a trash of the same name: that
  // one is not empty, and the next name is tried.
  function remove(name) {
    for (;;) {
      const trash = join(root, `.trash.${hour}.${process.pid}.${taken++}`);
      try {
        renameSync(join(root, name), trash);
      } catch (error) {
        if (error.code === "ENOENT") return;
        if (error.code === "ENOTEMPTY" || error.code === "EEXIST") continue;
        throw error;
      }
      rmSync(trash, { recursive: true });
      return;
    }
  }

  function prune() {
    for (const name of readdirSync(root)) {
      if (name === ".now") continue;
      const match = hourName.exec(name) ?? trashName.exec(name);
      // A name of neither kind is a copy of the layout before 2026-12-25,
      // `<root>/<hash>/<n>`, which no process makes now.
      if (match === null || Number(match[1]) <= hour - 2) remove(name);
    }
  }

  return function pagePath(entry) {
    const build = dirname(resolve(entry));
    if (!pruned) mkdirSync(root, { recursive: true });
    hour = Math.floor((clock === undefined ? touch(join(root, ".now")) : clock()) / age);
    if (!pruned) {
      pruned = true;
      prune();
    }
    let key = buildKeys.get(build);
    if (key === undefined) {
      const hash = createHash("sha256");
      const walk = (dir) => {
        for (const name of readdirSync(dir).sort()) {
          const p = join(dir, name);
          if (statSync(p).isDirectory()) walk(p);
          else hash.update(`${p.slice(build.length)}\0`).update(readFileSync(p)).update("\0");
        }
      };
      walk(build);
      key = hash.digest("hex").slice(0, 32);
      buildKeys.set(build, key);
    }
    const n = pagesUsed.get(key) ?? 0;
    pagesUsed.set(key, n + 1);
    const dir = join(root, String(hour), key, String(n));
    if (!existsSync(dir)) {
      // Made beside its place and renamed into it, so no process sees half
      // a copy. The name is this process's, but a dead process with the
      // same id may have left one.
      const temp = `${dir}.${process.pid}.tmp`;
      rmSync(temp, { recursive: true, force: true });
      mkdirSync(dirname(temp), { recursive: true });
      cpSync(build, temp, { recursive: true });
      try {
        renameSync(temp, dir);
      } catch (error) {
        // Another process made the same copy first: a rename onto a
        // directory that is not empty.
        if (error.code !== "ENOTEMPTY" && error.code !== "EEXIST") throw error;
        rmSync(temp, { recursive: true });
      }
    }
    return join(dir, basename(entry));
  };
}
