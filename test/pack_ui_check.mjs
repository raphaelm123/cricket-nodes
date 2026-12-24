// Uses the Fabrication pack window like a person would, against the dev server:  node test/pack_ui_check.mjs [folder for screenshots]
import assert from 'node:assert/strict';
import { join } from 'node:path';
import { open, sleep } from './ui_check.cdp.mjs';

const shots = process.argv[2];
const p = await open({ width: 760, height: 720 });
const shot = (n) => shots && p.shot(join(shots, 'pack_' + n + '.png'));
let failed = 0;
async function check(name, fn) {
  try { p.errors.length = 0; await fn(); assert.deepEqual(p.errors, [], 'errors on the page'); console.log('ok    ' + name); } catch (e) { failed++; console.log(`FAIL  ${name}\n      ${String(e.stack).split('\n').slice(0, 5).join('\n      ')}`); await shot('fail_' + failed); }
}
const go = async (recipe, extra = '') => { await p.cdp('Page.navigate', { url: `${p.base}pack.html?recipe=${recipe}${extra}` }); await sleep(300); await p.until("!!window.CricketPack && !!document.querySelector('h1')"); await sleep(120); };
const text = (sel) => p.eval(`(document.querySelector('${sel}') || {}).innerText || ''`);
const pick = async (sel, value) => { await p.eval(`(() => { const e = document.querySelector('${sel}'); e.value = ${JSON.stringify(value)}; e.dispatchEvent(new Event('change', { bubbles: true })); })()`); await sleep(250); };
const click = async (sel) => { await p.eval(`document.querySelector('${sel}').scrollIntoView({ block: 'center' })`); await p.click(...(await p.at(sel))); await sleep(150); };

await check('the parts, how they are made and one button are there at once', async () => {
  await go('39_shelf_with_drawings');
  assert.match(await text('main'), /7 pieces, 3 different parts/);
  assert.equal(await p.eval("document.querySelectorAll('tbody tr').length"), 3);
  assert.equal(await p.eval("document.querySelector('#save').disabled"), false);
  assert.ok(await p.eval("document.querySelector('#save').getBoundingClientRect().bottom <= innerHeight"), 'the button is in sight');
  assert.ok(await p.eval("[...document.querySelectorAll('main > h1, main > h2, main > table')].every((e) => Math.abs(e.getBoundingClientRect().left - 18) < 2)"), 'everything stands under each other');
  await shot('first');
});
await check('only the settings that matter are shown', async () => {
  assert.ok(await p.eval("!!document.querySelector('#o_width') && !!document.querySelector('#o_stock')"));
  await pick('tr[data-part="3"] select', 'print');
  assert.equal(await p.eval("!!document.querySelector('#o_stock')"), false);
  assert.equal(await p.eval("document.querySelector('#f_saw').disabled"), true);
  assert.equal(await p.eval("document.querySelector('#f_print').disabled"), false);
  await pick('tr[data-part="3"] select', 'saw');
});
await check('a sheet that is too small gives a warning, and typing keeps the cursor', async () => {
  await click('#o_height');
  await p.eval("document.querySelector('#o_height').select()");
  await p.type('250');
  await sleep(900);
  assert.match(await text('#watch'), /Side board.* does not fit on a sheet of 2440 x 250/s);
  assert.equal(await p.eval("document.activeElement.id"), 'o_height');
  await shot('small_sheet');
  await p.eval("document.querySelector('#o_height').select()");
  await p.type('1220');
  await sleep(900);
  assert.doesNotMatch(await text('#watch'), /does not fit/);
});
await check('the sheets can be seen before saving', async () => {
  await click('#fit');
  await sleep(300);
  await p.until("document.querySelectorAll('#sheets img').length === 1");
  await sleep(200);
  assert.ok(await p.eval("document.querySelector('#sheets img').naturalWidth > 0"));
  await p.eval("document.querySelector('#fit').scrollIntoView()");
  await shot('sheets');
});
await check('without files there is nothing to save', async () => {
  for (const k of ['cutting', 'saw', 'list', 'pdf', 'drawings']) await click('#f_' + k);
  assert.equal(await p.eval("document.querySelector('#save').disabled"), true);
  assert.match(await text('#say'), /at least one/);
  for (const k of ['cutting', 'saw', 'list', 'pdf', 'drawings']) await click('#f_' + k);
  await shot('files');
});
await check('saving says what is in the folder and offers to open it', async () => {
  await click('#save');
  await p.until("document.querySelector('h1').innerText === 'Your pack is saved'");
  assert.match(await text('#done'), /Cutting\/18 mm/);
  await shot('saved');
  await click('#back');
  await p.until("!!document.querySelector('table')");
});
await check('tubes offer a saw list, and stickers and STEP can be switched on', async () => {
  await go('48_tube_table');
  assert.match(await text('main'), /5 pieces, 3 different parts/);
  for (const f of ['step', 'stickers']) assert.equal(await p.eval(`document.querySelector('#f_${f}').disabled`), false);
  assert.equal(await p.eval("document.querySelector('#f_timber').disabled"), true);
  await click('#f_stickers');
  assert.equal(await p.eval("document.querySelector('#f_stickers').checked"), true);
  await shot('tubes');
});
await check('a model with nothing to make says so', async () => {
  await go('40_none');
  assert.match(await text('main'), /No pack yet/);
});
await check('a narrow dark window', async () => {
  await p.cdp('Emulation.setDeviceMetricsOverride', { width: 480, height: 640, deviceScaleFactor: 1, mobile: false });
  await go('32_star_lantern', '&theme=dark');
  await p.until("!!document.querySelector('table')");
  assert.ok(await p.eval("document.documentElement.scrollWidth <= innerWidth && document.querySelector('main').scrollWidth <= document.querySelector('main').clientWidth"), 'nothing sticks out');
  await shot('narrow_dark');
});
await p.close();
console.log(failed ? `${failed} failed` : 'all ok');
process.exit(failed ? 1 : 0);
