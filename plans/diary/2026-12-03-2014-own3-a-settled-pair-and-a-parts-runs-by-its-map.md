## 2026-12-03 20:14 CET — own3: a settled pair of a write and a later read, and a part's runs by its map (#2534)

**What I did**

- The owner answered the question of #2534 on 2026-11-28: make the pair of a write and a later read
  cheaper, keep the units proportional to the work, show the worst case before and after, and
  measure the tests with a 10 s guard before and after.
- Rule A (kernel §8, *A later read that its root's facts settle is no step*, rewritten). A later
  read of a part of a root that has no run to test is settled by the first test of the walk, also
  where the write has an atom of that root, and for a masked read. Such a pair costs its tests and 12
  units, not two steps and more. `rootDirect` is the first part of `rootReach`, and `entryReaches`
  is `refReaches` with no step, so the settled pair and the walk share one piece of code for each
  test.
- Rule B (kernel §8, *A read of a part of a root tests the runs of the part's own entries by its
  map*, new). A read of a part of a root that the frame made takes the entries that it tests from
  the part's map, not from a scan of the root's list of runs.
- A function that pushes onto each of 1 000 list fields of a parameter needed 68.6 million units
  and needs 16.7 million (the cap for one declaration is 33.5 million). 80 records of 30 fields,
  each written by a helper: 35.1 to 25.3 million. A record of lists, each pushed by one update, is
  judged up to 700 fields (500 before).
- Five tests, one sweep (`bench/ownership-sweeps/later-reads-of-parameters.mjs`, with pages of
  `browser-inline` at the sizes that are judged now), and seven deliberate faults, each with the
  checks of a safe build on and off.

**What I learned**

- **The price of a unit is set at the module's cap, not at one declaration's cap.** I first set 8
  units from the time of one declaration at its cap (0.5 to 0.7 s on the gates' compiler). A module
  of many functions, each under its own cap, then spent the module's cap in 1.8 to 1.9 s, more than
  the 1.6 s that the cap is sized for. The base stops such a module at its first function, so the
  comparison of one declaration did not show it. With 12 units it is 1.4 to 1.5 s.
- **A pair that the base already settled keeps its price.** My first build charged 8 units for each
  settled pair, also for the pairs that #2738 settled for 1 unit. A program that is judged today can
  then pass its budget. The rule "no pair costs more than it did" must be checked for each branch.
- **A fixture must reach the code that it names.** My first fixture for rule B had a record of 6
  lists. A root has a list of runs only from 33 entries (`w_index_min`), so the fixture never
  entered the rule, and two deliberate faults in the rule passed every test. The run of the faults
  found it; the fixture has 40 lists now.
- **A check that takes its input from the code that it checks finds nothing.** `checkPartRuns`
  built its marks from the part's map, as the rule does. It now takes them from `entriesBelow`, the
  code that the rule replaces. `checkUseSettled` sampled a pair that reaches as it sampled the
  others, so a wrong "reaches" late in a demand was almost never walked again; it walks each one
  now.
- **A test at 93 % of a cap is a test of every other lane.** The record of 800 lists needed 31.4 of
  33.5 million units. The test has 600 fields: the first rule alone still stops there, and the walk
  needs 19.3 million.
- **What stays.** A record update tests each slot that it writes against each new field value, a
  step for each (a limit from 800 fields). A chain of writes in a straight line (the comment of
  2026-11-18 on #2534) is a limit at 1 000 pushes and 300 record updates, as before: its later reads
  are of names that the frame made, and no rule here settles them. Both are in the follow-up issue.
- A module of 40 functions of 2 000 pushes onto a record of 2 000 fields takes 20 s and 9.4 GB in
  the type checker, with no ownership checker. I run generated modules of that size only under the
  memory limit of `heavy-run`.
