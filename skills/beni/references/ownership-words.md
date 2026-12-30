# Ownership words and the raise attribute

Core and platform packages tell the ownership checker what a `foreign` or a
representation function does with its arguments. The words go in front of a
parameter's type or the result's type. Besides `unused`, `borrowed`,
`aliased`, `returned`, `escaped`, `consumed`, `once`, `many`, `owned`,
`fresh`, `exclusive` and `unknown`, the ownership checker reads these words:

- on a parameter: `written`, `stored`, `cellread`, `cellwrite`, `cellstored`,
  `cellupdate`, `cellmodify`, `cellcomplete`;
- on a function parameter: `cellborrow`;
- on a function parameter or the result: `taken`;
- on the result: `lent`, `lentoptional`, `cellnew`, `cellempty`,
  `builderdone`, `concatenated`, `elementof`, `copyof`, `prepended`;
- on a function parameter: `stored`, which stores what the callback returns;
- before a type declaration: `sequence` (a unary `foreign type`), `cell` (a
  unary opaque `type` or `foreign type`), `sender` (an alias of a function of
  one argument that returns `⊤`), `keyed` (a two-parameter `foreign type`
  whose storage is a list of its values: `Dict`);
- before one of the two unary constructors of a type: `failure`.

Some words fix the role of another parameter. For example, `cellwrite` needs
a second parameter that is `cellstored`, `cellupdate` or `cellmodify`, and
`cellupdate` needs a `stored sync` or `stored pure` function. `cellborrow`
stands on the second parameter, a `pure` function, beside a `cellread` first
parameter: `with : cellread Ref a, cellborrow pure (a → b) → b`. The
function gets the contents for the run of the call, and its answer may hold
no part of them (`borrow_escapes`).

The result selectors and a stored callback need these words:

- `elementof`: the result is an element of the first parameter, read in
  place. The first parameter is not `unused`, `escaped` or `consumed`:
  `at : borrowed List a, borrowed Int → elementof a`.
- `copyof`: the result is a fresh copy of the storage of the first
  parameter, which is `borrowed`: `copy : borrowed List a → copyof List a`.
- `taken`: the result is the element at the position that the second
  parameter gives. It is separate from every other position of the first
  parameter: `traverseAt : borrowed List a, borrowed Int → taken a`. A
  write of the element runs in place only where the caller meets the
  obligation of the row: the caller is a top-level function, its list is a
  parameter, and it reads that list only through the row, one time, and
  through a call of itself that moves the position one way (`i + 1` or
  `i - 1`), or with a `borrowed shallow` row such as `List.length`. At any
  other call the checker reads the whole element: two takes at the same
  position, or a read of the list after the write, make the write
  refused (`list_may_be_shared` or `list_still_used`). Two takes at two
  integer literals are two elements.
- `prepended`: the result is the first parameter in front of the second.
  There are exactly two parameters: `cons : stored a, returned List a →
  prepended List a`.
- `stored` on a callback: the answer goes back where the element came from.
  The callback is `once taken stored`, and the first parameter is `written
  returned`: `focus : written returned List a, borrowed Int, once taken
  stored (a → a) → List a`. With `cellupdate stored pure` the answer goes
  into the cell, and with `cellmodify stored pure` its second part goes into
  the cell.

A value passed to an `escaped` parameter can remain in storage after the call.
All records and lists reachable from that value escape too. This includes
values stored by `Js.ref` or `Js.set` and the captures of a stored function.
A later in-place write to a reachable value needs a separate copy.

The words do not change a type or the
emitted code. Other packages cannot use them. A word in another package, at
an incorrect position, or without its companion word causes
`misplaced_ownership_word`.

```beni refused=misplaced_ownership_word
pub keep : stored Int → List Int
keep n = [ n ]
```

```beni refused=misplaced_ownership_word
pub keepAll : borrowed List a → copyof List a
keepAll xs = List.copy xs
```

The ownership checker reads one more word, `position`. It goes in front
of one parameter after the first, a value, and says that the parameter names
one position of the list in the first parameter. The element that
`elementof` gives is the element at that position. A `stored` value next to
a `written returned` first parameter replaces the element at that position:
`set : written returned List a, borrowed position Int, stored a → List a`.
At another place it causes `misplaced_ownership_word`.

```beni refused=misplaced_ownership_word
pub pick : borrowed List a, borrowed position Int → Int
pick xs i = i
```

The ownership checker also reads `hollow`. It goes in front of a result
that is `fresh exclusive`, once, and says that the new container holds no
value: no cell is at a type variable of the result. At another place it
causes `misplaced_ownership_word`.

```text
pub foreign pure empty : ⊤ → fresh exclusive hollow Dict k v
```

The ownership checker also reads `iterates`. It goes in front of a
function parameter after the first parameter, once, and says that the
function gets only what the first parameter holds, or a value from outside
the program. The first parameter is a value, not a function. At another
place it causes `misplaced_ownership_word`.

```text
pub foreign impure each : escaped Value, many iterates (Value → ⊤) → ⊤
```

The checker trusts the ownership words that a platform package writes,
on a `foreign` and on a beni body. Obey this rule: **the words must be
true of the whole declaration**: of the JavaScript function of a
`foreign`, and of the body of a beni declaration. They must be true of
what the declaration does with each parameter and with the values in it,
of what the result holds, and of what it gives its function parameters
and how often it calls them. If a word is false, that is a defect of the
platform, and a program can give a wrong answer.

As an aid, the checker also checks a declaration that has words and a
beni body. It compares the words with what it finds in the body. A word that
says less than the body does causes `false_ownership_word` at the
declaration's name, in a check or a build that enforces ownership.
For example, `shallow` on a parameter whose values the body reads, `borrowed`
on a parameter that the body writes or keeps, or `fresh` on a result that is
a parameter. A word that says more than the body does is permitted.

```text
pub peek : borrowed shallow Dict Int (List Int) → Int
peek d = List.length (Maybe.withDefault (Dict.get d 1) [])
```

In a body that calls no JavaScript, the checker also refuses these
facts, because no word can say them:

- a write of what a function parameter, or a function in a parameter,
  gives back. Write a copy (`List.copy`) of it;
- a call of a function parameter that has no word or `escaped`. Use `many`,
  or `once`, if the body does not keep the function;
- a call of a function in a parameter (a field of a record);
- a call, while the fiber is masked, of a function parameter or of code
  that parks the fiber (`Task.uninterruptible`).

`once` is compared too: the body must call the function one time, or give
it to one declaration that calls it one time, such as `Ref.update`. A body
that calls it in two branches is refused.

An `entry` declaration is compared too, apart from its record. A write of
its other parameters must agree with their words.

The checker does not find every false word, also in a body that calls no
JavaScript. Do not use a successful check as proof that the words are
true.

A declaration with words and a beni body must not let JavaScript see its
values. If its
body calls `Js`, a `foreign` that has no words, or a declaration without
words that calls JavaScript, the checker refuses the declaration with
`worded_body_calls_javascript` at its name, if one of these is true:

- what the call gets or gives can hold a list, a record or a function of
  the declaration's parameters;
- the call gives a function, which JavaScript made.

A call that gets only values that the body made, and gives none of them
back, is not counted. The message names the call.
The checker also refuses it when the body calls code that the checker
cannot see: a declaration that has no contract (its check stopped at a
limit), one that casts, or a declaration with words that gives a value of
the body to a parameter that has no word. The message then says so.
This rule applies to every platform package. It does not apply to core,
or to a declaration that has one parameter whose only word is `entry`.

```beni package=platform refused=worded_body_calls_javascript
import Js


pub size : borrowed List Int → Int
size xs = Js.to (Js.get (Js.from xs) "length")
```

To correct it, do one of these:

- Write the declaration as a `foreign`, with its function in the sibling
  JavaScript file. The checker trusts the words of a `foreign`.
- Remove the words. Then the checker reads the body to find what the
  declaration does, and its callers get that result.
- Move the calls of JavaScript out of the body, so that the body calls
  only declarations with words, and gives a value that can hold a list,
  a record or a function only to a parameter that has a word. Then the
  checker compares the words with the body.

```text
pub foreign pure size : borrowed List Int → Int
```

```text
// Size.js, the sibling file
export const size = (xs) => xs.length;
```

The ownership checker refuses a function that writes in place where it
cannot judge each run of the function: for example, the function is handed
to code that the checker does not follow, runs in another fiber, or runs
again and reads what its last run wrote. The error is
`writing_function_refused` (title FUNCTION THAT WRITES IN PLACE IS NOT SAFE
HERE), in an application too. Call the function where it writes, hand it
straight to the call that runs it, or change a copy before the write.

## Raise the ownership summary size

**The attribute has no effect today.** The ownership checker reads no
`@ownership_summary_size`. The compiler still checks the attribute's form,
as below. No attribute raises a limit of the ownership checker. When a
declaration or a module is past a limit, the checker judges no write of
that module, and a platform that judges ownership (`browser-inline`) stops
the build with `ownership_limit`. Make the declaration or the module
smaller, or split it into more modules.

The attribute raised the growth limit of a summary in an earlier checker.
Any package can write it.

- `@ownership_summary_size(n)` goes on the line directly before a top-level
  value's annotation, or its definition when it has no annotation. Comments can go between the two lines. A `--|`
  doc comment goes after the attribute line, directly before the
  declaration; before the attribute line it is `unattached_doc_comment`.
- `@ownership_summary_size(module, n)` goes before the first import, for
  every value of the module.

`n` is a decimal integer, at least 65536 (or the module's value) and at most
4294967294. The attribute does not change a type or the emitted code, and
it does not let the checker accept a write without proof.

```beni
@ownership_summary_size(131072)
pub large : ⊤ → List Int
large ⊤ = [ 1, 2, 3 ]
```

A value below the limit, another attribute name, an attribute on a type,
or an attribute with no value after it causes `invalid_ownership_summary_size`.

```beni refused=invalid_ownership_summary_size
@ownership_summary_size(100)
pub small : List Int
small = [ 1 ]
```

Source: `docs/design/ownership-checker.md` §31.8; `docs/design/language.md` §5.4, §9, §10; `docs/design/ownership-v2.md` §2.13.5, §2.13.6, §4.4; `docs/design/ownership-kernel.md` §6 rule 10, §7, §12 item 8.
