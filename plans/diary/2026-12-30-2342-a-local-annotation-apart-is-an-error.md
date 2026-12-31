## 2026-12-30 23:42 CET — a local annotation apart from its binding is an error

**What I did.** Closed #3376. `language.md` §12.2's table already said a block's annotation must
be followed by the definition of its name as the next item, else
`annotation_without_definition`; the BIR lowering reported it only when the head ran out before a
`←`. Now a pending annotation is reported when any other item follows it (another binding, a
statement, a second annotation) or when the block's value does. A block that ends in the
annotation keeps its one `block_ends_in_binding`. The message is the parser's general one; the
bind case keeps its own. Fixture `parse/bad/LocalAnnotationApart` (the issue's program printed 3).

**What I learned.** The check lived in two places: the parser reports top-level annotations, and
block annotations reach the BIR lowering, which is where the name match is made.

The review found a cascade: in a file the parser or the lexer stopped on, recovery can turn a broken
line into a statement, and the annotation above it then drew a second error. In such a file the
general case is now left out (the `←` case stays, as before); fixture
`parse/bad/LocalAnnotationAfterParseError`.
