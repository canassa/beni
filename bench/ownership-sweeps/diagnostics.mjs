// diagnostics.mjs: what a build of a sweep's program reported, read from `beni build --diagnostics=json`, never
// from the prose of the text form (which changes when a message is made easier to read: #3302, #3308).
//
// `--diagnostics=json` prints one array on standard error, sorted by file, position and code; each object has
// `code`, `severity`, `span` (`file`, `start` and `end` with `line` and `col`), `title` and `message`
// (`skills/beni/references/cli.md`, *Exit codes and diagnostics*; `src/render/json.zig`).

// The ownership checker's refusals: the codes whose message holds its own places (`src/Session.zig`'s
// `lookupSource`; `diagnostic.zig`, the codes appended with the checker's enforcement).
export const refusalCodes = new Set([
  'list_still_used', 'top_level_list_changed', 'view_changes_model', 'list_may_be_shared',
  'record_still_used', 'top_level_record_changed', 'record_may_be_shared', 'comparison_changes_value',
  'false_ownership_word', 'worded_body_calls_javascript', 'borrow_escapes', 'stored_still_used',
  'impure_callback',
]);

// A limit of the checker, not a refusal of the program (`ownership-checker.md` §16.7).
export const limitCodes = new Set(['ownership_limit']);

// The diagnostics a build printed on standard error: every line of it that is a JSON array (the renderer writes
// each wave it is handed as one line, `src/Session.zig`'s `render`). Any other line (a panic, a usage error) is
// no diagnostic: the caller reads it from the text. A line that looks like an array and does not parse is a fault
// of the renderer, and it stops the sweep.
export function diagnosticsOf(stderr) {
  return stderr.split('\n').filter((line) => line.startsWith('[') && line.endsWith(']')).flatMap((line) => JSON.parse(line));
}

// `file:line:col` of a diagnostic's start.
export const where = (d) => `${d.span.file}:${d.span.start.line}:${d.span.start.col}`;

// The first error of the build whose code is in `codes`, or undefined.
export const firstError = (diags, codes) => diags.find((d) => d.severity === 'error' && (!codes || codes.has(d.code)));

// A fault of the compiler that it reports as a diagnostic (`INTERNAL ERROR`).
export const internalCodes = new Set(['internal']);
