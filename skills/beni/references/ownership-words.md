# Ownership words and the raise attribute

Core and platform packages tell the ownership checker what a `foreign` or a
representation function does with its arguments. The words go in front of a
parameter's type or the result's type. Besides `unused`, `borrowed`,
`aliased`, `returned`, `escaped`, `consumed`, `once`, `many`, `owned`,
`fresh`, `exclusive` and `unknown`, the ownership checker reads these words:

- on a parameter: `written`, `stored`, `cellread`, `cellwrite`, `cellstored`,
  `cellupdate`, `cellmodify`, `cellcomplete`;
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
`cellupdate` needs a `stored sync` function.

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
  `list_still_used`. Two takes at two integer literals are two elements.
- `prepended`: the result is the first parameter in front of the second.
  There are exactly two parameters: `cons : stored a, returned List a →
  prepended List a`.
- `stored` on a callback: the answer goes back where the element came from.
  The callback is `once taken stored`, and the first parameter is `written
  returned`: `focus : written returned List a, borrowed Int, once taken
  stored (a → a) → List a`. With `cellupdate stored sync` the answer goes
  into the cell, and with `cellmodify stored sync` its second part goes into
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

The ownership checker checks a declaration that has words and a beni
body. It compares the words with what it finds in the body. A word that
says less than the body does causes `false_ownership_word` at the
declaration's name, in a check or a build that enforces ownership.
For example, `shallow` on a parameter whose values the body reads, `borrowed`
on a parameter that the body writes or keeps, or `fresh` on a result that is
a parameter. A word that says more than the body does is permitted.

```text
pub peek : borrowed shallow Dict Int (List Int) → Int
peek d = List.length (Maybe.withDefault (Dict.get d 1) [])
```

When the body of a declaration with words calls JavaScript, the checker
does not compare the words with all of the body. The callers of the declaration
read only its words. Thus the checker refuses each write in the body that
is safe only because of what a caller gives: a write of a parameter, of a
value in a parameter, or a call that gives a parameter to a function of
the module, or of core, that writes it. The cause is `words`, and the code
is `list_still_used`, in every build that loads the module, with any
words. Write a copy (`List.copy`) in the body. Or move the call of
JavaScript to a declaration of its own that has words: then the checker
compares the words of this declaration with its body, and a word such as
`written` tells its callers about the write. A write of a list that the
body made is permitted, but not in a lambda or a local function of the
body that writes what it captured or what a function answers: the checker
refuses that write too.
The checker also compares the other words of such a declaration with what
the body does itself: what it answers, what it keeps, and what it gives its
function parameters. A function that the body puts in a cell or a list
and calls after it reads it back is part of the body. What a call of
JavaScript in the body does is not compared, and the checker does not
compare the words of that call with the words of the declaration. Thus
the checker accepts a declaration that keeps its parameter with `Js.ref`
or `Js.write` and has the word `borrowed`. Make sure that such words are
true. A word that says less than the body does causes
`false_ownership_word`.
The checker does not compare a position that a word gives (`position`) in
such a declaration. Make sure that it is true.

```text
pub bump : borrowed List Int, borrowed List Int → Int
bump xs ys =
    k = peek ys
    List.length (List.push (List.copy xs) k)
```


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
