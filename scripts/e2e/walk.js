// Everything a plugin can reach: from globalThis, and from what the syntax itself makes. One line each, held against
// reach.txt by scripts/e2e/plug.py. Names and lengths of functions are left out.
let sites = [];
function starts() {
  const s = { globalThis };
  s.fn = function f() {}; s.arrow = () => 1; s.class = class A { static #x = 1; static { this.y = 1; } };
  s.generator = function* () { yield 1; }; s.generated = s.generator();
  s.async = async function () {}; s.promise = s.async(); s.asyncGenerator = async function* () { yield 1; }; s.asyncGenerated = s.asyncGenerator();
  s.arguments = (function () { return arguments; })(1); s.strictArguments = (function () { "use strict"; return arguments; })(1);
  s.template = ((x) => x)`a${1}b`; s.regexp = /a/g; s.match = "a".match(/(?<n>a)/d); s.matches = "aa".matchAll(/a/g);
  s.arrayIterator = [][Symbol.iterator](); s.stringIterator = ""[Symbol.iterator](); s.mapIterator = new Map().entries(); s.setIterator = new Set().values();
  s.wrapped = Iterator.from({ next() { return { done: true }; } }); s.helper = [].values().map((x) => x); s.bigint = 1n; s.symbol = Symbol("x");
  s.meta = import.meta; s.bound = s.fn.bind(1); s.rawJSON = JSON.rawJSON("1");
  try { s.concat = Iterator.concat([1]); } catch {}
  try { null.x; } catch (e) { s.error = e; }
  const old = Error.prepareStackTrace;
  Error.prepareStackTrace = (e, c) => { sites = c; return "x"; };
  s.trace = new Error("t").stack; s.sites = sites; Error.prepareStackTrace = old;
  const o = {}; Error.captureStackTrace(o); s.captured = o;
  return s;
}
export function run() {
  const seen = new Map(), out = [], q = [];
  const add = (v, path) => {
    if (v === null || (typeof v !== "object" && typeof v !== "function")) return;
    if (!seen.has(v)) { seen.set(v, path); q.push(v); }
  };
  const s = starts(); for (const k of Object.keys(s)) add(s[k], k === "globalThis" ? "" : "<" + k + ">");
  while (q.length) {
    const v = q.shift(), p = seen.get(v);
    add(Object.getPrototypeOf(v), p + ".__proto__");
    for (const k of Reflect.ownKeys(v)) {
      const d = Object.getOwnPropertyDescriptor(v, k), n = p + (p ? "." : "") + String(k), kind = typeof d.value;
      if (typeof v === "function" && (k === "length" || k === "name") && (kind === "number" || kind === "string")) continue;
      if (d.get || d.set) { out.push(n + " accessor"); add(d.get, n + "(get)"); add(d.set, n + "(set)"); }
      else { out.push(n + " " + kind + (kind === "object" || kind === "function" ? "" : " " + JSON.stringify(String(d.value).slice(0, 60)))); add(d.value, n); }
    }
  }
  return out.sort().join("\n") + "\n";
}
