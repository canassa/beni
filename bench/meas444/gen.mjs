// gen.mjs <dir> <n>: writes the five chain forms of #3298/#3277/#2963 into <dir>/<form>/.
import fs from "node:fs";
import path from "node:path";

const [dir, nS] = process.argv.slice(2);
const n = Number(nS);

function cases(n, form) {
  let out = "";
  const bank = "type alias Bank =\n    log : List String\n    n : Int\n\n\n";
  const chk = 'chk : Int → Result String Int\nchk k = if k > 0 then Ok k else Err "bad"\n\n\n';
  if (form === "result") out += `import List\nimport Node exposing (Program)\nimport String\n\n\n${bank}${chk}`;
  if (form === "maybe") out += `import List\nimport Node exposing (Program)\nimport String\n\n\n${bank}look : Bank, Int → Maybe Bank\nlook bank k = if k > 0 then Just { bank | log = List.push bank.log "w", n = k } else Nothing\n\n\n`;
  if (form === "other") out += "import Helpers exposing (Bank)\nimport List\nimport Node exposing (Program)\nimport String\n\n\n";
  if (form === "helpers") out += `import List\n\n\npub ${bank}${chk}`;
  if (form === "page") out += `import Html exposing (Html)\nimport List\nimport String\nimport Tea\n\n\ntype Msg\n    = Step Int\n\n\n${bank}type alias Model =\n    bank : Bank\n    clicks : Int\n\n\n${chk}`;
  if (form !== "helpers") {
    const ind = " ".repeat(form === "page" ? 12 : 4);
    if (form === "page") out += "update : Msg, Model → Model\nupdate msg m =\n    case msg of\n        Step k →\n            b0 = m.bank\n";
    else out += "step : Bank, Int → Bank\nstep b0 k =\n";
    for (let i = 0; i < n; i++) {
      const callee = form === "maybe" ? `look b${i}` : form === "other" ? `Helpers.apply${i} b${i}` : `apply${i} b${i}`;
      const mb = form === "maybe";
      const ok = mb ? "Just" : "Ok";
      const err = mb ? "Nothing" : `Err p${i}`;
      const pushed = mb ? '"none"' : `p${i}`;
      out += `${ind}b${i + 1} =\n${ind}    case ${callee} (k - ${i % 4}) of\n${ind}        ${ok} nb${i} →\n${ind}            nb${i}\n\n${ind}        ${err} →\n${ind}            { b${i} | log = List.push b${i}.log ${pushed} }\n`;
    }
    if (form === "page") {
      out += `${ind}{ m | bank = b${n}, clicks = m.clicks + 1 }\n\n\n`;
      out += 'view : Model → Html Msg\nview m =\n    <main>\n        <button id="a" onClick={Step 1}>a</button>\n        <p id="out">{String.join m.bank.log "," ++ " " ++ String.fromInt m.clicks}</p>\n    </main>\n\n\nmain : Tea.Program\nmain = Tea.sandbox { init = λ⊤ → { bank = { log = [], n = 0 }, clicks = 0 }, update = update, view = view }\n';
    } else {
      out += `${ind}b${n}\n\n\n`;
      out += 'show : Bank → String\nshow b = String.join b.log "," ++ " " ++ String.fromInt b.n\n\n\nmain : Program\nmain = Node.printLines (List.map [ 1, 3, 5 ] λk → show (step { log = [], n = 0 } k))\n';
    }
  }
  if (form === "maybe" || form === "other") return out;
  for (let i = 0; i < n; i++) out += `\n\n${form === "helpers" ? "pub " : ""}apply${i} : Bank, Int → Result String Bank\napply${i} bank k =\n    a = (chk (k - ${i % 3}))?\n    Ok { bank | log = List.push bank.log "w${i}", n = a }\n`;
  return out;
}

function arms(n) {
  let out = "import Maybe\nimport Node exposing (Program)\nimport String\n\n\ntype alias R =\n    n : Int\n    xs : List Int\n\n\nbump : R, Int → R\nbump r k = { r | n = r.n + k }\n\n\nstep : Maybe Int, R → R\nstep k r0 =\n";
  for (let i = 1; i <= n; i++) out += `    r${i} = Maybe.withDefault (Maybe.map k (bump r${i - 1} _)) { n = ${i}, xs = [] }\n`;
  out += `    r${n}\n\n\nmain : Program\nmain = Node.printLines [ String.fromInt (step (Just 2) { n = 1, xs = [ 1 ] }).n ]\n`;
  return out;
}

const w = (p, s) => { fs.mkdirSync(path.dirname(p), { recursive: true }); fs.writeFileSync(p, s); };
w(`${dir}/result/R.beni`, cases(n, "result"));
w(`${dir}/maybe/M.beni`, cases(n, "maybe"));
w(`${dir}/other/C/Main.beni`, cases(n, "other"));
w(`${dir}/other/C/Helpers.beni`, cases(n, "helpers"));
w(`${dir}/page/P.beni`, cases(n, "page"));
w(`${dir}/arms/A.beni`, arms(n));
