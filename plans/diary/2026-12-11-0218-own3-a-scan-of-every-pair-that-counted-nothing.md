## 2026-12-11 02:18 CET — own3: a scan of every pair that counted nothing

Worker `own3-speed`, issue #2776, the first item of Cesar's list of 2026-12-10 (approved by Jayson).

**What I did**

- The programs of the blind round were not on this machine, so I made the shape from the issue's
  description: a chain of helpers of two arms over a fresh list, read at many call sites.
- One profile of the fast compiler put 98.5 % of the instructions on two lines of
  `Frame.expandSrcs`: a scan of every pair of a location's parts that skipped, with no unit, each
  pair where neither part is an answer. The pairs with an answer are enumerated now, in the same
  order, with the same units. Depth 15 at 150 call sites: 19.6 s to the limit before, 1.0 s now;
  396 G instructions before, 4 G now. The dumps of all 3 104 roots are byte-equal.
- The issue also asks whether the chain can be judged at all. That is a rule of a callee's paths
  (§13 item 13), not a speed fix, so it goes to the owner.

**What I learned**

- A loop that counts its units inside the body, after a `continue`, counts nothing for the
  iterations that the `continue` skips. The time per unit (here 670 ns, against about 12 ns
  that a unit stands for) found it before the profile did: when a walk reaches its limit far
  later than its budget says, look for work before the first `charge` of a loop.
- To keep each verdict the same, a faster loop must make the same calls in the same order, the
  calls that count included: then the moment where the budget runs out is the same too.
