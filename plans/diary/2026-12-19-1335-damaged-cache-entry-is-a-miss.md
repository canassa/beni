## 2026-12-19 13:35 CET — a damaged cache entry is a miss

**What I did**

Fixed #3037. One flipped bit in a `.bec` entry panicked the ReleaseSafe
compiler (`Bir.instTag` reached `unreachable` from `Nullary.cached`, because
the dispatch sidecar names `Bir` instructions by raw index) and was an
unchecked out-of-bounds read in ReleaseFast. Other flips did not crash and
gave a wrong build: a flipped byte of the interface installed a scheme the
module never had, and `check` failed with exit 1.

The cause is the entry, not the sidecar. The key is a hash of the inputs, so
it says which compiler and which source and not that the disk kept the
bytes; the front-end artifact had a `body_hash` for that (`Dir.zig`
condition 4) and the entry had only section bounds. Every section reader
behind the container trusts its own indices.

The fix is one rule for the whole entry: format 15 adds `total_len`, a zero
word and a SipHash128(1,3) `body_hash` over every byte after it, checked in
`entry_bytes.read` before any section is handed out. A bad one is a miss.
Spec first: `checker.md` §7 and `fast-compiler.md` §8 got dated amendments
(2026-12-19). The unit tests flip every bit of an entry, and the old bounds
tests reseal the hash so the bounds check, not the hash, answers. A black-box
test damages one byte of every entry per round (interface, dispatch, ...) and
expects the cold build's output, every entry a miss and healed.

**What I learned**

A random single flip rarely bites before the fix (about 1 in 225 for a
panic, about 4% of interface bytes for a wrong build), so a regression test
that flips random bytes passes vacuously. The test names the sections and
picks an interface byte known to bite.

The cold-cache sweep script and its flags in the evidence directory were
stale (`--ownership=v3` and friends are gone from the CLI).
