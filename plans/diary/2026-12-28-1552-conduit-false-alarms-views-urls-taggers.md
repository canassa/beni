## 2026-12-28 15:52 CET — Conduit's false alarms: views, URLs, taggers

**What I did**

Fixed three ownership precision defects that refused safe parts of Conduit on `browser-inline`
(#3282, #3283, #3284), at their causes in `src/own/`:

- A module publishes a markup-bodied declaration it names nowhere as a view only when that view
  reads a handler at the event (`Check.readsHandlerAtEvent`). Before, any handler in the module
  published every such view, and an importer refused each use outside a piece.
- A lowering now says which program hooks it calls with values made for the call
  (`Lowering.hands_own`, interface 1.53; `browser-inline` names `init` and `onUrlChange`). The
  `Url` such a hook gets, and the message `onUrlChange` makes, are the program's own.
- A command's message is `update`'s own also when its tagger is a lambda that answers a
  construction of its parameter, a constructor wrapped by `Cmd.map`, or a constructor of another
  module (published facts `msg_ctors`, `msg_kept`, `msg_made`, `msg_decodes`; block version 18).
  `update` may be a capture-free lambda. Row and key functions of `For`/`Show`, and `update`
  itself, are not read as functions that keep a message. A schema declaration no longer stops
  messages of a `type` from being built.

Eight corpus pages: four accepted, four live twins refused. A generator,
`bench/ownership-sweeps/taggers-hooks.mjs`, reaches the shapes.

**What I learned**

- Conduit went from 47 refusals to 22 with these (`ownership/Conduit`, `writes/Conduit`).
  The 22 left are two other shapes: a send that gives up a whole construction (#2987, Home and Profile feeds, 6) and a model location
  answered by a call of a function argument (`Editor.updateForm`, 16, opened as #3299).
- `browser-inline` refuses an event or binding on the top element of another module's markup
  (`browser-inline.md` §5, class 1). The generator wraps those views in a `<span>`.
- A Perl replacement string interpolates `@name`: it removed `@fromBackingInt` from Zig code.
- A lambda's contract counts its captures after its parameters, as sources of kind `param`.
  The first `init` rule read a capture as an argument of the call and accepted
  `build/bad/inline/OwnershipInitCaptured*`. The rule now takes only `s.a < own_params`, and the
  generator has an `init` family (made, captured, captured and shown, top-level).
- A published fact of a private type moves every importer's key (`cache_test`): the module now
  publishes message facts of its `pub` types only. An importer that meets a private type finds no
  fact, which is the conservative answer.
- `skills/beni/SKILL.md` has 8 000 bytes and a topic file 300 lines. There was no room for a new
  topic file, so the text went into `references/routing.md`.
- The review found a real hole: the declarations of one subscription key share one listener, which
  hands every declaration the same `Url`. With the program's own `Navigation.onUrlChange Seen`, a
  write of `onUrlChange`'s `Url` in place changed the one the model kept (`/written /written` where
  copying shows `/a /written`). The application's hook now has a key of its own
  (`Navigation.hookUrlChange`), and `ApplicationUrlTwoListeners` pins it.
