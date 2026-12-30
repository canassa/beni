## 2026-12-30 09:02 CET — Chrome pages at the happy-dom origin

**What I did.** Master's `Chrome` CI job had been red since 45c3db0407:
`browser/inline/ApplicationUrlInPlace` and `ApplicationUrlKept` show
`location.href`, which is `http://127.0.0.1:8000/…` under happy-dom and
`http://127.0.0.1:<random port>/…` in Chrome (#3372). The page driver
now gives each Chrome page a browser context of its own
(`Target.createBrowserContext`) whose proxy is the page's own server, with
`<-loopback>` as the bypass list so loopback goes through the proxy too.
The page is at `http://127.0.0.1:8000` in both DOMs, and nothing listens
on port 8000, so pages still run in parallel. The server answers proxied
requests for that origin, tunnels a `CONNECT` to it back to itself (a
page's WebSocket) and passes any other host on.

**What I learned.** The README said "only the port differs, and no
fixture shows it", but nothing enforced it. A shared origin also needed
the per-page context. Without it, parallel pages would share one
`localStorage`, and the prelude clears storage on each page load. CDP's
`createBrowserContext` takes `proxyServer` and `proxyBypassList`, so this
needed no Chrome flag. A pull request's CI runs only the managed Chrome
corpus, so the fix is proven by a dispatched full run.
