// No example may open with nodes on top of each other:  node test/overlap_ui_check.mjs
import { readdirSync } from 'node:fs';
import { open } from './ui_check.cdp.mjs';

const p = await open({ width: 1440, height: 900 });
await p.go();
const ids = readdirSync(new URL('../cricket/examples', import.meta.url)).filter((f) => f.endsWith('.json')).map((f) => f.slice(0, -5));
let bad = 0;
for (const id of ids) {
  // Only the drawing of the nodes matters here, so nothing is calculated.
  const g = await p.eval(`fetch('/examples/${id}.json').then((r) => r.ok ? r.text() : '')`);
  if (!g) { console.log('no file for ' + id); bad++; continue; }
  const hits = JSON.parse(await p.eval(`(() => {
    CK.H.send = () => {};
    CK.H.receive({ t: 'graph', graph: ${g}, ref: '${id}', rev: 0, origin: 'open' });
    const all = [...CK.V.nodes.values()], out = [];
    for (let i = 0; i < all.length; i++) for (let k = i + 1; k < all.length; k++) {
      const a = all[i], b = all[k], x = Math.min(a.n.pos[0] + a.w, b.n.pos[0] + b.w) - Math.max(a.n.pos[0], b.n.pos[0]), y = Math.min(a.n.pos[1] + a.h, b.n.pos[1] + b.h) - Math.max(a.n.pos[1], b.n.pos[1]);
      if (x > 2 && y > 2) out.push(a.n.id + '+' + b.n.id);
    }
    return JSON.stringify(out);
  })()`));
  if (hits.length) { bad++; console.log(`${id}: ${hits.length} overlaps, such as ${hits.slice(0, 3).join(', ')}`); }
}
await p.close();
console.log(bad ? `${bad} failed` : `all ${ids.length} ok`);
process.exit(bad ? 1 : 0);
