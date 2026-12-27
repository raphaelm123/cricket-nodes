// The parts list waits for its button, against the dev server:  node test/list_ui_check.mjs [folder for screenshots]
import assert from 'node:assert/strict';
import { join } from 'node:path';
import { open, sleep } from './ui_check.cdp.mjs';

const shots = process.argv[2];
const p = await open({ width: 1440, height: 900 });
let failed = 0;
async function check(name, fn) {
  try { p.errors.length = 0; await fn(); assert.deepEqual(p.errors, [], 'errors on the page'); console.log('ok    ' + name); } catch (e) { failed++; console.log(`FAIL  ${name}\n      ${String(e.stack).split('\n').slice(0, 5).join('\n      ')}`); if (shots) await p.shot(join(shots, 'list_failed.png')); }
}
// Clicks only once the canvas has stopped moving and the thing is on the screen. Asks for it again when the canvas was not ready.
const still = async (sel) => { for (let was = null, n = 0; n < 60; n++) { const at = await p.at(sel); const on = at[0] > 0 && at[0] < 1440 && at[1] > 0 && at[1] < 900; if (was && on && Math.hypot(at[0] - was[0], at[1] - was[1]) < 0.5) return at; if (!on && n % 10 === 9) await p.eval(`CK.V.show ? CK.V.show(['${id}']) : CK.V.fit(['${id}'])`); was = at; await sleep(100); } throw new Error('Never came into view: ' + sel); };
await p.go();
await p.eval("CK.H.send({ t: 'new' })");
await p.until("CK.S.nodes.size === 0 && CK.S.result");
await p.eval(`CK.M.load({ name: 'Box', nodes: [
  { id: 'w', type: 'slider', inputs: { value: 500, min: 100, max: 2000, step: 1 } }, { id: 'b', type: 'box', inputs: { width: '@w' } },
  { id: 'o', type: 'output', inputs: { geometry: '@b' } }, { id: 'list', type: 'parts_list', inputs: { parts: '@b' } } ].map((n, i) => ({ ...n, pos: [i * 260, 0] })) }, { keep: true }); CK.V.placeMissing(); CK.V.sync(); CK.M.rebase(); CK.H.queueGraph(false)`);
await p.until("CK.S.nodes.size === 4 && CK.S.result && CK.S.result.nodes.list");
await p.idle();
const id = await p.eval("[...CK.S.nodes.values()].find((n) => n.type === 'parts_list').id");
const node = `.node[data-id="${id}"]`;
const later = () => p.eval(`CK.S.result.nodes['${id}'].later || null`);
const words = () => p.eval(`document.querySelector('${node}').innerText`);
await p.eval(`CK.V.select(['${id}']); CK.V.show ? CK.V.show(['${id}']) : CK.V.fit(['${id}'])`);
await sleep(600);

await check('the list waits and says so', async () => {
  assert.equal(await later(), 'click');
  assert.match(await words(), /Not worked out yet/);
  if (shots) await p.shot(join(shots, 'list_waits.png'));
});
await check('its button works it out', async () => {
  await p.idle();
  await p.click(...(await still(`${node} .work-out`)));
  await p.until(`!CK.S.result.nodes['${id}'].later && !!CK.S.result.nodes['${id}'].outputs`);
  assert.doesNotMatch(await words(), /Not worked out yet/);
  assert.equal(await p.eval(`document.querySelector('${node} .work-out').disabled`), true);
  if (shots) await p.shot(join(shots, 'list_done.png'));
});
await check('after a change it waits again and shows no old list', async () => {
  const s = await p.eval("[...CK.S.nodes.values()].find((n) => n.type === 'slider').id");
  await p.eval(`(() => { const n = CK.S.nodes.get('${s}'); CK.M.set(n, "value", n.inputs.value + 50); CK.M.commit(); CK.H.queueGraph(false); })()`);
  await p.until(`CK.S.result.nodes['${id}'].later === 'click' && !CK.S.result.nodes['${id}'].outputs`);
  assert.match(await words(), /Not worked out yet/);
  assert.equal(await p.eval(`document.querySelector('${node} .work-out').disabled`), false);
});
await p.close();
console.log(failed ? `${failed} failed` : 'all ok');
process.exit(failed ? 1 : 0);
