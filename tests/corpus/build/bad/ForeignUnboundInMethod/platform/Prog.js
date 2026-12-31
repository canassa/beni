class Host {
  static read(name) { return process.env[name]; }
  [require("node:os").EOL](line) { return line; }
}

export const say = (line) => {
  const o = {
    preset(text, width = window.innerWidth) { return text + width; },
    pattern({ size = document.title }) { return size; },
    branch(flag) { if (Bun) { return flag; } return null; },
    Deno(version) { return version; },
    value: Deno,
  };
  return { text: line + Host.read(line) + o.value };
};
