## 2026-12-07 14:25 CET — port slice B2: the chat page on browser-inline

**What I did.** `examples/chat/page/beni.json` now names `browser-inline`, and so do the chat
README, the page's and the shared module's header comments and `chat_example_test.zig`'s header.
`browser/tea/WebSocketChat` is a single-file page that does not build the example's sources, and
its same-source copy `browser/inline/WebSocketChat` already existed (C1), with the same golden and
steps; its ledger line is now `moved`. The `tea/` page stays until F2.

**What I learned.** The example's own check is `chat_example_test.zig`, which builds `page/` from
its manifest and so runs on `browser-inline` now: it proves the page reaches the server through
happy-dom's `WebSocket`, not the corpus page.
