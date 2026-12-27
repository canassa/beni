// clock.mjs: what of a run's output is the clock's, not the program's, for every comparison of two runs
// (`run.mjs`, `oracle.mjs`). A `logfmt` line (`core/Log.beni`) starts with its `timestamp=`, and each of its
// spans carries `label=Nms`; the default console sink (`Log.console`) writes no timestamp but appends each
// span as ` label=Nms` too. Those fields are set aside, on every line, and nothing else of the line. A
// page's driver prints the line after the console method that wrote it (`console.info: timestamp=…`).
export function clock(line) {
  const m = line.match(/^((?:console\.[a-z]+: )?)timestamp=\S+ (?=level=)/);
  const rest = m ? m[1] + line.slice(m[0].length) : line;
  return rest.replace(/ ([^\s=]+)=\d+ms(?=\s|$)/g, ' $1=<ms>');
}

// `clock` of every line of `text`.
export function unclocked(text) {
  return text.split('\n').map(clock).join('\n');
}
