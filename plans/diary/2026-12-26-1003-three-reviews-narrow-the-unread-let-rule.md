## 2026-12-26 10:03 CET — three reviews narrow the unread-let rule

**What I did.** Three fresh adversarial reviews of #3217, and fixes after each. The first
found that `x = Debug.log …` read only by an unread `y = x + 1` was still evaluated nowhere.
I replaced the syntactic "no code reads it" with `MarkupTree.effectStatements`: unread is
"read by no code but other unread `let`s", and a statement is an unread `let` with an effect
or one that reads a statement. The second review found the cost of that first version:

- a read inside an event handler made `x` a statement, and the root that keeps the handler
  then named `x` unbound (INTERNAL ERROR, a program that ran on the base);
- the outer `let` claimed a nested one's reads;
- a long chain took quadratic time.

Now only the `let`s at the top of a body (past its lambdas) can make another unread. Their
values are apart, so a read has one holder at most, and two worklists keep it linear. The
third review found that a `helper = λm → …` had no top `let`s at all, so I look past the
lambda. The holes that are on the base too are #3218 (five cases). The statements that are
now refused because they read a `let` the markup reads are #3219.

**What I learned.** "Unread" must mean "not read from any place a root can take". A
statement is bound only in the view's statement block. Any read from code that moves (a
handler, a nested `let`, an arm's value) has to count, or the fix makes an unbound name out
of a dropped evaluation. And a fixed point that changes one element per pass is quadratic
in a chain: a reviewer's 6 000-link probe showed it in seconds.
