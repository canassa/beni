## 2026-12-09 05:57 CET — own3: an unstable sort was slow on a list almost in order

Worker `own3-speed`, issue #2711, PR #2849, after its adversarial review.

**What I did**

- The review of #2849 confirmed that the state of a cell is the same list as before (8 090 calls
  compared in a debugger, 54 generated programs, 70 corpus programs, two sweeps), and found one
  loss. A cell that fibers only read was 1.5 to 3.9 times slower: 60 cells of 40 lists went from
  138 ms to 541 ms.
- The cause was not the new pass. I had also changed the sort to an unstable one, because the
  atoms that stay are all different. The state of a cell that no run wrote comes almost in order
  (at most 5 descents in 81 atoms). The stable sort joins such runs for about 290 instructions an
  atom, and the unstable sort moved the 48-byte atoms for about 2 700.
- Put the stable sort back, after the pass. Gave the pass a hash table of its own, because it and
  `uniqueTail` let go of each other's table. Added a second timing scenario for the shape with
  no repeats: 466.5 ms with the unstable sort, 124.0 ms now, bound 300 ms.
- Timed the base and the fix in turn, three rounds. The gain holds (60 fibers: 1 119 ms to
  385 ms). The pass costs where a cell has no repeat: 2 to 9 % of the time, 1 to 4 % of the
  instructions (60 cells of 40 lists: 111 ms to 122 ms). I say so in the PR and in the kernel
  text. The diary entry of 04:51 says that only the repeats changed; that was wrong, the sort had
  changed too.

**What I learned**

- "All different, so an unstable sort gives the same order" is true and is no reason to change
  the sort. The two sorts have different costs on the input that is there. I changed two things
  and measured one shape; the second thing was the loss.
- A change that makes one shape faster needs the opposite shape in the measurement before the
  review, not after: here, a list with no repeats. The reviewer found it in a few minutes with a
  generator of shapes.
- A count of instructions and a time in ms are two numbers. The pass is +4 % instructions and
  +9 % time on the worst program, and runs that are not in turn hide which one is true.
