## 2026-12-11 12:47 CET — the WebGPU pages on browser-inline

**What I did.** Slice A10 of the #966 port (#2795). `tests/platforms/gpu` now layers on
`browser-inline`, and all 135 `browser/gpu/` pages pass there with their goldens unchanged,
measured with the v1/v2 parity net on. Three causes, each specified first. A program built in a
function whose callbacks may suspend (`GpuPage.program`) keeps only its suspendable body, and
the lowering found constructor calls in direct bodies only: it now scans every declaration either
of whose bodies survived, and writes a consumed `view` named through its suspendable body
(`browser-inline.md` §1; fixture `inline/ProgramInSuspendingHelper`). The 22 `Gpu.Types`
constructors with no required member, and `Browser.Image.settings`, `bitmapOptions` and
`Browser.Video.frameOptions`, are functions of `⊤` (`webgpu.md` §3.2, §4); the generator
writes the first, and `createMappedBuffer` no longer writes the descriptor it is handed.
`GpuHost.notes` is worded `fresh`. `tea/WebGpuInputs` moved to `inline/WebGpuInputs`.

**What I learned.** A function whose parameter holds a callback that may suspend has a twin,
and when every caller may suspend only the twin survives: any scan gated on `liveDecl` alone
misses its body. A declaration the program hook consumes is emitted when code names it, but
only `topName` marked it wanted, not the twin's name, so the build wrote a reference to a
function it never wrote, and the reachability wall could not see it (the twin was live). Four
pages updated a top-level record of their own or one still in use: on an in-place platform the
fix is `Record.copy`, which keeps the transcript.

**Open.** The skill's WebGPU program example (`webgpu.md`) is refused by the default
checker (v1) on `browser-inline`, a checker limit v2 and v3 do not have; it stays on
`browser-tea` until v3 judges `browser-inline` (#2813).
