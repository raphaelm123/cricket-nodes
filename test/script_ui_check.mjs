// Writes a node in Ruby on the canvas like a person would, against the dev server:  node test/script_ui_check.mjs [folder for screenshots]
import assert from 'node:assert/strict';
import { join } from 'node:path';
import { open, sleep } from './ui_check.cdp.mjs';

const shots = process.argv[2];
const p = await open({ width: 1440, height: 900 });
const shot = (n) => shots && p.shot(join(shots, 'script_' + n + '.png'));
let failed = 0;
async function check(name, fn) {
  try { p.errors.length = 0; await fn(); assert.deepEqual(p.errors, [], 'errors on the page'); console.log('ok    ' + name); } catch (e) { failed++; console.log(`FAIL  ${name}\n      ${String(e.stack).split('\n').slice(0, 5).join('\n      ')}`); await shot('failed'); }
}
const press = async (sel) => { await p.click(...(await p.at(sel))); await sleep(120); };
const fill = (label, v) => p.eval(`(() => { const e = document.querySelector('#script [aria-label="${label}"]'); e.value = ${JSON.stringify(v)}; e.dispatchEvent(new Event('input', { bubbles: true })); })()`);
const says = () => p.eval("document.querySelector('#script .say').textContent");
const seen = "!!document.querySelector('#script')";
// The code is different every time, so leave given in an earlier run does not count.
const once = Math.random().toString(36).slice(2, 10), name = 'Zigzag ' + once;

await p.go();
await p.eval("CK.H.send({ t: 'new' })");
await p.until('CK.S.open');
await p.idle();
await p.eval('CK.S.nodes.clear(); CK.M.commit(); CK.V.sync()');
await check('adding the node opens the window', async () => {
  await p.eval("CK.C.place('script', [200, 200])");
  await p.until(seen);
  await shot('new');
  assert.equal(await p.eval("document.activeElement.getAttribute('aria-label')"), 'Name of the node');
});
await check('it asks for a name', async () => {
  await press('#script .save');
  assert.match(await says(), /name first/);
});
await check('a mistake is shown with its line, and the window stays', async () => {
  await fill('Name of the node', name);
  await fill('Ruby code', `# ${once}\nx = (1 +\n(0...count).map { |i| pt(i, 0, 0) }`);
  await press('#script .save');
  await p.until("document.querySelector('#script .say').textContent !== ''");
  assert.match(await says(), /^Line \d: /);
  await shot('mistake');
});
await check('Save and run makes it work, with its own inputs', async () => {
  await fill('Ruby code', `# ${once}\n(0...count).map { |i| pt(width * i, 0, 0) }`);
  await press('#script .save');
  await p.until(`!${seen}`);
  await p.idle();
  const n = JSON.parse(await p.eval("JSON.stringify([...CK.S.nodes.values()].map((n) => [n.id, n.type, CK.M.spec(n).inputs.map((i) => i.name)]))"));
  assert.equal(n.length, 1);
  assert.match(n[0][1], /^my:zigzag/);
  assert.deepEqual(n[0][2], ['count', 'width']);
  await p.until(`CK.S.result && CK.S.result.nodes['${n[0][0]}'] && CK.S.result.nodes['${n[0][0]}'].outputs`);
  assert.equal(await p.eval(`CK.M.state('${n[0][0]}').text || ''`), '');
  await shot('node');
});
await check('the button on the node opens it again, and Escape closes it', async () => {
  await press('.node .pick');
  await p.until(seen);
  assert.match(await p.eval("document.querySelector('#script .code').value"), new RegExp(once));
  assert.equal(await p.eval("!!document.querySelector('#script .foreign')"), false, 'your own code needs no warning');
  await p.key('Escape'); // from the code to the button
  await p.key('Escape');
  await p.until(`!${seen}`);
});
await check('changes are not lost by accident', async () => {
  await press('.node .pick');
  await p.until(seen);
  await fill('What it does', 'Points in a row');
  await press('#script .second');
  assert.match(await says(), /not saved/);
  await press('#script .second');
  assert.equal(await p.eval(seen), false);
});
await check('a script from somebody else waits, warns, and runs after Allow', async () => {
  const code = `# other ${once}\n[pt(1, 2, 3)]`;
  const g = { cricket: 1, name: 'From the internet', nodes: [{ id: 'a', type: 'my:other' }], blocks: { 'my:other': { name: 'Other', nodes: [], code, inputs: [], outputs: [{ name: 'p', type: 'point', access: 'list' }] } } };
  await p.eval(`CK.H.receive({ t: 'graph', graph: ${JSON.stringify(g)}, ref: CK.S.ref, rev: 0, origin: 'open' }); CK.H.queueGraph(false)`);
  await p.until("CK.S.nodes.has('a')");
  await p.idle();
  await p.until("/press Allow/.test(CK.M.state('a').text || '')");
  await shot('waits');
  await press('.node[data-id="a"] .pick');
  await p.until("!!document.querySelector('#script .foreign')");
  assert.equal(await p.eval("document.querySelector('#script .save').innerText"), 'Allow and run');
  await shot('foreign');
  // The warning stays right above the button, also in a narrow window and in the dark.
  for (const [w, h, theme] of [[1440, 900, 'dark'], [480, 700, 'light'], [480, 700, 'dark']]) {
    await p.size(w, h);
    await p.cdp('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-color-scheme', value: theme }] });
    await sleep(150);
    await shot(`foreign_${w}_${theme}`);
    const [risk, save, wide] = JSON.parse(await p.eval("JSON.stringify([...['#script-risk', '#script .save'].map((q) => { const r = document.querySelector(q).getBoundingClientRect(); return [r.left, r.top, r.right, r.bottom]; }), innerWidth])"));
    assert.ok(risk[3] <= save[1] && save[1] - risk[3] < 40, 'the warning is not right above the button');
    assert.ok(risk[0] >= 0 && risk[1] >= 0 && risk[2] <= wide && save[2] <= wide && save[3] <= h, `cut off at ${w} wide: ${risk} ${save}`);
  }
  assert.match(await p.eval("document.querySelector('#script-risk').innerText"), /anything on this computer that you can.*delete.*understand or trust/s);
  await p.cdp('Emulation.setEmulatedMedia', { features: [] });
  await p.size(1440, 900);
  await sleep(100);
  await press('#script .save');
  await p.until(`!${seen}`);
  await p.until("CK.S.result && CK.S.result.nodes.a && CK.S.result.nodes.a.outputs");
});
const choose = (v) => p.eval(`(() => { const s = document.querySelector('#script .start select'); s.value = ${JSON.stringify(v)}; s.dispatchEvent(new Event('change', { bubbles: true })); })()`);
const start = () => p.eval("JSON.stringify([...document.querySelectorAll('#script .start optgroup')].map((g) => [g.label, [...g.children].map((o) => o.text)]))").then(JSON.parse);
await check('an example fills the window, with several inputs and outputs', async () => {
  await p.eval("CK.C.place('script', [500, 500])");
  await p.until(seen);
  assert.ok((await start()).find((g) => g[0] === 'Examples')[1].length >= 9);
  await choose('example:Spiral stair');
  await sleep(150);
  assert.equal(await p.eval("document.querySelector('#script [aria-label=\"Name of the node\"]').value"), 'Spiral stair');
  assert.equal(await p.eval("document.querySelectorAll('#script .side section')[1].querySelectorAll('.prow:not(.head)').length"), 3);
  await shot('example');
});
await check('several scripts are kept, replaced only when asked, and taken out again', async () => {
  for (const k of ['A', 'B']) {
    await fill('Name of the node', `Kept ${k} ${once}`);
    await press('#script .keep');
    await p.until("/Saved in My scripts/.test(document.querySelector('#script .say').textContent)");
  }
  let mine = (await start()).find((g) => g[0] === 'My scripts')[1].filter((x) => x.includes(once));
  assert.deepEqual(mine, [`Kept A ${once}`, `Kept B ${once}`]);
  await shot('kept');
  await fill('What it does', 'changed');
  await press('#script .keep');
  await p.until("/Press Save again/.test(document.querySelector('#script .say').textContent)");
  await press('#script .keep');
  await p.until("/Replaced it/.test(document.querySelector('#script .say').textContent)");
  for (const k of ['a', 'b']) {
    await choose(`mine:my:kept_${k}_${once}`);
    await sleep(150);
    await press('#script .start button');
    assert.match(await says(), /again to take/);
    await press('#script .start button');
    await p.until(`![...document.querySelectorAll('#script .start option')].some((o) => o.value === 'mine:my:kept_${k}_${once}')`);
  }
});
await check('an example runs on the canvas', async () => {
  await choose('example:Truss');
  await sleep(150);
  if (await p.eval("document.querySelector('#script [aria-label=\"Name of the node\"]').value") !== 'Truss') { await choose('example:Truss'); await sleep(150); }
  await press('#script .save');
  await p.until(`!${seen}`);
  await p.idle();
  const id = await p.eval("[...CK.S.nodes.values()].find((n) => n.type === 'my:truss').id");
  await p.until(`CK.S.result && CK.S.result.nodes['${id}'] && CK.S.result.nodes['${id}'].outputs`);
  assert.equal(await p.eval(`CK.M.state('${id}').text || ''`), '');
  await shot('truss');
});
await check('flatten, graft and the like sit on inputs and outputs', async () => {
  await p.eval("CK.H.receive({ t: 'graph', graph: { cricket: 1, name: 'Lists', nodes: [{ id: 's', type: 'series', inputs: { count: 4 }, pos: [100, 100] }, { id: 'a', type: 'add', inputs: { a: '@s', b: 1 }, pos: [400, 100] }] }, ref: CK.S.ref, rev: 0, origin: 'open' }); CK.H.queueGraph(false); CK.V.fit()");
  await p.idle();
  await sleep(400);
  const menu = async (sel, label) => {
    const at = await p.at(sel);
    await p.eval(`CK.C.context({ clientX: ${at[0]}, clientY: ${at[1]} })`);
    await sleep(120);
    await shot('ports');
    await p.eval(`[...document.querySelectorAll('[role=menuitem], .menu button')].find((b) => b.textContent.includes('${label}')).click()`);
    await sleep(120);
    await p.idle();
  };
  await menu('.node[data-id="a"] .port.in[data-port="a"] .pname', 'Graft');
  await menu('.node[data-id="a"] .port.out .pname', 'Reverse');
  const lists = JSON.parse(await p.eval("JSON.stringify(CK.S.nodes.get('a').lists)"));
  assert.deepEqual(lists['in.a'], ['graft']);
  assert.deepEqual(Object.values(lists)[1], ['reverse']);
  await menu('.node[data-id="a"] .port.in[data-port="a"] .pname', 'Flatten');
  assert.deepEqual(await p.eval("CK.S.nodes.get('a').lists['in.a'].join()"), 'flatten');
  assert.equal(await p.eval("document.querySelector('.node[data-id=\"a\"] .port.in[data-port=\"a\"] .ways').textContent"), 'F');
  await shot('marks');
  await p.eval('CK.C.undo()');
  assert.deepEqual(await p.eval("CK.S.nodes.get('a').lists['in.a'].join()"), 'graft');
});
await p.close();
console.log(failed ? `${failed} failed` : 'all ok');
process.exit(failed ? 1 : 0);
