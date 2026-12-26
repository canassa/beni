// normal-form.mjs: a page driver's transcript (`tests/browser/driver.mjs`) in the normal form of
// `browser-reference.md` §7.3, and the console of each step, as `oracle.mjs` and `judge.mjs` read them.
//
// A step of the transcript is its heading (`-- <step>`), what the page logged in it (`console.<level>: …`
// lines and the driver's own notes, `(threw: …)` among them) and then the DOM: `document.body` (from its
// `<body>` line) or `(the DOM did not change)`. In the normal form, each step keeps its OWN log lines, in
// order, and a DOM that did not change is the last DOM printed. Only the DOM is carried over from the step
// before, never its log lines: a step that logged nothing has no log line in the normal form. (Until
// 2026-12-26 a step that logged nothing and changed nothing printed the whole step before it, log lines
// included, so a page that logged less than the reference seemed to log a stale value, #3237.)
//
// The DOM's normal form: comments and empty texts dropped, adjacent texts joined, attributes sorted, a
// `class` a sorted set and a `style` sorted declarations, each left out when empty.

// Whether a line of a step is a console line of the page.
export const isConsole = (line) => /^console\.[a-z]+: /.test(line);

function attrs(s) {
  return [...s.matchAll(/\s([\w:-]+)(?:="([^"]*)")?/g)].flatMap(([, k, v]) => {
    if (k === 'class') {
      const names = [...new Set((v ?? '').split(/\s+/).filter(Boolean))].sort();
      return names.length ? [`class="${names.join(' ')}"`] : [];
    }
    if (k === 'style') {
      const ds = (v ?? '').split(';').map((x) => x.trim().replace(/\s*:\s*/, ':')).filter(Boolean).sort();
      return ds.length ? [`style="${ds.join('; ')}"`] : [];
    }
    return [v === undefined ? k : `${k}="${v}"`];
  }).sort().join(' ');
}

function body(lines) {
  const top = { kids: [] };
  const stack = [top];
  for (const raw of lines) {
    const l = raw.trim();
    let m;
    if (!l || l === '<!---->') continue;
    if ((m = l.match(/^<([\w-]+)([^>]*)>(.*)<\/\1>$/))) {
      const el = { tag: m[1], at: attrs(m[2]), kids: [] };
      if (m[3].startsWith('"')) el.kids.push({ text: m[3].slice(1, -1) });
      stack.at(-1).kids.push(el);
    } else if (/^<\/[\w-]+>$/.test(l)) stack.pop();
    else if ((m = l.match(/^<([\w-]+)([^>]*)>$/))) {
      const el = { tag: m[1], at: attrs(m[2]), kids: [] };
      stack.at(-1).kids.push(el);
      if (!/^(input|br|img|hr|meta|link)$/.test(m[1])) stack.push(el);
    } else if (l.startsWith('"') && l.endsWith('"')) stack.at(-1).kids.push({ text: l.slice(1, -1) });
    else stack.at(-1).kids.push({ raw: l });
  }
  const print = (n, d) => {
    const kids = [];
    for (const k of n.kids) {
      if (k.text === undefined) kids.push(k);
      else if (k.text !== '') {
        if (kids.length && kids.at(-1).text !== undefined) kids.at(-1).text += k.text;
        else kids.push({ text: k.text });
      }
    }
    const pad = '  '.repeat(d);
    return kids.map((k) => k.text !== undefined ? `${pad}"${k.text}"` : k.raw !== undefined ? `${pad}${k.raw}`
      : `${pad}<${k.tag}${k.at ? ` ${k.at}` : ''}>\n${print(k, d + 1)}\n${pad}</${k.tag}>`).join('\n');
  };
  return print(top, 0);
}

// The steps of a transcript: `{ title, log, dom }` each, `dom` the step's lines from its `<body>` line or its
// `(the DOM did not change)` on, or null when the step printed no DOM (the page threw or did not settle).
// The lines before the first heading are a step of title null.
export function steps(text) {
  const out = [];
  let cur = { title: null, lines: [] };
  const flush = () => {
    if (cur.title === null && cur.lines.every((l) => l.trim() === '')) return;
    // The DOM is the last part of a step: from the last line that starts it.
    let at = -1;
    for (let i = cur.lines.length - 1; i >= 0; i--) {
      if (/^<body[\s>]/.test(cur.lines[i]) || cur.lines[i] === '(the DOM did not change)') { at = i; break; }
    }
    const log = (at < 0 ? cur.lines : cur.lines.slice(0, at)).filter((l) => l.trim() !== '');
    out.push({ title: cur.title, log, dom: at < 0 ? null : cur.lines.slice(at) });
  };
  for (const line of text.split('\n')) {
    if (line.startsWith('-- ')) {
      flush();
      cur = { title: line, lines: [] };
    } else cur.lines.push(line);
  }
  flush();
  return out;
}

// The normal form. With `{ console: false }` the console lines are left out (the page alone).
export function normalize(text, { console: withConsole = true } = {}) {
  const out = [];
  let last = '';
  for (const s of steps(text)) {
    if (s.title !== null) out.push(s.title);
    for (const l of s.log) if (withConsole || !isConsole(l)) out.push(l);
    if (s.dom === null) continue;
    if (s.dom.length === 1 && s.dom[0] === '(the DOM did not change)') out.push(last);
    else out.push(last = body(s.dom));
  }
  return out.join('\n');
}

// The console lines of each step of a transcript (its normal form or the raw one), in order.
export const consoleOf = (text) => steps(text).filter((s) => s.title !== null).map((s) => s.log.filter(isConsole));
