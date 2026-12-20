// Reads the surface of every water pool at the first recorded frame of a placed recording, the same way the
// recorder sets it up. Memory reads only (OBJECTS_SPEC 13.4 gives the layout).
//   node tools/emu/waves.mjs <jobs.json> <run name> <out.json> <x> <y> <z> [more pools as x y z]
import { Emu } from './ppsspp.mjs';
import { liveBodies, moveTo } from './bodies.mjs';
import fs from 'node:fs';

const [jobsFile, run, out, ...numbers] = process.argv.slice(2);
const job = JSON.parse(fs.readFileSync(jobsFile, 'utf8')).find((j) => j.out.endsWith(`/${run}.json`));
if (!job) throw new Error(`no job for ${run}`);
const RAM = 0x08800000, SIZE = 0x1800000;
const emu = await Emu.open();
await emu.pause();
const release = Object.fromEntries(['ltrigger', 'rtrigger', 'circle', 'cross', 'start'].map((n) => [n, false]));
await emu.buttons(release);
const done = emu.call('game.state.load', { path: job.state, wait: true });
await emu.frames(2);
await done;
const bodies = (await liveBodies(emu)).filter((b) => Math.hypot(b.x, b.y) > 60 || b.size > 1);
await moveTo(emu, bodies[0], job.at[0], job.at[1]);
const still = await emu.read(bodies[0].address - 0x200, 0x540);
for (let k = 0; k < 0x100; k++) still[0x100 + k] = still[0x200 + k] = still[k];
for (let i = 0; i < (job.hold ?? 90); i++) {
  await emu.call('memory.write', { address: bodies[0].address - 0x200, base64: still.toString('base64') });
  await emu.frames(1);
}
// Then the script; the values are read after the frames listed in WAVE_FRAMES (default: the first recorded one).
const wanted = (process.env.WAVE_FRAMES ?? '0').split(',').map(Number);
const keys = job.script.split(',').flatMap((part) => { const [n, k = ''] = part.split(':'); return Array(Number(n)).fill(k); });
const all = [];
let address = null;
for (let frame = 0; frame <= Math.max(...wanted); frame++) {
  await emu.buttons({ ...release, ltrigger: keys[frame].includes('L'), rtrigger: keys[frame].includes('R') });
  await emu.frames(1);
  if (!wanted.includes(frame)) continue;
  const pools = await readPools(frame);
  all.push({ frame, pools });
}
await emu.buttons(release);
fs.writeFileSync(out, JSON.stringify(wanted.length > 1 ? all : all[0].pools, null, 1));
emu.close();

async function readPools(frame) {
const ram = await emu.read(RAM, SIZE);
const pools = [];
for (let p = 0; p < numbers.length; p += 3) {
  const [x, y, z] = numbers.slice(p, p + 3).map(Number);
  const hits = [];
  for (let o = 0; o + 16 < ram.length; o += 4) {
    if (Math.abs(ram.readFloatLE(o) - x) > 0.01 || Math.abs(ram.readFloatLE(o + 8) - z) > 0.01) continue;
    if (Math.abs(Math.abs(ram.readFloatLE(o + 4)) - Math.abs(y)) > 0.01 || ram.readFloatLE(o + 12) !== 1) continue;
    const base = o - 256, n = ram.readInt32LE(base + 308), list = ram.readUInt32LE(base + 288) - RAM;
    if (n < 5 || n > 200 || list < 0 || list + 12 * n > ram.length) continue;
    const rec = (k, f) => ram.readFloatLE(list + 12 * k + f);
    hits.push({ address: RAM + base, n, y: ram.readFloatLE(o + 4), target: ram.readFloatLE(base + 488), phi: ram.readFloatLE(base + 492),
      buoyance: ram.readFloatLE(base + 496), b: Array.from({ length: n }, (_, k) => rec(k, 0)),
      h: Array.from({ length: n }, (_, k) => rec(k, 4)), w: Array.from({ length: n }, (_, k) => rec(k, 8)) });
  }
  pools.push({ x, y, z, hits });
  console.log(`frame ${frame} pool ${x},${y}: ${hits.length} found`, hits.map((h) => `n ${h.n} phi ${h.phi.toFixed(4)} h0..3 ${h.h.slice(0, 4).map((v) => v.toFixed(3))}`));
}
return pools;
}
