## 2026-12-31 10:45 CET — A control's value is written after its type

**What I did.** Fixed #2667 on `browser-inline`: after a change of a control's `type` (or `min`,
`max`, `step`, `multiple`, `size`), the control did not show the model's value. The lowering now
joins these writes with the value's write in one binding, of all their read sets, and writes the
value last (`browser-inline.md` §8.3, amended today). Rows, arms and blocks only needed the order.
The runtime did not change. New pages: `ControlledType`, `ControlledAttributes`,
`ControlledEffects`; `inline/FileInputValue` now holds `dom/FileInputValue`'s source and golden,
so that page is `moved` in the ledger. A new limit, class 4: `build/bad/inline/ControlledEffectOrder`.
A release build of 1160 corpus entries with the old and the new compiler differs for the 5 with
such a control, by 3 to 21 B of brotli; 234 build with neither compiler outside the walker.

**What I learned.**

- There were two defects. The value's binding did not run, and the value could be written before the
  `type` in the same pass, also at the mount: Chrome clamps a range's value to the old `max`.
- happy-dom does not sanitise a value when the `type` is written. Rows and blocks looked correct in
  happy-dom and were wrong in Chrome. The value fuzzer also reports a false difference for a change
  from text to number, so the pages change the `type` one way only.
- A handler that writes a control back needs only the buckets of the value's own read sets, because
  the joined binding is in each of them. The first version ran the `type`'s bucket too, which cost
  47 B and about 1 µs for each input event.
- An option's own value that changes under a controlled select has the same gap: #3469.
