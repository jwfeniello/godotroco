// Replays an input script in the real game from a save state and records every blob, each frame.
//   node tools/emu/record.mjs <state.ppst> <script> <out.json> [shot+shot+...]
//   node tools/emu/record.mjs jobs.json     (a list of jobs as described in recorder.mjs)
// Script: comma separated "frames:buttons", e.g. 30:,90:R,60:,12:LR,60:,4:O,90:
// Buttons: L, R, O (circle), X (cross). Positions are written y-down.
// Each body gets its points after the step, the exact previous points the next step will use, and
// `last`, the points one step earlier.
import { Emu } from './ppsspp.mjs';
import { record } from './recorder.mjs';
import fs from 'node:fs';

const [first, script, out, shots = ''] = process.argv.slice(2);
const jobs = script ? [{ state: first, script, out, shots: shots.split('+').filter(Boolean).map(Number) }]
  : JSON.parse(fs.readFileSync(first));
const emu = await Emu.open();
await emu.pause();
let failed = 0;
for (const job of jobs) {
  try { console.log(await record(emu, job)); } catch (e) { failed++; console.log(`FAILED ${job.out}: ${e.message}`); }
}
emu.close();
process.exitCode = failed ? 1 : 0;
