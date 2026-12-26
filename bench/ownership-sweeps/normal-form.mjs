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
// `class` a sorted set and a `style` sorted declarations, each left out when empty. A control's live state
// (`.value`, `.checked`, `.selection`) and `:focus` are kept as the driver prints them: they are the page.

// Whether a log entry of a step is a console line of the page.
export const isConsole = (entry) => /^console\.[a-z]+: /.test(entry);

// The elements the driver prints with no end tag when they have no child (`serialise`'s `voids`).
const voids = new Set(['area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'source', 'track', 'wbr']);

// One token of an element's opening line, as `serialise` prints it: an attribute `name="<JSON string>"`, a
// control's live state `.value="<JSON string>"`, `.checked=true` or `.selection=1-2`, or `:focus`.
const token = /\s+(:focus|\.?[\w:-]+)(?:=("(?:[^"\\]|\\.)*"|[^\s">]+))?/y;

// An element's opening line: `{ tag, at, rest }`, `at` its tokens in their normal form (sorted; a `class` a sorted
// set and a `style` sorted declarations, each left out when empty), `rest` what follows its `>`; or null.
function openTag(line) {
  const m = /^<([\w:-]+)/.exec(line);
  if (!m) return null;
  const at = [];
  let i = m[0].length;
  for (;;) {
    token.lastIndex = i;
    const t = token.exec(line);
    if (!t) break;
    i = token.lastIndex;
    const [, k, raw] = t;
    if (k === 'class' || k === 'style') {
      const v = raw === undefined ? '' : raw.startsWith('"') ? JSON.parse(raw) : raw;
      const parts = k === 'class'
        ? [...new Set(v.split(/\s+/).filter(Boolean))].sort()
        : v.split(';').map((x) => x.trim().replace(/\s*:\s*/, ':')).filter(Boolean).sort();
      if (parts.length) at.push(`${k}=${JSON.stringify(parts.join(k === 'class' ? ' ' : '; '))}`);
    } else at.push(raw === undefined ? k : `${k}=${raw}`);
  }
  if (line[i] !== '>') return null;
  return { tag: m[1], at: at.sort().join(' '), rest: line.slice(i + 1) };
}

// A text line's text, its JSON string's inside (escapes kept, so two texts join as one).
const textOf = (quoted) => quoted.slice(1, -1);

function body(lines) {
  const top = { kids: [] };
  const stack = [top];
  for (const raw of lines) {
    const l = raw.trim();
    if (!l || l === '<!---->') continue;
    const o = openTag(l);
    const close = o ? `</${o.tag}>` : null;
    if (o && o.rest !== '' && o.rest.endsWith(close)) {
      // An element on one line: its only child is a text, or it has none.
      const el = { tag: o.tag, at: o.at, kids: [] };
      const inner = o.rest.slice(0, -close.length);
      if (inner.startsWith('"') && inner.endsWith('"') && inner.length >= 2) el.kids.push({ text: textOf(inner) });
      else if (inner !== '') el.kids.push({ raw: inner });
      stack.at(-1).kids.push(el);
    } else if (o && o.rest === '') {
      const el = { tag: o.tag, at: o.at, kids: [] };
      stack.at(-1).kids.push(el);
      if (!voids.has(o.tag.replace(/^\w+:/, ''))) stack.push(el);
    } else if (/^<\/[\w:-]+>$/.test(l)) {
      if (stack.length > 1) stack.pop();
    } else if (l.startsWith('"') && l.endsWith('"') && l.length >= 2) stack.at(-1).kids.push({ text: textOf(l) });
    else stack.at(-1).kids.push({ raw: l });
  }
  // An element's children with its empty texts dropped and adjacent texts joined.
  const children = (n) => {
    const kids = [];
    for (const k of n.kids) {
      if (k.text === undefined) kids.push(k);
      else if (k.text !== '') {
        if (kids.length && kids.at(-1).text !== undefined) kids.at(-1).text += k.text;
        else kids.push({ text: k.text });
      }
    }
    return kids;
  };
  // Printed so that the normal form of a normal form is itself: an element with no child on one line.
  const print = (kids, d) => {
    const pad = '  '.repeat(d);
    return kids.map((k) => {
      if (k.text !== undefined) return `${pad}"${k.text}"`;
      if (k.raw !== undefined) return `${pad}${k.raw}`;
      const open = `${pad}<${k.tag}${k.at ? ` ${k.at}` : ''}>`;
      const inner = children(k);
      if (inner.length === 0) return `${open}${voids.has(k.tag.replace(/^\w+:/, '')) ? '' : `</${k.tag}>`}`;
      return `${open}\n${print(inner, d + 1)}\n${pad}</${k.tag}>`;
    }).join('\n');
  };
  return print(children(top), 0);
}

// The steps of a transcript: `{ title, log, dom }` each, `log` its log entries in order, `dom` the step's lines
// from its `<body>` line or its `(the DOM did not change)` on, or null when the step printed no DOM (the page
// threw or did not settle).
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
    // The log entries: a console line (`console.<level>: …`) or a note of the driver (`(…)`) starts one, and any
    // other line goes on the entry before it (a console message that holds a newline).
    const log = [];
    for (const l of (at < 0 ? cur.lines : cur.lines.slice(0, at))) {
      if (l.trim() === '') continue;
      if (log.length && !isConsole(l) && !/^\(.*\)$/.test(l)) log[log.length - 1] += `\n${l}`;
      else log.push(l);
    }
    // The driver's output ends with a newline, so the last step ends with an empty line: not part of its DOM.
    out.push({ title: cur.title, log, dom: at < 0 ? null : cur.lines.slice(at).filter((l) => l.trim() !== '') });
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
