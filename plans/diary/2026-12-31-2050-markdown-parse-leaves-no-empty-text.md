## 2026-12-31 20:50 CET — Markdown.parse leaves no empty Text

**What I did**

- #2897: `Markdown.parse` left a `Text ""` before a break when the line ended in spaces after a
  node that is not text. `newline` in `core/Markdown.beni` stripped the spaces and kept the item.
  It now removes an item that has nothing left.
- `run/MarkdownTree` has the shapes: an image, a link, emphasis, strong, a code span, both autolinks,
  raw HTML and a label's `[`, at hard and soft breaks. The fixture failed on the old parser.
- `docs/design/markdown.md` §4 says that no `Text` is empty. The golden of
  `browser/inline/MarkdownDocuments` lost its one empty text node.

**What I learned**

- The issue named only the image and the hard break. Every inline node that is not text had the
  defect, and a soft break after one space had it too.
- A line that starts with `<b>` alone is an HTML block, not inline raw HTML. A fixture for inline raw
  HTML needs text before the tag.
