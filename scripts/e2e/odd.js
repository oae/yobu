// Everything whose answer could hang on chance, on addresses, on the clock or on what lay in memory before: the order of
// keys, sorting without an order, stacks, numbers, NaN's bits, fresh memory, how much of it there is. See plug.py.
const parts = {
  keys(next) {
    const o = {}, m = new Map();
    for (let i = 0; i < 2000; i++) { o["k" + next() % 900] = i; if (i % 3 === 0) o[next() % 500] = i; if (i % 7 === 0) delete o["k" + next() % 900]; }
    for (const k in o) m.set({ k }, Symbol(k));
    return JSON.stringify(o) + [...m.values()].map(String) + Reflect.ownKeys(globalThis).map(String);
  },
  sort(next) {
    const a = Array.from({ length: 3000 }, (_, i) => ({ k: next() % 50, i }));
    return [a.toSorted((p, q) => p.k - q.k), a.toSorted((p, q) => (p.i ^ q.i) % 3 - 1)].map((b) => b.map((o) => o.i));
  },
  stacks() {
    const out = [], f = (n) => { if (n) return [n].map(() => f(n - 1))[0]; out.push(new Error("a").stack); null.x; };
    for (const g of [() => f(5), () => JSON.parse("{"), () => new RegExp("("), () => "a".repeat(-1), () => new Array(-1), () => decodeURI("%"), () => nothing]) try { g(); } catch (e) { out.push(e + e.stack); }
    return out;
  },
  numbers(next) {
    const out = [];
    for (let i = 0; i < 300; i++) {
      const v = (next() / 2 ** 31 - 0.5) * 10 ** (next() % 40 - 20);
      out.push(v, v.toString(3), v.toFixed(5), v.toLocaleString(), Math.sin(v), Math.exp(v % 9), Math.hypot(v, 1), Math.atan2(v, 2), (BigInt(next()) ** 5n).toString(36));
    }
    return out;
  },
  bits() {
    const f = new Float64Array([NaN, 0 / 0, Infinity - Infinity, Math.sqrt(-1), parseFloat("q"), -NaN, +undefined]);
    let dirty = 0;
    for (let i = 0; i < 12; i++) {
      const a = new ArrayBuffer(100 + i * 50, { maxByteLength: 40000 });
      a.resize(30000);
      for (const v of new Uint8Array(a)) dirty |= v;
      for (const v of new Uint8Array(new ArrayBuffer(700 + i).transfer(9000 + i))) dirty |= v;
    }
    return new Uint8Array(f.buffer).toHex() + dirty;
  },
  time: () => [Date.now(), new Date(), new Date(2020, 5, 1).getTime(), new Date().getTimezoneOffset(), typeof performance, typeof Math.random],
  words: () => ["ı", "I", "i", "İ", "ß", "é", "z", "ä", "你"].toSorted((a, b) => a.localeCompare(b)) + "ıIiİ".toLocaleUpperCase("tr") + (1234567.891).toLocaleString("de"),
  weak: () => [typeof WeakRef, typeof FinalizationRegistry, new WeakMap([[{}, 1]]).get({})],
};
export function run(text) {
  let x = 12345;
  const next = () => (x = x * 48271 % 2147483647);
  return Object.entries(parts).map(([name, f]) => name + ": " + f(next)).join("\n") + text;
}
// Right up to the end of its memory: the last number is the same every time, or there is no answer at all.
export function near(text) {
  const all = [];
  for (let i = 0; i < 29; i++) all.push(new Uint8Array(1 << 20).fill(i));
  return all.length + text;
}
