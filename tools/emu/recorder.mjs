// Records every blob in the real game, frame by frame, while an input script plays.
import { findBodies, liveBodies, readPool, STRIDE, moveTo } from './bodies.mjs';
import fs from 'node:fs';

const NAMES = { L: 'ltrigger', R: 'rtrigger', O: 'circle', X: 'cross' };
const release = (emu) => emu.buttons(Object.fromEntries([...Object.values(NAMES), 'start'].map((n) => [n, false])));

async function load(emu, path) {
  const done = emu.call('game.state.load', { path, wait: true });
  await emu.frames(2);
  await done;
}

/**
 * job: { state, script, out, shots: [frame], at: [x, y], hold, settle }
 * `at` moves the first blob there after loading and pins it for `hold` frames (90 if left out): the
 * game's ground is only solid near the camera, which needs time to arrive. Then `settle` frames pass
 * before the script starts.
 * Returns a line about the result. Throws if PPSSPP keeps missing stop points.
 */
export async function record(emu, job) {
  const { state, script, out, shots = [], at = null, settle = 0, hold = 90, before = 0 } = job;
  async function begin() {
    await release(emu);
    await load(emu, state);
    if (before) await emu.frames(before);
    if (!at && !settle) return true;
    if (at) {
      const bodies = (await liveBodies(emu)).filter((b) => Math.hypot(b.x, b.y) > 60 || b.size > 1);
      if (!bodies.length) throw new Error('no live blob to move');
      await moveTo(emu, bodies[0], at[0], at[1]);
      const still = await emu.read(bodies[0].address - 0x200, 0x540);
      for (let k = 0; k < 0x100; k++) still[0x100 + k] = still[0x200 + k] = still[k];     // No speed.
      for (let i = 0; i < hold; i++) {
        await emu.call('memory.write', { address: bodies[0].address - 0x200, base64: still.toString('base64') });
        await emu.frames(1);
      }
    }
    return settle ? !(await emu.frames(settle)) : true;
  }
  await begin();
  const live = (await liveBodies(emu)).filter((b) => Math.hypot(b.x, b.y) > 20);
  if (!live.length) throw new Error('no live blob found');
  const base = Math.min(...live.map((b) => b.address));
  // Bodies sit in one array; step back to its first slot that ever held a blob.
  let first = base;
  for (const b of await findBodies(emu, base - STRIDE * 30, STRIDE * 30)) if ((base - b.address) % STRIDE === 0) first = Math.min(first, b.address);

  async function attempt() {
    if (!(await begin())) return null;
    const frames = [];
    let previous = await readPool(emu, first);
    for (const part of script.split(',')) {
      const [length, keys = ''] = part.split(':');
      await emu.buttons(Object.fromEntries(Object.entries(NAMES).map(([k, name]) => [name, keys.includes(k)])));
      for (let i = 0; i < Number(length); i++) {
        if (await emu.frames(1)) return null;      // PPSSPP missed a stop; the timing is ruined.
        const pool = await readPool(emu, first);
        const bodies = pool.filter((b, k) => b && (!previous[k] || Buffer.compare(b.raw, previous[k].raw)))
          .map(({ slot, size, buffers, last }) => ({ slot, size, buffers, last }));
        previous = pool;
        if (shots.includes(frames.length)) fs.writeFileSync(out.replace(/\.json$/, `_${String(frames.length).padStart(4, '0')}.png`), await emu.screenshot());
        frames.push({ keys, bodies });
      }
    }
    return frames;
  }

  let frames = null;
  for (let tries = 0; !frames && tries < 5; tries++) frames = await attempt();
  await release(emu);
  if (!frames) throw new Error('PPSSPP kept missing stop points; nothing was saved');
  settleBuffers(frames);
  fs.writeFileSync(out, JSON.stringify({ script, frames }));
  const sizes = (f) => f.bodies.map((b) => b.size).join('+');
  return `${frames.length} frames, sizes ${sizes(frames[0])} -> ${sizes(frames.at(-1))}: ${out}`;
}

// Decides which buffer is current. They swap every step, so as a rule one choice fits a body's whole life:
// the one in which "previous" stays closest to the clean copy of the step before. followBuffers() finds the exceptions.
function settleBuffers(frames) {
  const open = new Map(), lives = [];
  frames.forEach((f, i) => f.bodies.forEach((b) => {
    let life = open.get(b.slot);
    if (!life || life.size !== b.size || life.end !== i - 1) { life = { size: b.size, list: [] }; open.set(b.slot, life); lives.push(life); }
    life.end = i;
    life.list.push([i, b]);
  }));
  for (const { list } of lives) {
    const off = [0, 0];
    for (const [i, b] of list) for (const flip of [0, 1]) b.buffers[(i + flip) & 1].forEach((v, k) => { off[flip] += (v - b.last[k]) ** 2; });
    const flip = off[0] <= off[1] ? 0 : 1;
    for (const [i, b] of list) {
      b.prev = b.buffers[(i + flip) & 1];
      b.points = b.buffers[(i + flip + 1) & 1];
      b.which = (i + flip + 1) & 1;              // The buffer that is current: some of the game's rules use a fixed one.
      delete b.buffers;
    }
  }
  followBuffers(frames);
}

const apart = (a, b) => Math.sqrt(a.reduce((sum, v, k) => sum + (v - b[k]) ** 2, 0) / (a.length / 2));

/** Sometimes the game does not swap: while a blob laughs, for example, not in any step. Its "points" and "prev" are
 *  then the wrong way round. The next frame tells exactly: its clean copy equals the points that were current.
 *  If it equals neither, the emulator stopped inside a step, before its contacts; the clean copy is then the truth. */
export function followBuffers(frames) {
  const turned = [];
  for (let i = 0; i + 1 < frames.length; i++) {
    for (const b of frames[i].bodies) {
      const next = frames[i + 1].bodies.find((o) => o.slot === b.slot && o.size === b.size);
      if (!next?.last || !b.prev) continue;
      if (apart(next.last, b.prev) < 0.001 && apart(next.last, b.points) > 0.001) {
        [b.points, b.prev] = [b.prev, b.points];
        if (b.which !== undefined) b.which ^= 1;
        turned.push({ start: i, slot: b.slot });
      }
      const off = apart(next.last, b.points);
      if (off > 0.001 && off < 4) {
        if (apart(next.last, b.prev) < off * 0.7) b.prev = b.points;
        b.points = next.last.slice();
        turned.push({ start: i, slot: b.slot });
      }
    }
  }
  return turned;
}
