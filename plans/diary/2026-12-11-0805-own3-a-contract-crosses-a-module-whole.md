## 2026-12-11 08:05 CET — own3: a contract crosses a module whole

**What I did**

- Fixed #2920. `Contract.Reader.importLayouts` converted the layouts of an
  imported contract from a list of fields of its own, and the list had no
  `Fn.hands` (the known functions a holder hands on, added by bca94b5a19 for
  #2864). The importer then read those contracts with the exporter's layout
  numbers. It came in with bca94b5a19: its parent refuses every probe
  (`escaped`), bca94b5a19 and 23070bf922 panic or accept wrongly.
- The places where a contract holds another contract are now one list,
  `Contract.nested` (`answers`, `answers_at`, `Fn.hands` of `fns` and
  `held`). `Contract.eachLayout` walks every layout slice at every depth with
  it. Export, import, `Block.contractValid` and `Enforce.madeFits` all use
  it. A safe build checks that each imported layout is one the reader made.
  A comptime guard fails the build when `Contract`, `Fn`, `Made` or `Path`
  gets a new field that holds a contract or a list of numbers. Kernel §7
  has the paragraph *A contract crosses a module whole*.
- Fixtures, each failing on 23070bf922: `run/HandsAcrossModules{,Live}`
  (four runners, two field names, an answered holder, a third module: a
  panic before), `run/HandsFieldAcrossModules{,Live}`,
  `run/HandsNestedAcrossModules{,Live}` (wrong acceptances before),
  `run/HandsAnsweredThroughModules{,Live}` (a panic before),
  `run/HandsHeldAcrossModulesLive` (a wrong acceptance before), and the page
  `browser/inline/HandsAcrossModules{,Live}` (a wrong acceptance before).
- The adversarial reviewer found no other unconverted field. It gave the
  nested, answered-through and held probes, and the two guard weaknesses that
  are now fixed. Its third point is #2923.

**What I learned**

- Four walks kept four lists of the same fields: export, import, the
  block's validity check and `madeFits`. The import's list was the stale
  one. One iterator plus a comptime field guard closes that class.
- CR31's own shape (Lib hands a lambda that writes its parameter) is
  refused in Lib after the fix, as it was before bca94b5a19. To make the
  bug visible as a wrong acceptance, the handed function must answer a
  record that moves one field's list to another field. Then the facts read
  at the wrong layout put the cell at the wrong place.
- The gates lock was contended for most of the session. A filtered
  `test-blackbox` waited 15 to 25 minutes for it.
