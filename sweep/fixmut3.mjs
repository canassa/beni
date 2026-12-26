// fixmut3.mjs <repo> <out>: structural mutants of #3217's new fixtures (PieceIn*, PieceUnread*,
// MapChild*, UnreadDebug*, DebugTodoLet*, HelperStatementShownTwice, HelperUnreadLetShownTwice,
// HelperBranchStatement). Main's `view` body moves into a helper shown twice, a For row, an
// Html.map piece, one more `if`, two sibling case arms, an if hole, a Show-free arm beside a
// constant arm, and a second module (`Sub`) whose pub function the arm calls. A directory fixture's
// other modules come along; its `Panel.panel` also gets a statement, an unread Debug let, a branch on
// its argument, and a call through a further module `Deep`. Dead twins write copies.
import fs from 'node:fs';
import path from 'node:path';
const [repo, outArg, platArg] = process.argv.slice(2);
const out = path.resolve(outArg);
const sub = platArg ?? 'inline';
const dir = path.join(repo, `tests/corpus/browser/${sub}`);
const pre = ['PieceIn', 'PieceUnread', 'MapChild', 'UnreadDebug', 'DebugTodoLet', 'HelperStatementShownTwice', 'HelperUnreadLetShownTwice', 'HelperBranchStatement', 'LetInMarkup', 'ForRowsAfter', 'ShowBodyAfter'];
const list = [];
const ind = (s, n) => s.split('\n').map((l) => (l.trim() ? ' '.repeat(n) + l : l)).join('\n');
const dead = (s) => s.replace(/(List\.(?:push|set|insertAt|update|pop|append|removeAt|swap) |\[ …|Dict\.(?:insert|update|remove) |bump |twice |grow )(\w+)/g, (m, a, b) => `${a}(List.copy ${b})`);
const platOf = sub === 'inline' ? 'platforms/browser-inline' : sub === 'dom' ? 'platforms/browser' : 'platforms/browser-tea';
for (const name of fs.readdirSync(dir).sort()) {
  if (!pre.some((p) => name.startsWith(p))) continue;
  const fd = path.join(dir, name);
  let main, steps, others = {};
  if (fs.statSync(fd).isDirectory()) {
    if (!fs.existsSync(path.join(fd, 'Main.beni'))) continue;
    main = fs.readFileSync(path.join(fd, 'Main.beni'), 'utf8');
    steps = fs.readFileSync(path.join(fd, '_expected.steps'), 'utf8');
    for (const f of fs.readdirSync(fd)) if (f.endsWith('.beni') && f !== 'Main.beni') others[f] = fs.readFileSync(path.join(fd, f), 'utf8');
  } else if (name.endsWith('.beni')) {
    main = fs.readFileSync(fd, 'utf8');
    const sf = fd.replace(/\.beni$/, '.steps');
    steps = fs.existsSync(sf) ? fs.readFileSync(sf, 'utf8') : '';
  } else continue;
  const base = name.replace(/\.beni$/, '');
  const m = main.match(/^view : Model → Html Msg\nview model =\n([\s\S]*?)\n\n\n(?=\S)/m);
  if (!m) continue;
  const body = m[1];
  const before = main.slice(0, m.index);
  const after = main.slice(m.index + m[0].length);
  const muts = {
    orig: null,
    helper2: `panel9 : Model → Html Msg\npanel9 model =\n${body}\n\n\nview : Model → Html Msg\nview model = <main>{panel9 model}<hr/>{panel9 model}</main>\n\n\n`,
    helperarm: `panel9 : Model → Html Msg\npanel9 model =\n${body}\n\n\nview : Model → Html Msg\nview model =\n    if model == model then\n        <main><b>x</b>{panel9 model}</main>\n    else\n        <main><b>y</b></main>\n\n\n`,
    row2: `row9 : Model, Int → Html Msg\nrow9 model q9 =\n${body}\n\n\nview : Model → Html Msg\nview model = <main><For each={[ 1, 2 ]}>{λq9 → row9 model q9}</For></main>\n\n\n`,
    piece: `panel9 : Model → Html Msg\npanel9 model =\n${body}\n\n\nview : Model → Html Msg\nview model = Html.map (panel9 model) λm → m\n\n\n`,
    wrapif: `view : Model → Html Msg\nview model =\n    if Basics.not (model == model) then\n        <main>none</main>\n    else\n${ind(body, 4)}\n\n\n`,
    twice: `view : Model → Html Msg\nview model =\n    case Basics.not (model == model) of\n        True →\n${ind(body, 8)}\n\n        False →\n${ind(body, 8)}\n\n\n`,
    twicehole: `view : Model → Html Msg\nview model =\n    <div>\n        {if Basics.not (model == model) then\n${ind(body, 8)}\n         else\n${ind(body, 8)}\n        }\n    </div>\n\n\n`,
    deeparm: `view : Model → Html Msg\nview model =\n    if model == model then\n        if model == model then\n            case Basics.not (model == model) of\n                True →\n                    <main>no</main>\n\n                False →\n${ind(body, 20)}\n        else\n            <main>no</main>\n    else\n        <main>no</main>\n\n\n`,
  };
  const panelMuts = others['Panel.beni'] ? {
    pstmt: (p) => p.replace(/^(panel k =)\s*/m, '$1\n    _ = Debug.log "pstmt" k\n\n    '),
    punread: (p) => p.replace(/^(panel k =)\s*/m, '$1\n    t9 = Debug.log "punread" k\n\n    '),
    pbranch: (p) => p.replace(/^(panel k =)\s*([\s\S]*)$/m, (all, h, b) => `${h}\n    if k > 1 then\n        ${b.trim()}\n    else\n        <span class="small">{String.fromInt k}</span>\n`),
    pdeep: (p) => p.replace(/^import String$/m, 'import String\nimport Deep').replace(/^(panel k =)\s*([\s\S]*)$/m, (all, h, b) => `${h} <div>{Deep.deep k}${b.trim()}</div>\n`),
    pdeepstmt: (p) => p.replace(/^import String$/m, 'import String\nimport Deep').replace(/^(panel k =)\s*([\s\S]*)$/m, (all, h, b) => `${h}\n    if k > 2 then\n        <div>{Deep.deepS k}${b.trim()}</div>\n    else\n        <div>{Deep.deep k}</div>\n`),
  } : { none: null };
  const deep = `import Debug
import Html exposing (Html)
import String


pub deep : Int → Html msg
deep k = <u>{String.fromInt (k * 10)}</u>


pub deepS : Int → Html msg
deepS k =
    _ = Debug.log "deepS" k
    w = Debug.log "deepU" (k + 1)

    if k > 3 then
        <u>{String.fromInt k}</u>
    else
        <s>{String.fromInt (k + 100)}</s>
`;
  for (const [mn, text] of Object.entries(muts)) {
    for (const [pn, pf] of Object.entries(panelMuts)) {
      const live = text === null ? main : before + text + after;
      if (text === null && pf === null) continue;
      const files = { ...others };
      if (pf) files['Panel.beni'] = pf(others['Panel.beni']).replace(/^import Html/m, (x) => (/^import Debug$/m.test(others['Panel.beni']) ? x : 'import Debug\n' + x));
      if (pf && pn.startsWith('pdeep')) files['Deep.beni'] = deep;
      for (const [t, src] of [['live', live], ['dead', dead(live)]]) {
        if (t === 'dead' && src === live) continue;
        const d = path.join(out, `f3.${sub}.${base}.${mn}.${pn}.${t}`);
        fs.mkdirSync(d, { recursive: true });
        fs.writeFileSync(path.join(d, 'Main.beni'), src);
        for (const [f, s] of Object.entries(files)) fs.writeFileSync(path.join(d, f), s);
        fs.writeFileSync(path.join(d, 'PLATFORM'), platOf + '\n');
        fs.writeFileSync(path.join(d, 'steps'), steps || 'click #a\n');
        list.push(d);
      }
    }
  }
}
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(list.length);
