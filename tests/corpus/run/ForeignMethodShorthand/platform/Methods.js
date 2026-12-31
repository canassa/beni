import { Writable } from "node:stream";

export const failInput = (code) => {
  let seen = "nothing";
  const stdin = new Writable({
    write(chunk, encoding, callback) {
      seen = code + " " + chunk + " " + encoding;
      callback(new Error(code));
    },
  });
  stdin.on("error", () => {});
  stdin.write("x");
  return seen;
};

export const objectForms = (n) => {
  let kept = "";
  const o = {
    same(first) { return first; },
    get twice() { return n * 2; },
    set keep(value) { kept = "set:" + value; },
    async later(ignored) { return ignored; },
    *count(from, to) { for (let at = from; at < to; at++) { yield at; } },
    "a string"(text) { return text + 5; },
    nested: { inner(deep) { if (deep) { return deep * 3; } return 0; } },
  };
  o.keep = n;
  const later = o.later(n) instanceof Promise ? "async" : "sync";
  return [o.same(n), o.twice, kept, o["a string"](n), o.nested.inner([...o.count(n, n + 1)][0]), later].join(" ");
};

export const parameterForms = (n) => {
  const fallback = 7;
  const o = {
    all(
      plain,
      preset = fallback,
      { short, long: renamed, missing = 3, ["com" + "puted"]: named = plain } = {},
      [head, ...tail] = [],
      ...rest
    ) {
      return [plain, preset, short, renamed, missing, named, head, ...tail, ...rest].join(" ");
    },
  };
  return o.all(n, undefined, { short: 1, long: 2, computed: 4 }, [n * 10], 60);
};

export const computedKeys = (key) => {
  const o = {
    [key](one) { return key + ":" + one; },
    [key + "!"](two) { return key + "!:" + two; },
    *[Symbol.iterator](unused) { yield "iterated"; },
  };
  return [o[key](1), o[key + "!"](2), ...o].join(" ");
};

class Base {
  constructor(start) { this.start = start; }
  total(extra) { return this.start + extra; }
}

class Counter extends Base {
  #secret(tag) { return tag + this.start; }
  get doubled() { return this.start * 2; }
  set reset(next) { this.start = next; }
  static make(from) { return new Counter(from); }
  static label(tag, { value }) { return tag + value; }
  *pair(step = 1) { yield this.start; yield this.start + step; }
  total(more) { return super.total(more); }
  reveal(prefix) { return this.#secret(prefix); }
}

export const classForms = (n) => {
  const made = Counter.make(n);
  const line = [made.doubled, made.total(1)];
  made.reset = n + 1;
  line.push(made.total(6));
  made.reset = n;
  line.push([...made.pair()].join(","), Counter.label("static:", { value: n }), made.reveal("private:"));
  return line.join(" ");
};
