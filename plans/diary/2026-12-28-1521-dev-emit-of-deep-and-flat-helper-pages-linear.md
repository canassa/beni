## 2026-12-28 15:21 CET — dev emit of deep and flat helper pages linear

**What I did**

- Took #3280 and #3279 (blind round V). A `browser-inline` page of many helper calls built in
  development in time quadratic in its calls. Since the ownership merge it also used more memory
  than before it (s2: 690 MB before the merge, 995 MB after). A W100 D6 F3 page threw
  `RangeError: Maximum call stack size exceeded` when it loaded in development, and mounted in
  release.
- Found the causes with `perf record -e cpu-clock:u` and `-e page-faults:u` on azathoth (no call
  graphs there), and with `--self-profile` phase times. Each cause was a scan of all calls or holes,
  made once for each call or hole:
  - `functionReads` and `writeFunction` filtered every write of a function for each context, and
    `memos`, `letsOnce` and `contextOrder` did the same;
  - `writePrepared` allocated and walked arrays as long as every context and write of the page,
    for each prepared function;
  - `Lower.markupParamRead` and `markupArgSlot` scanned every hole, and `directHole` scanned every
    edge and argument of the pass;
  - `MarkupTree.holesOnce` asked the lowering of each hole, and `evaluatesHoleOnce` walked the root
    again for each (merge code: it was all of `ownership_module`'s growth);
  - write sets scanned every sibling of a hole to read its two neighbours.
- The extra memory was `valueSafe` and `valuePureTotal`: the merge's `contextOrder` asks them of
  every argument for each context, and each answer allocated a new stack in the arena. They are
  memos now, and `runStart` too.
- The stack overflow: the development build declares one `const` for each value and argument, and
  V8 keeps them in the frame. A binding function larger than about 400 locals is now written as
  pieces, each an arrow called in place. An argument evaluated once is declared with `let` in the
  function. A function that is not larger is unchanged, and the only corpus output that changed is
  the new page.
- Results (ReleaseFast): s2 4.2 s / 995 MB → 2.2 s / 493 MB (before the merge: 6.7 s / 688 MB);
  d6 5.1 s / 541 MB → 1.8 s / 423 MB. A flat page of n helper calls has 1.0 / 1.9 / 3.7 / 7.4 G
  instructions at 4k / 8k / 16k / 32k (master: 6.9 G at 4k, 25.8 G at 8k). Two `test-perf`
  scenarios, a black-box test that mounts a development page on a 100 KB stack (red on master),
  and `browser/inline/HelperArgPieces`.

**What I learned**

- On azathoth, `perf` without `-g` still gives a useful split by symbol. Comparing the
  page-fault profile with the base build named the extra memory directly.
- A safe build spends almost half its time on big pages in `Rename.Module.verify`, which runs only
  with runtime safety. Measure scaling on ReleaseFast.
- A flat page's peak memory is still about 35% above the base before the merge (435 vs 324 MB at
  16 000 calls), linear. `perf` has no call graphs on azathoth, but gdb with a conditional
  breakpoint on `compiler_rt.fastMemset` (`if $rdx > 400000`, `bt 6`) named the callers at once:
  the ownership walk builds the module's markup tree twice and `Lower` a third time (#3295).
