// Reads every listed rope's points at chosen frames of a recording, set up as the recorder did, with the blob's
// centre for lining the reads up with the recording. Memory reads only (OBJECTS_SPEC 13.3 gives the layout).
//   WAVE_FRAMES=0,1,... node tools/emu/ropes.mjs <jobs.json> <run name> <out.json> <x> <y> <scale y> [more ropes]
import { Emu } from './ppsspp.mjs';
import { liveBodies, moveTo, findBodies } from './bodies.mjs';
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
  const read = await readPools(frame);
  all.push({ frame, ...read });
}
await emu.buttons(release);
fs.writeFileSync(out, JSON.stringify(all, null, 1));
emu.close();

async function readPools(frame) {
const ram = await emu.read(RAM, SIZE);
const blobs = (await findBodies(emu)).map((b) => ({ x: b.x, y: b.y, size: b.size }));
const ropes = [];
for (let p = 0; p < numbers.length; p += 3) {
  const [x, y, sy] = numbers.slice(p, p + 3).map(Number);
  const my = -y, hits = [];
  for (let o = 0; o + 32 < ram.length; o += 4) {
    if (Math.abs(ram.readFloatLE(o) - x) > 0.01 || Math.abs(ram.readFloatLE(o + 4) - my) > 0.01) continue;
    if (ram.readFloatLE(o + 8) !== 0 || ram.readFloatLE(o + 12) !== 1) continue;
    if (Math.abs(ram.readFloatLE(o + 16) - x) > 0.01 || Math.abs(ram.readFloatLE(o + 20) - (my - 20 * sy)) > 0.05) continue;
    const base = o - 304, which = ram.readInt32LE(base + 168), count = ram.readInt32LE(base + 172);
    if (count !== 6 || (which !== 0 && which !== 1)) continue;
    const buffer = (k) => { const at = ram.readUInt32LE(base + 160 + 4 * k) - RAM; return Array.from({ length: 6 }, (_, i) => [ram.readFloatLE(at + 8 * i), -ram.readFloatLE(at + 8 * i + 4)]); };
    hits.push({ address: RAM + base, now: buffer(which), last: buffer(1 - which), held: ram.readUInt8(base + 1700) });
  }
  ropes.push({ x, y, hits });
  console.log(`frame ${frame} rope ${x},${y}: ${hits.length} found`, hits.map((h) => `Q5 ${h.now[5].map((v) => v.toFixed(2))} held ${h.held}`), 'blob', blobs.map((b) => `${b.x.toFixed(1)},${b.y.toFixed(1)}`).join(' '));
}
return { pools: ropes, blobs };
}
