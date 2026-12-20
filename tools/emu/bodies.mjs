// Finds blob bodies in the running game by their rest shape: a regular ring of
// 8, 16 or 32 points with radius 5.1766 * sqrt(size), stored relative to its top point.
// Offsets between a body's arrays were observed in memory while the game ran.
const UNIT = 5.1766, RAM = 0x08800000, SIZE = 0x1800000;
const REST_FROM_POINTS = 0x40c;              // Rest ring, counted from the clean position array.

const ringFor = (size) => (size === 1 ? 8 : size <= 13 ? 16 : 32);

export async function findBodies(emu, from = RAM, length = SIZE) {
  const raw = await emu.read(from, length);
  const f = new Float32Array(raw.buffer.slice(raw.byteOffset, raw.byteOffset + raw.length));
  const found = [];
  for (let i = 0; i < f.length - 66; i++) {
    if (Math.abs(f[i]) > 1e-3 || Math.abs(f[i + 1]) > 1e-3 || !(f[i + 2] > 1) || !(f[i + 2] < 10)) continue;
    let size = 0, n = 0;
    for (const points of [8, 16, 32]) {        // Point n/2 is straight below the first one.
      const r = -f[i + points + 1] / 2;
      const guess = Math.round((r / UNIT) ** 2);
      if (r > 5 && guess >= 1 && guess <= 20 && ringFor(guess) === points && Math.abs(UNIT * Math.sqrt(guess) - r) < 0.01) { size = guess; n = points; }
    }
    if (!size) continue;
    const r = UNIT * Math.sqrt(size);
    let ok = true;
    for (let k = 1; k < n && ok; k++) {
      const a = (2 * Math.PI * k) / n;
      ok = Math.abs(f[i + 2 * k] - r * Math.sin(a)) < 0.02 && Math.abs(f[i + 2 * k + 1] - r * (Math.cos(a) - 1)) < 0.02;
    }
    if (!ok) continue;
    const at = i - REST_FROM_POINTS / 4;
    if (at < 0) continue;
    let x = 0, y = 0;
    for (let k = 0; k < n; k++) { x += f[at + 2 * k] / n; y -= f[at + 2 * k + 1] / n; }
    found.push({ address: from + at * 4, size, n, x, y });
  }
  return found;
}

/** Bodies that moved or were simulated between two looks, so freed ones are left out. */
export async function liveBodies(emu, from, length) {
  const before = await findBodies(emu, from, length);
  const raws = await Promise.all(before.map((b) => emu.read(b.address - 0x200, 0x300)));
  await emu.frames(2);
  const out = [];
  for (let i = 0; i < before.length; i++) {
    const now = await emu.read(before[i].address - 0x200, 0x300);
    if (Buffer.compare(now, raws[i])) out.push(before[i]);
  }
  return out;
}

export const STRIDE = 0x38c0, SLOTS = 34;

/** Reads every slot of the body array starting at `first`; empty slots are null. */
export async function readPool(emu, first) {
  const raw = await emu.read(first - 0x200, STRIDE * SLOTS);
  const out = [];
  for (let slot = 0; slot < SLOTS; slot++) {
    const at = slot * STRIDE + 0x200, rest = at + REST_FROM_POINTS;
    let body = null;
    for (const n of [8, 16, 32]) {
      const r = -raw.readFloatLE(rest + n * 4 + 4) / 2;
      const size = Math.round((r / UNIT) ** 2);
      if (!(size >= 1 && size <= 20) || ringFor(size) !== n || Math.abs(UNIT * Math.sqrt(size) - r) > 0.01) continue;
      const ring = (from) => Array.from({ length: n * 2 }, (_, k) => raw.readFloatLE(from + k * 4) * (k & 1 ? -1 : 1));
      // Two buffers swap roles every step: the current points, and the previous points after friction.
      body = { slot, size, buffers: [ring(at - 0x200), ring(at - 0x100)], last: ring(at), raw: raw.subarray(at - 0x200, at + 0x100) };
    }
    out.push(body);
  }
  return out;
}

/** Moves a blob by shifting every stored position that lies near its middle. x and y alternate in memory. */
export async function moveTo(emu, body, x, y) {
  const at = body.address - 0x200, raw = await emu.read(at, STRIDE), out = Buffer.from(raw);
  let cx = 0, cy = 0;
  for (let k = 0; k < body.n; k++) { cx += raw.readFloatLE(k * 8) / body.n; cy += raw.readFloatLE(k * 8 + 4) / body.n; }
  for (let o = 0; o < STRIDE; o += 4) {
    const isX = o % 8 === 0, c = isX ? cx : cy, v = raw.readFloatLE(o);
    const known = o < 0x380 || (o >= 0x500 && o < 0x530);       // Near 0 other numbers could look like positions.
    if (Math.abs(v - c) < 40 && (known || Math.abs(c) > 60)) out.writeFloatLE(v + (isX ? x - cx : -y - cy), o);
  }
  await emu.call('memory.write', { address: at, base64: out.toString('base64') });
}
