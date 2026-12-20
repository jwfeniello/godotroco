// Puts "points" (current) and "prev" the right way round in recordings made before recorder.mjs followed each
// body's buffers by itself.   node tools/emu/repair.mjs <folder>...
import fs from 'node:fs';
import { followBuffers } from './recorder.mjs';
for (const dir of process.argv.slice(2)) {
  for (const name of fs.readdirSync(dir).filter((n) => n.endsWith('.json'))) {
    const file = `${dir}/${name}`, run = JSON.parse(fs.readFileSync(file));
    if (!run.frames) continue;
    const turned = followBuffers(run.frames);
    if (turned.length) { fs.writeFileSync(file, JSON.stringify(run)); console.log(name, turned.length, 'turned, in frames', [...new Set(turned.map((t) => t.start))].slice(0, 14).join(' ')); }
  }
}
