## 2026-12-11 04:39 CET — compile For, Show and lists on browser-reference

**What I did.** Slice D2's second pull request (#2804): the reference lowering now compiles the
constructs it refused. These are `For` (by key, by position and by reference, with a fallback),
the keyed `Show`, class and style lists (written in place or held as values), quoted attributes
and `raw` attributes. The runtime adds `rows`, `show` and `pairs`. A row's identity step is its key
and its rank among equal keys. A `Show`'s step is its key. An empty list and a `Nothing` show the
fallback as an arm of its own. There are 9 new pages. 5 are sources of `browser/inline/` pages,
and their transcripts equal inline's in normal form. 4 are new: `KeyedRows`, `PositionRows`,
`ShowKeyed` and `Attributes`. `design §6` has an as-built amendment.

**What I learned.**
- §11.9's rule for duplicate keys, "matched by the key and the item's rank among the items
  sharing it", has a visible effect. `KeyedRows` appends a second item of key 1 and reverses the
  list. The text typed into the old "one" then belongs to the "one again" row, because that row
  is now rank 0 of key 1. Rank by key is what the reference implements, and it needs nothing more
  than a counter per key text.
- The v1/v2 parity net flags every copied page with the same `entry` difference as its inline
  twin. A page of my own whose `init` returned a top-level list was `rejected` by v1. Making that
  list a function of `⊤` turned it into the usual `accepted :: absent` line.
