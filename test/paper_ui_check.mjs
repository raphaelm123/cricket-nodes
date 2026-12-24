// Uses the workshop nodes on the canvas like a person would, against the dev server:  node test/paper_ui_check.mjs [folder for screenshots]
import assert from 'node:assert/strict';
import { join } from 'node:path';
import { open, sleep } from './ui_check.cdp.mjs';

const shots = process.argv[2];
const p = await open({ width: 1440, height: 900 });
const shot = (n) => shots && p.shot(join(shots, 'paper_' + n + '.png'));
let failed = 0;
async function check(name, fn) {
  try { p.errors.length = 0; await fn(); assert.deepEqual(p.errors, [], 'errors on the page'); console.log('ok    ' + name); } catch (e) { failed++; console.log(`FAIL  ${name}\n      ${String(e.stack).split('\n').slice(0, 5).join('\n      ')}`); await shot('failed'); }
}
// Clicks only once the canvas has stopped moving and the thing is on the screen.
const still = async (sel) => { for (let was = null, n = 0; n < 100; n++) { const at = await p.at(sel); if (was && at[0] > 0 && at[0] < 1440 && at[1] > 0 && at[1] < 900 && Math.hypot(at[0] - was[0], at[1] - was[1]) < 0.5) return at; was = at; await sleep(100); } throw new Error('Never came into view: ' + sel); };
const press = async (sel) => { await p.click(...(await still(sel))); await sleep(120); };
const look = async (id) => { await p.eval(`CK.V.select(['${id}']); CK.V.show ? CK.V.show(['${id}']) : CK.V.fit(['${id}'])`); await sleep(500); };
const moves = () => p.eval("JSON.stringify(CK.S.nodes.get('set').inputs.moves || null)").then(JSON.parse);
const place = (key) => p.eval(`(() => { const r = document.querySelector('#paper g[data-key="${key}"]').getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2]; })()`);

await p.go();
await p.eval("CK.H.send({ t: 'example', id: '39_shelf_with_drawings' })");
await p.until("CK.S.nodes.size > 5 && CK.S.result");
await p.idle();

await check('the page is on the node, without a click', async () => {
  await look('set');
  await p.until(`!!document.querySelector('.node[data-id="set"] .sheet svg')`);
  assert.match(await p.eval(`document.querySelector('.node[data-id="set"] .pager').innerText`), /Overview \(1 of 6\)/);
  await shot('node');
});
await check('the pages can be turned', async () => {
  await press('.node[data-id="set"] .pager button[aria-label="Next page"]');
  await p.until(`/Views \\(2 of 6\\)/.test(document.querySelector('.node[data-id="set"] .pager').innerText)`);
  await shot('node2');
});
await check('a click enlarges it, and a view can be dragged with its sizes', async () => {
  await press('.node[data-id="set"] .sheet');
  await p.until("!!document.querySelector('#paper g[data-key]')");
  await shot('large');
  const a = await place('Views/Plan'), front = await place('Views/Front');
  await p.drag(a, [a[0] + 180, a[1] + 20]);
  await p.until("!!CK.S.nodes.get('set').inputs.moves");
  await p.idle();
  await sleep(600);
  const b = await place('Views/Plan'), m = await moves();
  assert.ok(Math.abs(b[0] - a[0] - 180) < 4 && Math.abs(b[1] - a[1] - 20) < 4, `it stays where it was dropped: ${a} to ${b}`);
  assert.deepEqual(Object.keys(m), ['Views/Plan']);
  const f = await place('Views/Front');
  assert.ok(Math.hypot(f[0] - front[0], f[1] - front[1]) < 1, 'nothing else moves');
  await shot('dragged');
});
await check('the arrow keys move it too, and Put back undoes all of it', async () => {
  const m = await moves();
  await p.key('ArrowRight');
  await sleep(700);
  assert.equal((await moves())['Views/Plan'][0], m['Views/Plan'][0] + 1);
  assert.equal(await p.eval("document.activeElement.dataset.key"), 'Views/Plan', 'it stays selected');
  await p.eval("[...document.querySelectorAll('#paper button')].find((b) => b.innerText === 'Put back').click()");
  await sleep(500);
  assert.equal(await moves(), null);
});
await check('Escape closes it and leaves the canvas alone', async () => {
  const n = await p.eval('CK.S.nodes.size');
  await p.key('Escape');
  assert.equal(await p.eval("!!document.querySelector('#paper')"), false);
  assert.equal(await p.eval('CK.S.nodes.size'), n);
});
await check('a slider changes the page', async () => {
  const was = await p.eval(`document.querySelector('.node[data-id="set"] .sheet svg').textContent`);
  await p.eval("CK.V.edit('high', 'value', 1500, true)");
  await p.until(`document.querySelector('.node[data-id="set"] .sheet svg').textContent !== ${JSON.stringify(was)}`);
  assert.match(await p.eval(`document.querySelector('.node[data-id="set"] .sheet svg').textContent`), /1500/);
});
await check('the buttons say what they do', async () => {
  for (const [id, text] of [['d_bay', 'Pick again'], ['save', 'Save everything'], ['set', 'Save as LayOut or PDF']]) assert.match(await p.eval(`document.querySelector('.node[data-id="${id}"]').innerText`), new RegExp(text));
  await look('d_bay');
  await shot('dimension');
  assert.doesNotMatch(await p.eval(`document.querySelector('.node[data-id="d_bay"]').innerText`), /Picked points/, 'what is clicked is not a field to type in');
  await look('save');
  await shot('export');
});
await check('a new Dimension asks for its points', async () => {
  await p.eval("CK.M.add('dimension', [0, 900]); CK.M.commit(); CK.V.sync()");
  await p.idle();
  assert.match(await p.eval("[...document.querySelectorAll('.node')].map((n) => n.innerText).join('|')"), /Pick points/);
});
await p.close();
console.log(failed ? `${failed} failed` : 'all ok');
process.exit(failed ? 1 : 0);
