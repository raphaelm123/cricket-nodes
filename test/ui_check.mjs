// Drives the real canvas in a hidden browser against the dev server:  node test/ui_check.mjs [folder for screenshots]
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { open, sleep } from './ui_check.cdp.mjs';

const shots = process.argv[2];
const p = await open({ width: 1440, height: 900 });
await p.cdp('Page.addScriptToEvaluateOnNewDocument', { source: 'navigator.clipboard && (navigator.clipboard.writeText = async () => {})' });
const shot = (name) => shots && p.shot(join(shots, name + '.png'));
const nodes = () => p.eval('JSON.stringify(CK.M.data().nodes)').then(JSON.parse);
const node = async (id) => (await nodes()).find((n) => n.id === id);
const dot = (id, port, side) => p.at(`.node[data-id="${id}"] .port.${side}[data-port="${port}"] > .dot`);
const settle = async () => { await sleep(60); await p.idle(); };
const empty = [900, 820];
let failed = 0;
const only = process.env.ONLY;
async function check(name, fn) {
  if (only && !name.includes(only)) return;
  try { p.errors.length = 0; await fn(); assert.deepEqual(p.errors, [], 'errors on the page'); console.log('ok    ' + name); } catch (e) { failed++; console.log(`FAIL  ${name}\n      ${String(e.stack).split('\n').slice(0, 6).join('\n      ')}`); if (shots) await p.shot(join(shots, 'fail_' + name.replace(/\W+/g, '_') + '.png')); p.hold(); await p.eval('CK.V.cancel(); CK.closePop()'); }
}
const fresh = async (example) => {
  await p.go('?theme=light');
  if (example) await p.eval(`CK.H.send({t:'example', id:'${example}'})`); else await p.click(...(await p.at('.start-do .main')));
  await p.until('CK.S.open && !!CK.S.result', 'the example', 45000);
  await settle();
};

await check('start screen lists the examples', async () => {
  await p.go('?theme=light');
  assert.equal(await p.eval("document.querySelector('#start').hidden"), false);
  assert.ok(await p.eval("[...document.querySelectorAll('.card b')].some((b) => b.textContent === 'Numbers and shapes')"));
  await shot('start');
});

await check('basics: notes are written on the canvas and stay beside their node', async () => {
  await fresh();
  await p.eval("CK.M.load({ name: 'Notes', nodes: [{ id: 'a', type: 'slider', inputs: {}, pos: [0, 0] }, { id: 'n', type: 'note', inputs: { text: 'Look here' }, pos: [0, -80] }, { id: 'h', type: 'note', inputs: { text: 'A heading', size: 'heading', colour: 'plain' }, pos: [300, -80] }] }, { keep: true }); CK.V.sync(); CK.V.fit(); CK.V.select(['n'])");
  await settle(); await sleep(400);
  const [x, y] = await p.at('.node[data-id="n"] .note-text');
  await p.double(x, y);
  await p.until("!!document.querySelector('.note-edit')");
  await p.eval("(() => { const f = document.querySelector('.note-edit'); f.value = 'Two\\nlines'; f.dispatchEvent(new Event('input')); f.blur(); })()");
  await settle();
  assert.equal((await node('n')).inputs.text, 'Two\nlines');
  await p.eval('CK.V.arrange()');
  await settle(); await sleep(400);
  await shot('notes');
  const a = (await node('a')).pos, n = (await node('n')).pos;
  assert.ok(Math.hypot(a[0] - n[0], a[1] - n[1]) < 200, 'still near its node');
});

await check('basics: 2D slider, push button and a slider that plays', async () => {
  await fresh();
  await p.eval("CK.M.load({ name: 'Controls', nodes: [{ id: 'xy', type: 'slider_2d', inputs: {}, pos: [0, 0] }, { id: 'b', type: 'button', inputs: {}, pos: [260, 0] }, { id: 's', type: 'slider', inputs: { value: 3, min: 0, max: 10, step: 1 }, pos: [260, 120] }] }, { keep: true }); CK.V.sync(); CK.V.fit()");
  await settle(); await sleep(400);
  await shot('controls');
  await p.click(...(await p.at('.node[data-id="xy"] .pad')));
  await p.click(...(await p.at('.node[data-id="b"] .pick')));
  await settle();
  assert.deepEqual((await node('xy')).inputs.value, [50, 50]);
  assert.equal((await node('b')).inputs.value, 1);
  await p.eval("document.querySelector('.node[data-id=\"xy\"] .pad').dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowUp', bubbles: true }))");
  await settle();
  assert.deepEqual((await node('xy')).inputs.value, [50, 51]);
  await p.eval("CK.C.play('s')");
  for (let k = 0; k < 40 && (await node('s')).inputs.value === 3; k++) await sleep(150);
  await p.eval("CK.C.stopPlay()");
  await settle();
  assert.notEqual((await node('s')).inputs.value, 3);
});

await check('basics: lists of different lengths are matched with one click', async () => {
  await fresh();
  await p.eval("CK.M.load({ name: 'Match', nodes: [{ id: 'a', type: 'series', inputs: { count: 5 } }, { id: 'b', type: 'series', inputs: { count: 3 } }, { id: 'c', type: 'add', inputs: { a: { from: 'a' }, b: { from: 'b' } } }] }, { keep: true }); CK.V.placeMissing(); CK.V.sync(); CK.M.commit()");
  await p.until("!!document.querySelector('.node[data-id=\"c\"] .fix')");
  await shot('unequal');
  await p.click(...(await p.at('.node[data-id="c"] .fix')));
  await settle(); await sleep(300);
  await shot('matched');
  assert.equal((await nodes()).filter((n) => n.type === 'match_lists').length, 1);
  assert.equal(await p.eval("CK.M.state('c').kind"), '');
});

await check('basics: several results are shown in SketchUp at once', async () => {
  await fresh();
  await p.eval("CK.M.load({ name: 'Show', nodes: [{ id: 'a', type: 'circle', inputs: {} }, { id: 'b', type: 'box', inputs: {} }, { id: 's', type: 'slider', inputs: {} }] }, { keep: true }); CK.V.placeMissing(); CK.V.sync(); CK.sent = []; const s0 = CK.H.send; CK.H.send = (m) => { CK.sent.push(m); s0(m); }");
  await settle();
  await p.eval("CK.C.show('all'); CK.C.show('numbers')");
  const last = () => p.eval("JSON.stringify(CK.sent.filter((m) => m.t === 'preview').pop())").then(JSON.parse);
  assert.deepEqual((await last()).nodes.sort(), ['a', 'b']);
  assert.equal((await last()).numbers, true);
  await p.eval("CK.C.showNone(); CK.C.show('follow'); CK.V.select(['b'])");
  assert.deepEqual((await last()).nodes, ['b']);
});

await check('basics: a table is dropped on the canvas and kept in the recipe', async () => {
  await fresh();
  await p.eval("CK.C.dropFile(new File(['Name;Width\\nA;400\\nB;1,5'], 'parts.csv', { type: 'text/csv' }), [0, 0])");
  await p.until('[...CK.S.nodes.values()].some((n) => n.type === "table_file" && n.inputs.name === "parts.csv")', 'the table');
  await settle();
  const n = (await nodes()).find((x) => x.type === 'table_file');
  assert.equal(n.inputs.data.rows.length, 3);
  await p.eval(`CK.V.select(['${n.id}']); CK.V.fit()`);
  await sleep(400);
  await shot('table');
  assert.equal(await p.eval(`CK.M.state('${n.id}').text`), '');
});

await check('basics: tags are chosen from a list', async () => {
  await fresh();
  await p.eval("CK.M.load({ name: 'Tag', nodes: [{ id: 't', type: 'tagged_geometry', inputs: {} }] }, { keep: true }); CK.V.placeMissing(); CK.V.sync(); CK.V.fit()");
  await settle(); await sleep(400);
  await p.click(...(await p.at('.node[data-id="t"] .pick')));
  await p.until("[...document.querySelectorAll('.menu button')].some((b) => b.textContent.includes('Posts'))");
  await shot('tags');
  await p.eval("[...document.querySelectorAll('.menu button')].find((b) => b.textContent.includes('Posts')).click()");
  await settle();
  assert.equal((await node('t')).inputs.tag, 'Posts');
});

await check('things in the model are picked with a button', async () => {
  await fresh();
  await p.eval("CK.M.load({ name: 'Pick', nodes: [{ id: 'src', type: 'model_geometry', inputs: {} }] }, { keep: true }); CK.V.placeMissing(); CK.V.sync(); CK.V.select(['src']); CK.sent = []; const s = CK.H.send; CK.H.send = (m) => { CK.sent.push(m); s(m); }; CK.V.fit && CK.V.fit()");
  await settle();
  await sleep(500); // the view may still be gliding
  await shot('pick');
  await p.click(...(await p.at('.node[data-id="src"] .pick')));
  assert.equal(await p.eval("CK.sent.filter((m) => m.t === 'pick').map((m) => m.node).join()"), 'src');
  assert.ok(await p.eval("[...document.querySelectorAll('button')].filter((b) => b.textContent === 'Use selection').length") >= 2, 'also in the details');
});

await check('picked things are listed, added and taken out', async () => {
  await fresh();
  await p.eval("CK.M.load({ name: 'Pick', nodes: [{ id: 'src', type: 'model_geometry', inputs: { link: { ids: [5, 6, 7], names: ['Chair', 'Line', 'Line'], text: '1 component, 2 lines', key: 'k' } } }] }, { keep: true }); CK.V.placeMissing(); CK.V.sync(); CK.V.select(['src']); CK.I.open(true); CK.sent = []; CK.H.send = (m) => { CK.sent.push(m); }");
  await settle();
  assert.equal(await p.eval("[...document.querySelectorAll('.picks .from .link')].map((b) => b.textContent).join()"), 'Chair,Line 1,Line 2');
  await shot('picked');
  await p.click(...(await p.at('.picks .from:nth-child(2) .btn')));
  await p.click(...(await p.at('.pickbar button:nth-child(2)')));
  await p.click(...(await p.at('.pickbar button:nth-child(3)')));
  await p.click(...(await p.at('.picks .from .link')));
  assert.equal(await p.eval("CK.sent.filter((m) => m.t.startsWith('pick')).map((m) => [m.t, m.mode, m.index].join(':')).join()"), 'pick:remove:1,pick:add:,pick:clear:,picked::0');
});

await check('three numbers can be typed in one box, and 1,5 is one and a half', async () => {
  await fresh();
  await p.eval("CK.M.load({ name: 'Typed', nodes: [{ id: 'w', type: 'wave', inputs: {}, pos: [80, 80] }] }, { keep: true }); CK.V.sync()");
  await settle();
  const put = async (port, text) => {
    await p.click(...(await p.at(`.node[data-id="w"] .port.in[data-port="${port}"] input`)));
    await p.key('a', { ctrl: true });
    await p.type(text);
    await p.key('Enter');
    await settle();
    const no = await p.eval(`document.querySelector('.node[data-id="w"] .port.in[data-port="${port}"] input').classList.contains('refused')`);
    await p.key('Escape');
    return [JSON.stringify(await p.eval(`CK.S.nodes.get('w').inputs.${port}`)), no];
  };
  for (const t of ['6000, 0, 0', '6000,0,0', '6000 0 0', '6000; 0; 0', '[6000, 0, 0]', '(6000 0 0)']) { await put('to', '7'); assert.deepEqual(await put('to', t), ['[6000,0,0]', false], t); }
  assert.deepEqual(await put('to', '0,5 -1,25 2'), ['[0.5,-1.25,2]', false]);
  assert.deepEqual(await put('to', '12/4'), ['[3,-1.25,2]', false]);
  for (const [t, v] of [['1,5', 1.5], ['1.5', 1.5], ['1,500', 1500], ['1 500', 1500], ['2*1,5', 3]]) assert.equal((await put('waves', t))[0], String(v), t);
  assert.deepEqual(await put('waves', 'many'), ['3', true]);
});

await check('a new surface from formula shows hills, unless its heights are wired', async () => {
  await fresh();
  const inputs = (wire) => p.eval(`(() => { const id = CK.C.place('surface_from_function', [80, 80], {}, undefined, ${wire}); const n = CK.S.nodes.get(typeof id === 'string' ? id : id?.id) || [...CK.S.nodes.values()].pop(); return n.inputs.formula || ''; })()`);
  assert.match(await inputs('undefined'), /sin\(u/);
  assert.equal(await inputs("{ side: 'in', port: 'heights' }"), '');
});

await check('ready-made formulas are chosen by picture and name their inputs', async () => {
  await fresh();
  await p.eval("CK.M.load({ name: 'Ready', nodes: [{ id: 'f', type: 'ready_formula', inputs: { a: 900 }, pos: [60, 60] }, { id: 'c', type: 'ready_curve', inputs: {}, pos: [60, 330] }, { id: 's', type: 'ready_surface', inputs: { shape: 'cooling tower' }, pos: [420, 60] }, { id: 'b', type: 'box', inputs: {}, pos: [420, 400] }, { id: 'r', type: 'ready_reshape', inputs: { geometry: { from: 'b' } }, pos: [700, 330] }, { id: 'w', type: 'number_wave', inputs: {}, pos: [1000, 60] }] }, { keep: true }); CK.V.sync(); CK.V.fit(null, true)");
  await settle();
  const names = (id) => p.eval(`[...document.querySelectorAll('.node[data-id="${id}"] .port.in .pname')].map((x) => x.textContent).join()`);
  assert.equal(await names('f'), 'Width,Height');
  await shot('ready_nodes');
  await p.click(...(await p.at('.node[data-id="f"] .gal')));
  await p.until("!!document.querySelector('.gallery .gal-card')");
  await shot('ready_formulas');
  await p.eval("(() => { const f = document.querySelector('.gallery input'); f.value = 'stairs'; f.dispatchEvent(new Event('input')); })()");
  assert.ok(await p.eval("document.querySelectorAll('.gallery .gal-card').length") < 8);
  await p.click(...(await p.at('.gal-card[data-value="number of steps"]')));
  await settle();
  const f = await node('f');
  assert.equal(f.inputs.formula, 'number of steps');
  assert.equal(f.inputs.a, undefined, 'a number typed for another formula is forgotten');
  assert.notEqual(await names('f'), 'Width,Height');
  await p.click(...(await p.at('.node[data-id="s"] .gal')));
  await p.until("!!document.querySelector('.gallery .gal-card')");
  await sleep(150);
  await shot('ready_surfaces');
  await p.key('Escape');
  assert.equal(await p.eval("!!document.querySelector('.gallery')"), false);
  await p.eval("CK.V.select(['r'])");
  await settle();
  await shot('ready_details');
});

await check('a click on an input offers nodes that fit', async () => {
  await fresh();
  await p.eval("CK.M.load({ name: 'Fit', nodes: [{ id: 'c', type: 'circle', inputs: {}, pos: [60, 200] }, { id: 's', type: 'slider', inputs: { value: 7 }, pos: [60, 400] }, { id: 'e', type: 'extrude', inputs: {}, pos: [600, 200] }] }, { keep: true }); CK.V.sync(); CK.V.fit()");
  await settle();
  await sleep(500);
  const row = '.node[data-id="e"] .port.in[data-port="' + (await p.eval("CK.S.specs.get('extrude').inputs[0].name")) + '"]';
  await p.click(...(await p.at(row + ' .dot')));
  await p.until("!!document.querySelector('.palette .hit')");
  await shot('suggest');
  assert.match(await p.eval("document.querySelector('.palette .hit b').textContent"), /^Circle: /);
  assert.ok(await p.eval("[...document.querySelectorAll('.palette .part')].map((x) => x.textContent).join() === 'Already in this recipe,New node'"));
  await p.key('Enter');
  await settle();
  assert.match(JSON.stringify((await node('e')).inputs), /"from":"c\./);
  // The name works too, and a new control lands beside the input without covering anything.
  await p.click(...(await p.at('.node[data-id="c"] .port.in[data-port="radius"] .pname')));
  await p.until("!!document.querySelector('.palette .hit')");
  assert.match(await p.eval("document.querySelector('.palette .hit b').textContent"), /^Slider at/);
  assert.ok(await p.eval("[...document.querySelectorAll('.palette .hit b')].some((b) => /^Number slider: /.test(b.textContent))"), 'the slider that is there');
  await p.key('Enter');
  await settle();
  assert.match(JSON.stringify((await node('c')).inputs.radius), /"from":"slider_1\./);
  assert.equal(await p.eval("(() => { const b = [...CK.V.nodes.values()].map((v) => [...v.n.pos, v.w, v.h]); return b.some((a, i) => b.some((c, j) => i < j && a[0] < c[0] + c[2] && c[0] < a[0] + a[2] && a[1] < c[1] + c[3] && c[1] < a[1] + a[3])); })()"), false);
  // A click on a wired input leaves its wire alone.
  await p.click(...(await p.at(row + ' .dot')));
  await p.until("!!document.querySelector('.palette')");
  await p.key('Escape');
  await settle();
  assert.match(JSON.stringify((await node('e')).inputs), /"from":"c\./);
});

await check('add nodes from the palette', async () => {
  await fresh();
  await p.move(420, 300);
  await p.eval('CK.V.stage.focus()');
  await p.type('12');
  await p.until("!!document.querySelector('.palette .hit')");
  assert.match(await p.eval("document.querySelector('.palette .hit b').textContent"), /Slider at 12/);
  await p.key('Enter');
  await settle();
  assert.deepEqual((await node('slider_1')).inputs, { value: 12, min: 0, max: 20, step: 1 });
  await p.double(700, 300);
  await p.type('seri');
  await shot('palette');
  assert.equal(await p.eval("document.querySelector('.palette .hit b').textContent"), 'Series');
  await p.key('Enter');
  await settle();
  assert.ok(await node('series_1'));
  await p.move(700, 560);
  await p.key('Tab');
  await p.type('x*2+a');
  assert.match(await p.eval("document.querySelector('.palette .hit b').textContent"), /^Formula: x\*2\+a/);
  await p.key('Enter');
  await settle();
  assert.equal((await node('formula_1')).inputs.formula, 'x*2+a');
  assert.equal(await p.eval("document.querySelectorAll('.node[data-id=formula_1] .ins .port').length"), 3, 'shows only the letters in use');
});

await check('typed ranges and names make sliders', async () => {
  await p.move(300, 700);
  await p.type('5..25');
  await p.key('Enter');
  await settle();
  assert.deepEqual((await node('slider_2')).inputs, { value: 15, min: 5, max: 25, step: 1 });
  await p.move(300, 800);
  await p.type('height = 2400');
  await p.key('Enter');
  await settle();
  const n = await node('slider_3');
  assert.equal(n.label, 'Height');
  assert.deepEqual(n.inputs, { value: 2400, min: 0, max: 5000, step: 10 });
  await p.key('Delete');
  await p.click(...empty);
  await settle();
  assert.equal(await node('slider_3'), undefined);
});

await check('connect two nodes and see a list', async () => {
  await p.drag(await dot('slider_1', 'value', 'out'), await dot('series_1', 'count', 'in'));
  await settle();
  assert.deepEqual((await node('series_1')).inputs.count, { from: 'slider_1.value' });
  assert.equal(await p.eval("document.querySelector('.node[data-id=series_1] .badge').textContent"), '12');
  await p.drag(await dot('series_1', 'values', 'out'), await dot('formula_1', 'x', 'in'));
  await settle();
  assert.equal(await p.eval("document.querySelectorAll('.wire.d1').length"), 1, 'the list is a double line');
});

await check('refuse a wire that does not fit, or makes a loop', async () => {
  const before = JSON.stringify(await nodes());
  await p.drag(await dot('formula_1', 'result', 'out'), await dot('series_1', 'start', 'in'), { hold: true });
  await sleep(40);
  assert.match(await p.eval("document.querySelector('#hint').textContent"), /loop/);
  assert.equal(await p.eval("!!document.querySelector('.draw.refused')"), true);
  await shot('refused');
  await p.up();
  await settle();
  assert.equal(JSON.stringify(await nodes()), before);
  assert.equal(await p.eval("document.querySelectorAll('#over .draw').length"), 0);
});

await check('drop a wire on empty canvas to add a node that fits', async () => {
  await p.drag(await dot('formula_1', 'result', 'out'), [1050, 640]);
  await p.until("!!document.querySelector('.palette')");
  await p.type('sum');
  await shot('palette_wire');
  await p.key('Enter');
  await settle();
  assert.deepEqual((await node('sum_1')).inputs.values, { from: 'formula_1.result' });
  await p.drag(await dot('formula_1', 'a', 'in'), [430, 640]);
  await p.until("!!document.querySelector('.palette')");
  await p.key('Enter');
  await settle();
  const from = (await node('formula_1')).inputs.a.from;
  assert.match(from, /^slider_/);
  assert.equal((await node(from.split('.')[0])).label, 'A');
});

await check('drag a slider: live results, one message at a time, one undo step', async () => {
  await p.eval('CK.H.log.length = 0');
  const r = JSON.parse(await p.eval("JSON.stringify(document.querySelector('.node[data-id=slider_1] .slider').getBoundingClientRect())"));
  const y = r.y + r.height / 2;
  await p.drag([r.x + r.width * 0.6, y], [r.x + r.width * 0.25, y], { steps: 30 });
  await settle();
  assert.equal((await node('slider_1')).inputs.value, 5);
  const log = JSON.parse(await p.eval("JSON.stringify(CK.H.log.filter((m) => m.t === 'set' || m.t === 'graph'))"));
  assert.ok(log.length > 1 && log.every((m) => m.t === 'set'));
  assert.equal(log[0].final, false);
  assert.deepEqual([log.at(-1).final, log.at(-1).value], [true, 5]);
  assert.equal(await p.eval("document.querySelector('.node[data-id=series_1] .badge').textContent"), '5');
  await p.key('z', { ctrl: true });
  await settle();
  assert.equal((await node('slider_1')).inputs.value, 12);
  assert.equal(await p.eval("document.querySelector('.node[data-id=series_1] .badge').textContent"), '12');
  await p.key('y', { ctrl: true });
  await settle();
  assert.equal((await node('slider_1')).inputs.value, 5);
});

await check('scrub, type and calculate in a number field', async () => {
  const f = await p.at('.node[data-id=series_1] .port[data-port=step] .num');
  await p.drag(f, [f[0] + 30, f[1]]);
  await settle();
  const v = (await node('series_1')).inputs.step;
  assert.ok(v > 1, 'scrubbing changed it to ' + v);
  await p.click(...f);
  await p.key('a', { ctrl: true });
  await p.type('1200/8');
  await p.key('Enter');
  await settle();
  assert.equal((await node('series_1')).inputs.step, 150);
  await p.key('Escape');
});

await check('move nodes together, and undo in one step', async () => {
  await p.click(...empty);
  await p.key('a', { ctrl: true });
  const before = await nodes(), t = await p.at('.node[data-id=series_1] .title');
  await p.hold({ ctrl: true }); // no snapping
  await p.eval("CK.V.select([...CK.S.nodes.keys()])");
  p.hold();
  await p.drag(t, [t[0] + 60, t[1] - 40]);
  await settle();
  const after = await nodes(), d = after.map((n, i) => [n.pos[0] - before[i].pos[0], n.pos[1] - before[i].pos[1]].join());
  assert.equal(new Set(d).size, 1, 'all moved by the same amount');
  assert.notEqual(d[0], '0,0');
  await p.key('z', { ctrl: true });
  await settle();
  assert.deepEqual((await nodes()).map((n) => n.pos), before.map((n) => n.pos));
});

await check('box select, copy, paste, duplicate, delete', async () => {
  await p.click(...empty);
  const n0 = (await nodes()).length;
  const b = JSON.parse(await p.eval("JSON.stringify(['series_1','formula_1'].map((id) => document.querySelector(`.node[data-id=${id}]`).getBoundingClientRect()))"));
  p.hold({ shift: true });
  await p.drag([b[1].x + b[1].width + 25, b[1].y + b[1].height + 12], [b[1].x + 10, b[1].y + 10], { steps: 5 });
  p.hold();
  assert.deepEqual(JSON.parse(await p.eval('JSON.stringify([...CK.S.sel])')), ['formula_1']);
  await p.eval("CK.V.select(['series_1','formula_1'])");
  await p.clip('copy');
  await p.move(600, 760);
  await p.clip('paste');
  await settle();
  assert.equal((await nodes()).length, n0 + 2);
  assert.deepEqual((await node('formula_2')).inputs.x, { from: 'series_2.values' }, 'wires inside the copy follow the copy');
  assert.deepEqual((await node('series_2')).inputs.count, { from: 'slider_1.value' }, 'wires from outside stay');
  await p.key('d', { ctrl: true });
  await settle();
  assert.equal((await nodes()).length, n0 + 4);
  await p.key('Delete');
  await settle();
  assert.equal((await nodes()).length, n0 + 2);
});

await check('move a wire end, add with shift, remove with alt', async () => {
  await fresh('numbers');
  await p.eval("CK.V.fit(null, true)");
  await p.drag(await dot('wide', 'a', 'in'), await dot('swell', 'low', 'in'));
  await settle();
  assert.equal((await node('wide')).inputs.a, undefined);
  assert.deepEqual((await node('swell')).inputs.low, { from: 'height.value' });
  p.hold({ shift: true });
  await p.drag(await dot('swell', 'y', 'out'), await dot('total', 'values', 'in'));
  p.hold();
  await settle();
  assert.deepEqual((await node('total')).inputs.values, { from: ['wide.result', 'swell.y'] });
  const w = await p.eval("(() => { const h = document.querySelector('.wire[data-wire^=\"height.value>swell\"] .hit'), q = h.getPointAtLength(h.getTotalLength() / 2), m = h.getScreenCTM(); return [q.x * m.a + m.e, q.y * m.d + m.f]; })()");
  p.hold({ alt: true });
  await p.click(...w);
  p.hold();
  await settle();
  assert.equal((await node('swell')).inputs.low, undefined);
});

await check('group, rename, move the group', async () => {
  await p.eval("CK.V.select(['style','rail','wood'])");
  await p.eval('CK.V.stage.focus()');
  await p.key('g', { ctrl: true });
  await p.type('Finish');
  await p.key('Enter');
  await settle();
  const g = JSON.parse(await p.eval('JSON.stringify(CK.M.data().groups)')).at(-1);
  assert.equal(g.title, 'Finish');
  assert.deepEqual(g.nodes, ['style', 'rail', 'wood']);
  assert.match(g.color, /^#[0-9a-f]{6}$/);
  const before = (await node('rail')).pos, h = await p.at('.group:last-child .gtitle');
  await p.drag(h, [h[0] + 50, h[1] + 30]);
  await settle();
  assert.notDeepEqual((await node('rail')).pos, before);
  await shot('group');
});

await check('collapse a group, move it, open it again', async () => {
  const data = () => p.eval('JSON.stringify(CK.M.data())').then(JSON.parse);
  const plain = (g) => JSON.stringify(g.nodes.map(({ pos, ...n }) => n));
  const before = await data(), box = '.group:last-child', wires = await p.eval("document.querySelectorAll('#wires > g').length");
  await p.click(...(await p.at(box + ' .fold')));
  await settle();
  const shut = await data();
  assert.equal(shut.groups.at(-1).collapsed, true);
  assert.deepEqual(shut.nodes, before.nodes, 'the recipe itself is the same');
  assert.equal(await p.eval("document.querySelectorAll('.node[data-id=style], .node[data-id=rail], .node[data-id=wood]').length"), 0);
  assert.match(await p.eval(`document.querySelector('${box} small').textContent`), /^3 nodes/);
  assert.ok(await p.eval("document.querySelectorAll('#wires > g').length") <= wires);
  // every wire that is drawn ends on something that is on the page
  assert.ok(await p.eval("[...CK.V.wires.values()].every((x) => x.w.lost || (x.d && !x.d.includes('NaN')))"));
  await shot('group_shut');
  const h = await p.at(box + ' .gtitle');
  await p.drag(h, [h[0] + 40, h[1] + 24]);
  await settle();
  const moved = await data(), by = (id) => { const a = before.nodes.find((n) => n.id === id).pos, b = moved.nodes.find((n) => n.id === id).pos; return [b[0] - a[0], b[1] - a[1]]; };
  assert.notDeepEqual(by('rail'), [0, 0]);
  assert.deepEqual(by('rail'), by('style'));
  assert.equal(plain(moved), plain(before));
  await p.eval("CK.V.reveal('rail')"); // going to a hidden node opens its group
  await settle(); await sleep(300);
  const open = await data();
  assert.equal(open.groups.at(-1).collapsed, undefined);
  assert.ok(await p.eval("!!document.querySelector('.node[data-id=rail] .port')"));
  assert.deepEqual(open.nodes, moved.nodes);
  await p.key('z', { ctrl: true }); await p.key('z', { ctrl: true }); await p.key('z', { ctrl: true });
  await settle();
  assert.deepEqual(await data(), before);
});

await check('every group collapsed: an overview that is saved, and the old places come back', async () => {
  const kept = await p.eval('JSON.stringify(CK.M.data())');
  await p.eval("CK.M.load({ name: 'Three', nodes: ['a','b','c','d','e','f'].map((id, i) => ({ id, type: i ? 'formula' : 'slider', pos: [i * 3000, i * 900], inputs: i ? { formula: 'x + 1', x: { from: 'abcdef'[i - 1] + (i > 1 ? '.result' : '.value') } } : { value: 3 } })), groups: [['One','a','b'],['Two','c','d'],['Three','e','f']].map(([title, ...nodes]) => ({ title, nodes })) }, { keep: true }); CK.V.sync(); CK.M.rebase()");
  const pos = () => p.eval('JSON.stringify(CK.M.data().nodes)');
  const was = await pos();
  await p.eval('CK.V.fold(CK.S.groups, true)');
  await settle(); await sleep(300);
  assert.equal(await p.eval("document.querySelectorAll('.node').length"), 0);
  assert.equal(await p.eval("document.querySelectorAll('.group.shut').length"), 3);
  assert.equal(await p.eval("document.querySelectorAll('#wires > g').length"), 2);
  assert.equal(await pos(), was);
  const at = JSON.parse(await p.eval('JSON.stringify(CK.S.groups.map((g) => g.at))'));
  assert.ok(Math.max(...at.map((q) => q[0])) < 1200, 'the boxes are close together');
  await shot('groups_overview');
  await p.eval('CK.M.load(JSON.parse(JSON.stringify(CK.M.data())), { keep: true }); CK.V.sync()'); // saved and opened again
  assert.equal(await p.eval("document.querySelectorAll('.group.shut').length"), 3);
  assert.deepEqual(JSON.parse(await p.eval('JSON.stringify(CK.S.groups.map((g) => g.at))')), at);
  await p.eval('CK.V.fold([CK.S.groups[1]], false)');
  assert.equal(await p.eval("document.querySelectorAll('.node').length"), 2);
  await p.eval('CK.V.fold(CK.S.groups, false)');
  assert.equal(await pos(), was);
  assert.equal(await p.eval("CK.M.data().groups.some((g) => g.collapsed)"), false);
  await p.eval(`CK.M.load(${kept}, { keep: true }); CK.V.sync(); CK.M.rebase(); CK.V.fit(null, true)`);
  await settle();
});

await check('edit the drawn curve', async () => {
  const c = JSON.parse(await p.eval("JSON.stringify(document.querySelector('.node[data-id=swell] .curve').getBoundingClientRect())"));
  const n = (await node('swell')).inputs.points.length;
  await p.drag([c.x + c.width * 0.85, c.y + c.height * 0.5], [c.x + c.width * 0.85, c.y + c.height * 0.2]);
  await settle();
  assert.equal((await node('swell')).inputs.points.length, n + 1);
  await sleep(500);
  await p.double(c.x + c.width * 0.85, c.y + c.height * 0.2);
  await settle();
  assert.equal((await node('swell')).inputs.points.length, n);
});

await check('publish from the inspector, and read the values', async () => {
  await p.click(...(await p.at('.node[data-id=style] .title')));
  await p.click(...(await p.at('#inspector .switch-row .switch')));
  await settle();
  assert.equal((await node('style')).publish, true);
  await p.eval("CK.V.select(['along'])");
  await p.until("document.querySelectorAll('#inspector .viewer li').length > 10");
  await shot('inspector');
});

await check('values and graphs pushed by the host', async () => {
  await p.eval("CricketUI.receive({t:'values', values:{height: 3100}, origin:'info'})");
  assert.equal((await node('height')).inputs.value, 3100);
  assert.equal(await p.eval("document.querySelector('.node[data-id=height] .num').value"), '3100');
  const at = (await node('along')).pos;
  await p.eval("(() => { const g = CK.M.data(); g.nodes.forEach((n) => delete n.pos); g.nodes.push({id:'extra', type:'sum', label:'From Claude', inputs:{values:'@wide'}}); CricketUI.receive({t:'graph', graph:g, ref:CK.S.ref, rev:999, origin:'mcp'}); })()");
  assert.deepEqual((await node('along')).pos, at, 'nodes stay where they were');
  assert.deepEqual((await node('extra')).inputs.values, { from: 'wide.result' });
  assert.ok((await node('extra')).pos);
  await p.eval("CricketUI.receive({t:'result', rev:5, ok:false, ms:1, nodes:{along:{ms:0,error:'old news'}}, parts:[], stats:{}})");
  assert.equal(await p.eval("document.querySelector('.node[data-id=along]').classList.contains('err')"), false, 'an old result is ignored');
});

await check('problems are readable on the node', async () => {
  await fresh('trouble');
  const text = (id) => p.eval(`(() => { const n = document.querySelector('.node[data-id=${id}]'); return [n.className, n.querySelector('.msg').textContent].join('|'); })()`);
  assert.match(await text('sum'), /err.*different lengths/);
  assert.match(await text('later'), /wait.*Waiting for Mixed up/);
  assert.match(await text('drawn'), /warn.*No guide point/);
  assert.match(await text('new'), /broken.*from_the_future/);
  assert.match(await p.eval("document.querySelector('.status').textContent"), /4 nodes have a problem/);
  assert.equal(await p.eval("document.querySelectorAll('.wire.lost').length"), 1);
  await shot('trouble');
});

await check('keyboard only: go to a node, edit it, open help', async () => {
  await fresh('numbers');
  await p.eval('CK.V.stage.focus()');
  await p.key('ArrowRight');
  assert.equal(await p.eval('CK.S.sel.size'), 1);
  await p.eval("CK.V.select(['count'])");
  await p.key('Enter');
  await p.type('9');
  await p.key('Enter');
  await settle();
  assert.equal((await node('count')).inputs.value, 9);
  await p.key('Escape');
  await p.key('Escape');
  await p.key('?');
  assert.ok(await p.eval("!!document.querySelector('.help')"));
  await shot('help');
  await p.key('Escape');
  assert.equal(await p.eval("!!document.querySelector('.help')"), false);
});

await check('first steps and the form for a problem are one click away', async () => {
  const opens = async (want) => { await p.until(`[...document.querySelectorAll('.toast')].some((t) => t.textContent.includes('${want}'))`, want); };
  await p.go('?theme=light');
  await p.eval("[...document.querySelectorAll('.start-do button')].find((b) => b.textContent === 'First steps').click()");
  await opens('docs/FIRST_STEPS.md');
  await fresh('numbers');
  await p.eval('CK.V.stage.focus()');
  await p.key('?');
  assert.deepEqual(await p.eval("JSON.stringify([...document.querySelectorAll('.help-go button')].map((b) => b.textContent))").then(JSON.parse), ['First steps', 'Report a problem']);
  await p.eval("document.querySelectorAll('.help-go button')[1].click()");
  await opens('issues/new?template=problem.yml');
});

await check('conditions: the canvas decides the same as SketchUp', async () => {
  const all = JSON.parse(readFileSync(new URL('./fixtures/conditions.json', import.meta.url), 'utf8'));
  await fresh();
  for (const c of all.cases) {
    const nodes = structuredClone([...all.nodes, ...(c.extra || [])]);
    nodes.forEach((n) => { if (n.id in c.when) n.show_when = c.when[n.id]; if (n.id in c.values) n.inputs.value = c.values[n.id]; });
    const r = JSON.parse(await p.eval(`(() => { CK.M.load({ name: 'T', nodes: ${JSON.stringify(nodes)} }, { keep: true }); return JSON.stringify({ hidden: [...CK.S.nodes.values()].filter(CK.M.hidden).map((n) => n.id).sort(), text: CK.M.ruleText(CK.S.nodes.get('x')) }); })()`));
    assert.deepEqual(r.hidden, c.hidden.slice().sort(), c.name);
    if (c.text != null) assert.equal(r.text, c.text, c.name);
  }
});

await check('conditions: show a control only when another one is on', async () => {
  await fresh();
  const load = "CK.M.load({ name: 'When', nodes: [{ id: 'roof', type: 'toggle', label: 'Roof', publish: true, inputs: {} }, { id: 'kind', type: 'choice', label: 'Facade', publish: true, inputs: { options: ['Glass', 'Fins', 'None'], value: 'Glass' } }, { id: 'cover', type: 'slider', label: 'Roof cover', publish: true, inputs: { value: 40 } }, { id: 'plain', type: 'slider', inputs: {} }, { id: 'save', type: 'export', inputs: {} }] }, { keep: true }); CK.V.placeMissing(); CK.V.sync(); CK.V.fit()";
  const still = async (id) => { let a, b = await p.at(`.node[data-id="${id}"] .title`); do { a = b; await sleep(120); b = await p.at(`.node[data-id="${id}"] .title`); } while (String(a) !== String(b)); return b; };
  const menu = async (id) => { await p.eval('CK.closePop()'); await p.click(...(await still(id)), 'right'); await sleep(100); };
  const entry = "[...document.querySelectorAll('.menu button')].find((b) => b.textContent.includes('Show only when'))";
  await p.eval(load);
  await settle(); await sleep(400);
  await menu('plain');
  assert.equal(await p.eval(`!!${entry}`), false, 'not for a control that is not in Entity Info');
  await menu('cover');
  await p.eval(`${entry}.click()`);
  await sleep(100);
  await shot('when');
  assert.deepEqual(await p.eval("JSON.stringify([...document.querySelector('.when-pop select').options].map((o) => o.textContent))").then(JSON.parse), ['Roof', 'Facade', 'Number slider (not in Entity Info)']);
  await p.eval("document.querySelector('.when-do button').click()");
  await settle();
  assert.deepEqual((await node('cover')).show_when, { node: 'roof', is: true });
  assert.equal(await p.eval("JSON.stringify(CK.H.log.filter((m) => m.t === 'graph').pop().cosmetic)"), 'true', 'nothing is worked out again');
  const flag = () => p.eval("document.querySelector('.node[data-id=\"cover\"] .flag.when').className + '|' + document.querySelector('.node[data-id=\"cover\"] .flag.when').dataset.tip");
  assert.equal(await flag(), "flag when|In SketchUp's Entity Info only when Roof is on");
  await p.eval("document.querySelector('.node[data-id=\"roof\"] .switch').click()");
  await settle();
  assert.match(await flag(), /^flag when away\|.*Not shown now$/);
  assert.equal((await node('cover')).inputs.value, 40, 'it keeps its value');
  await p.eval("CK.I.open(true); CK.V.select(['cover'])");
  await sleep(300);
  await shot('when-hidden');
  assert.match(await p.eval("document.querySelector('.when-row').textContent"), /Only when Roof is on.*Not shown now/);
  // The same switch flipped in SketchUp's Entity Info: the canvas hears of it and the mark and the panel follow.
  await p.eval("CK.H.receive({ t: 'values', values: { roof: true, cover: 40 }, origin: 'controls' })");
  await sleep(150);
  assert.match(await flag(), /^flag when\|.*Roof is on$/);
  assert.match(await p.eval("document.querySelector('.when-row').textContent"), /Shown now/);
  await p.eval('CK.V.select([])');
  await sleep(100);
  const line = () => p.eval("[...document.querySelectorAll('#inspector .plain li')].map((l) => l.textContent).find((t) => t.startsWith('Roof cover'))");
  assert.equal(await line(), 'Roof coveronly when Roof is on');
  await p.eval("CK.H.receive({ t: 'values', values: { roof: false }, origin: 'controls' })");
  await sleep(150);
  assert.equal(await line(), 'Roof coveronly when Roof is on, not shown now');
  // Several choices, for a button.
  await menu('save');
  await p.eval(`${entry}.click()`);
  await p.eval("(() => { const s = document.querySelector('.when-pop select'); s.value = 'kind'; s.dispatchEvent(new Event('change')); })()");
  await p.eval("document.querySelectorAll('.when-list input')[1].click()");
  await shot('when-choice');
  await p.eval("document.querySelector('.when-do button').click()");
  await settle();
  assert.deepEqual((await node('save')).show_when, { node: 'kind', is: ['Glass', 'Fins'] });
  // A copy of both looks at the copy of the switch; a copy of one still looks at the same switch.
  const copied = JSON.parse(await p.eval("(() => { const r = CK.M.paste(CK.M.copy(['roof', 'cover']), null, [30, 30]); return JSON.stringify(r.ids.map((id) => CK.S.nodes.get(id))); })()"));
  assert.equal(copied.find((n) => n.type === 'slider').show_when.node, copied.find((n) => n.type === 'toggle').id);
  assert.equal(JSON.parse(await p.eval("JSON.stringify(CK.S.nodes.get(CK.M.paste(CK.M.copy(['cover']), null, [60, 60]).ids[0]).show_when)")).node, 'roof');
  // Without the switch it is always shown again, and undo brings the condition back.
  await p.eval(load);
  await p.eval("CK.S.nodes.get('cover').show_when = { node: 'roof', is: true }; CK.M.commit(); CK.V.select(['roof']); CK.C.remove()");
  await settle();
  assert.equal((await node('cover')).show_when, undefined);
  await p.eval('CK.C.undo()');
  await settle();
  assert.deepEqual((await node('cover')).show_when, { node: 'roof', is: true });
  await p.eval("CK.C.always('cover')");
  await settle();
  assert.equal((await node('cover')).show_when, undefined);
});

await check('a slider shows its unit beside the value', async () => {
  await fresh();
  await p.eval("CK.M.load({ name: 'Units', nodes: [{ id: 'turn', type: 'slider', inputs: { value: 30, min: 0, max: 90, unit: 'deg' } }, { id: 'long', type: 'slider', inputs: { value: 600, min: 100, max: 900, unit: 'mm' } }] }, { keep: true }); CK.V.sync()");
  await settle(); await sleep(200);
  assert.deepEqual(await p.eval("[...document.querySelectorAll('.unit')].map((e) => e.textContent).sort()"), ['mm', '°']);
});

await check('a slider has a handle in the model only when it is switched on', async () => {
  await fresh();
  await p.eval("CK.M.load({ name: 'Handles', nodes: [{ id: 'wide', type: 'slider', label: 'Wide', publish: true, inputs: { value: 600, min: 100, max: 900, step: 10, unit: 'mm' } }, { id: 'on', type: 'toggle', inputs: {} }] }, { keep: true }); CK.I.open(true); CK.V.select(['on'])");
  await settle(); await sleep(200);
  const row = () => p.eval("[...document.querySelectorAll('.handle-row, .handle-place')].map((e) => e.textContent).join('|')");
  assert.equal(await row(), '', 'only for a slider');
  await p.eval("CK.V.select(['wide'])");
  await sleep(200);
  assert.equal(await row(), 'Handle in the modelDrag it in SketchUp itself');
  assert.equal(await p.eval("CK.M.data().nodes.find((n) => n.id === 'wide').handle"), undefined);
  await p.eval("document.querySelector('.handle-row .switch').click()");
  await settle(); await sleep(200);
  assert.equal(await p.eval("CK.M.data().nodes.find((n) => n.id === 'wide').handle"), true, 'it goes to SketchUp');
  assert.equal(await p.eval("JSON.stringify(CK.H.log.filter((m) => m.t === 'graph').pop().cosmetic)"), 'true', 'nothing is worked out again');
  assert.equal(await row(), 'Handle in the modelCricket finds the place|Choose the point yourself');
  await shot('handle');
  await p.eval("document.querySelector('.handle-place button').click()");
  assert.deepEqual(JSON.parse(await p.eval("JSON.stringify([CK.H.log.filter((m) => m.t === 'place_handle').pop(), CK.S.ref])")).flatMap((m) => (m.t ? [m.t, m.node, m.ref] : [m])).slice(0, 2), ['place_handle', 'wide']);
  assert.equal(await p.eval("CK.H.log.filter((m) => m.t === 'place_handle').pop().ref === CK.S.ref"), true);
  // SketchUp answers with the recipe that has the point.
  await p.eval("(() => { const g = CK.M.data(); g.nodes.find((n) => n.id === 'wide').handle = { part: 'Box', piece: 0, kind: 'corner', low: [0, 0, 0], high: [1, 1, 1], at: [0, 0, 0] }; CK.H.receive({ t: 'exposed', graph: g, ids: ['wide'], text: 'Wide has its handle there now' }); })()");
  await settle(); await sleep(200);
  assert.equal(await row(), 'Handle in the modelOn the point you chose|Choose another pointLet Cricket find it');
  // Somebody drags it, and types more than its largest value.
  await p.eval("CK.H.receive({ t: 'dragged', node: 'wide', inputs: { value: 1200, min: 100, max: 1200 } })");
  await sleep(150);
  assert.equal(await p.eval("(({ value, min, max }) => [value, min, max].join(' '))(CK.S.nodes.get('wide').inputs)"), '1200 100 1200');
  // The menu takes it away, and undo brings it back.
  await p.eval('CK.closePop()'); await p.click(...(await p.at('.node[data-id="wide"] .title')), 'right'); await sleep(120);
  await p.eval("[...document.querySelectorAll('.menu button')].find((b) => b.textContent.includes('No handle in the model')).click()");
  await settle();
  assert.equal(await p.eval("CK.M.data().nodes.find((n) => n.id === 'wide').handle"), undefined);
  await p.eval('CK.C.undo()');
  await settle();
  assert.equal(await p.eval("typeof CK.M.data().nodes.find((n) => n.id === 'wide').handle"), 'object');
  await p.eval('CK.closePop()');
});
await check('a slider can be a box to type in, in Entity Info', async () => {
  await fresh();
  await p.eval("CK.M.load({ name: 'Box', nodes: [{ id: 'board', type: 'slider', label: 'Board', publish: true, inputs: { value: 18, min: 9, max: 30, step: 1, unit: 'mm' } }, { id: 'plain', type: 'slider', inputs: {} }] }, { keep: true }); CK.I.open(true); CK.V.select(['plain'])");
  await settle(); await sleep(200);
  const row = () => p.eval("(document.querySelector('.as-box') || {}).textContent || ''");
  assert.equal(await row(), '', 'not for a slider that is not in Entity Info');
  await p.eval("CK.V.select(['board'])");
  await sleep(200);
  assert.equal(await row(), 'As a number boxType the exact value there instead of sliding');
  await p.eval("document.querySelector('.as-box .switch').click()");
  await settle();
  assert.equal((await node('board')).number_box, true);
  assert.equal(await p.eval("JSON.stringify(CK.H.log.filter((m) => m.t === 'graph').pop().cosmetic)"), 'true', 'nothing is worked out again');
  assert.equal(await p.eval("CK.M.data().nodes.find((n) => n.id === 'board').number_box"), true, 'it goes to SketchUp');
  await sleep(200);
  await shot('number-box');
  // A length typed there goes past the maximum, which goes along. A smaller one leaves it.
  const top = () => p.eval("CK.S.nodes.get('board').inputs.max + '|' + [...document.querySelectorAll('.node[data-id=\"board\"] input')].map((i) => i.value).join(' ')");
  await p.eval("CK.H.receive({ t: 'values', values: { board: 36.5 }, origin: 'controls' })");
  await sleep(150);
  assert.match(await top(), /^37\|.*36\.5.*37/);
  await p.eval("CK.H.receive({ t: 'values', values: { board: 18, plain: 5000 }, origin: 'controls' })");
  await sleep(150);
  assert.match(await top(), /^37\|/);
  assert.equal((await node('plain')).inputs.max, undefined, 'not for a slider');
  // The menu switches back, and undo brings it back.
  const menu = async () => { await p.eval('CK.closePop()'); await p.click(...(await p.at('.node[data-id="board"] .title')), 'right'); await sleep(120); };
  const entry = (t) => `[...document.querySelectorAll('.menu button')].find((b) => b.textContent.includes('${t}'))`;
  await menu();
  await p.eval(`${entry('Slider in Entity Info')}.click()`);
  await settle();
  assert.equal((await node('board')).number_box, undefined);
  await p.eval('CK.C.undo()');
  await settle();
  assert.equal((await node('board')).number_box, true);
  // Steps too fine for SketchUp's box: it says so, and the menu does not offer it.
  await p.eval("CK.C.numberBox(['board']); CK.V.editMany('board', { step: 0.001 })");
  await settle(); await sleep(200);
  assert.match(await row(), /two decimals.*stays a slider/);
  await menu();
  assert.equal(await p.eval(`${entry('Number box in Entity Info')}.disabled`), true);
  await p.eval('CK.closePop()');
});

await check('a small window still works', async () => {
  await p.size(700, 450);
  await fresh('numbers');
  await sleep(200);
  assert.ok(await p.eval("document.querySelector('#bar').scrollWidth <= innerWidth"), 'the top bar fits');
  await shot('small');
  await p.size(1440, 900);
});

await check('works as a local file inside SketchUp', async () => {
  // A stand-in for HtmlDialog#set_file: the page is file://, and messages go through window.sketchup.cricket.
  const { identifier } = await p.cdp('Page.addScriptToEvaluateOnNewDocument', { source: "if (location.protocol === 'file:') { window.OUT = []; window.sketchup = { cricket: (s) => window.OUT.push(s) }; }" });
  await p.cdp('Page.navigate', { url: new URL('../cricket/ui/editor.html', import.meta.url).href });
  await p.until('!!window.CricketUI', 'the page to load');
  let stop = false;
  const relay = (async () => { while (!stop) { for (const m of JSON.parse(await p.eval('JSON.stringify(window.OUT.splice(0))'))) { const r = await (await fetch(p.base + 'rpc', { method: 'POST', body: m })).json(); await p.eval(`${JSON.stringify(r)}.forEach((m) => CricketUI.receive(m))`); } await sleep(20); } })();
  try {
    await p.until('CK.S.specs.size > 0', 'the node list');
    await p.eval("CK.H.send({t:'example', id:'01_twisting_tower'})");
    await p.until('CK.S.open && !!CK.S.result', 'the example');
    const id = await p.eval("[...CK.S.nodes.values()].find((n) => n.type === 'slider').id");
    await p.click(...(await p.at(`.node[data-id=${id}] .slider`)));
    await settle();
    assert.equal(await p.eval("document.querySelectorAll('.node.err, .node.broken').length"), 0);
    assert.match(await p.eval("document.querySelector('.status').textContent"), /^Up to date/);
    // An error toast instead of a result must not block the next change.
    stop = true; await relay;
    await p.eval(`CK.V.edit('${id}', 'value', 20, true)`);
    await p.until('window.OUT.length === 1');
    await p.eval(`CK.V.edit('${id}', 'value', 21, true); CricketUI.receive({ t: 'toast', level: 'error', text: 'No' })`);
    await p.until('window.OUT.length === 2', 'the next change to be sent');
  } finally { stop = true; await relay; await p.cdp('Page.removeScriptToEvaluateOnNewDocument', { identifier }); }
});

await check('any input can be shown in Entity Info', async () => {
  await fresh();
  await p.eval("(() => { const n = CK.C.place('box', [300, 200], { width: 640 }); CK.C.placed(n); })()");
  await settle();
  const id = (await nodes())[0].id;
  await p.click(...(await p.at(`.node[data-id="${id}"] .port.in[data-port="width"] .pname`)), 'right');
  await p.until("[...document.querySelectorAll('.menu button, .pop button')].some((b) => /Show \"Width\"/.test(b.textContent))", 'the menu item');
  await shot('expose_menu');
  await p.eval("[...document.querySelectorAll('.menu button, .pop button')].find((b) => /Show \"Width\"/.test(b.textContent)).click()");
  await p.until('CK.S.nodes.size === 2', 'the new slider');
  await settle();
  const s = (await nodes()).find((n) => n.type === 'slider');
  assert.equal(s.publish, true);
  assert.equal(s.inputs.value, 640);
  assert.equal((await node(id)).inputs.width.from.split('.')[0], s.id);
  assert.equal(await p.eval("document.querySelectorAll('.node.err').length"), 0);
  await shot('exposed');
  await p.eval('CK.C.undo()');
  assert.equal((await nodes()).length, 1);
  await settle();
  // The same from the details panel, and a refusal is only a message.
  await p.eval(`CK.V.select(['${id}']); CK.I.open(true)`);
  await p.until("document.querySelectorAll('#inspector .expose').length > 2", 'the pins in the details');
  await p.eval("document.querySelector('#inspector .expose').click()");
  await p.until('CK.S.nodes.size > 1', 'a control from the details');
  await settle();
  await p.eval("CK.C.expose('nobody', 'width')");
  await p.until("/no node/.test(document.querySelector('#toasts').textContent)", 'the reason');
});

await check('settings are saved under a name and come back', async () => {
  await fresh();
  await p.eval(`CK.M.load({ name: 'Saved', nodes: [{ id: 'h', type: 'slider', label: 'Height', publish: true, inputs: { value: 20 } }, { id: 'on', type: 'toggle', publish: true, inputs: { value: true } },
    { id: 'c', type: 'curve_map', publish: true, inputs: { x: 0.5, points: [[0, 0], [1, 1]] } }, { id: 'free', type: 'slider', inputs: { value: 5 } }] }, { keep: true }); CK.V.placeMissing(); CK.V.sync(); CK.V.select([]); CK.I.open(true)`);
  await settle();
  const save = async (name) => { await p.eval("document.querySelector('.save-line input').focus()"); await p.type(name); await p.key('Enter'); await settle(); };
  await save('Low');
  await p.eval("CK.V.edit('h', 'value', 80, true); CK.V.edit('on', 'value', false, true); CK.V.edit('c', 'points', [[0, 1], [1, 0]], true); CK.V.edit('free', 'value', 9, true)");
  await settle();
  assert.equal(await p.eval('CK.M.activeState()'), null);
  await p.eval('CK.I.render()');
  await save('Tall');
  assert.equal(await p.eval('CK.M.activeState().name'), 'Tall');
  await shot('saved');
  await p.click(...(await p.at('.saved .link')));
  await settle();
  assert.deepEqual([(await node('h')).inputs.value, (await node('on')).inputs.value, (await node('c')).inputs.points, (await node('free')).inputs.value], [20, true, [[0, 0], [1, 1]], 9]);
  assert.equal(await p.eval('CK.S.result.ok'), true);
  await p.eval('CK.C.undo()');
  assert.equal((await node('h')).inputs.value, 80);
  await p.eval("[...document.querySelectorAll('#bar .btn')].find((b) => /Saved/.test(b.textContent)).click()");
  await p.until("[...document.querySelectorAll('.menu button')].some((b) => b.textContent === 'Low')", 'the menu');
  await shot('saved_menu');
  await p.eval("[...document.querySelectorAll('.menu button')].find((b) => b.textContent === 'Low').click()");
  await settle();
  assert.equal((await node('h')).inputs.value, 20);
  await p.eval("CK.M.renameState(CK.M.states()[0], 'Short'); CK.M.removeState(CK.M.states()[1])");
  assert.equal(await p.eval("CK.M.data().states.map((s) => s.name).join()"), 'Short');
  assert.equal(await p.eval("CK.M.renameState(CK.M.states()[0], ' ')"), false);
});

await check('a picture is shrunk, kept in the recipe and shown', async () => {
  await fresh();
  await p.eval("(() => { const n = CK.C.place('picture', [300, 200], {}); CK.C.placed(n); })()");
  await settle();
  const id = (await nodes())[0].id;
  assert.match(await p.eval("document.querySelector('.node .pick').textContent"), /Choose picture/);
  const make = "(async () => { const c = document.createElement('canvas'); c.width = 900; c.height = 600; const g = c.getContext('2d'); g.fillStyle = '#fff'; g.fillRect(0, 0, 900, 600); g.fillStyle = '#c03020'; g.beginPath(); g.arc(450, 300, 220, 0, 7); g.fill(); const b = await new Promise((r) => c.toBlob(r, 'image/jpeg')); return new File([b], 'Red dot.jpg', { type: 'image/jpeg' }); })()";
  await p.eval(`${make}.then((f) => CK.C.usePicture('${id}', f))`);
  await p.until(`!!CK.S.nodes.get('${id}').inputs.image`, 'the picture');
  await settle();
  const n = await node(id);
  assert.equal(n.label, undefined, 'the name of the file is not kept');
  assert.ok(n.inputs.image.length < 60000);
  assert.ok(await p.eval("!!document.querySelector('.node .picture img')"));
  const r = JSON.parse(await p.eval(`JSON.stringify(CK.S.result.nodes['${id}'])`));
  assert.equal(r.error, undefined);
  assert.equal(r.warning, undefined);
  assert.equal(r.outputs.ratio.sample[0], '1.5');
  await p.eval(`CK.V.select(['${id}']); CK.I.open(true)`);
  await shot('picture');
  // Dropped on the canvas it makes its own node; other files are refused.
  await p.eval(`${make}.then((f) => CK.C.dropFile(f, [700, 500]))`);
  await p.until('CK.S.nodes.size === 2 && [...CK.S.nodes.values()].every((n) => n.inputs.image)', 'the dropped picture');
  await p.eval("CK.C.dropFile(new File(['x'], 'plan.pdf', { type: 'application/pdf' }), [0, 0])");
  await p.until("/Only pictures and tables/.test(document.querySelector('#toasts').textContent)", 'the reason');
  await p.eval("CK.C.dropFile(new File(['x'], 'broken.png', { type: 'image/png' }), [0, 0])");
  await p.until("/cannot|not a picture/.test(document.querySelector('#toasts').textContent)", 'the reason');
  await settle();
  assert.equal(await p.eval('CK.S.nodes.size'), 2);
});

await check('the curve window moves points and waits its turn', async () => {
  const { identifier } = await p.cdp('Page.addScriptToEvaluateOnNewDocument', { source: "if (location.protocol === 'file:') { window.OUT = []; window.sketchup = { cricket: (s) => window.OUT.push(JSON.parse(s)) }; }" });
  try {
    await p.size(460, 340);
    await p.cdp('Page.navigate', { url: new URL('../cricket/ui/curve.html', import.meta.url).href });
    await p.until("!!window.CricketCurve && OUT.some((m) => m.t === 'ready')", 'the curve window');
    await p.eval("OUT.length = 0; CricketCurve.receive({ t: 'curve', label: 'Body profile', recipe: 'Tower', note: 'Higher is wider.', points: [[0, 0.5], [0.5, 0.5], [1, 0.5]], smooth: true, ms: 20 })");
    await p.until("document.querySelectorAll('.pt').length === 3", 'the points');
    assert.ok(await p.eval("document.documentElement.scrollHeight <= innerHeight && document.querySelector('.curve-foot').getBoundingClientRect().bottom < document.querySelector('#tip').getBoundingClientRect().top"), 'everything fits');
    await shot('curve');
    const [x, y] = await p.at('.pt:nth-child(2)');
    await p.drag([x, y], [x + 40, y - 60]);
    await p.until('OUT.length === 1', 'the first change');
    await sleep(80);
    assert.equal(await p.eval('OUT.length'), 1, 'the next change waits for the answer');
    await p.eval("CricketCurve.receive({ t: 'done', ms: 20 })");
    await p.until('OUT.length === 2', 'the newest change');
    const m = JSON.parse(await p.eval('JSON.stringify(OUT[1])'));
    assert.equal(m.final, true);
    assert.ok(m.points[1][0] > 0.55 && m.points[1][1] > 0.6, JSON.stringify(m.points));
    await p.eval("CricketCurve.receive({ t: 'done', ms: 900, error: 'body: No' })");
    assert.equal(await p.eval("document.querySelector('#error').textContent"), 'body: No');
    // A slow recipe is only rebuilt when the point is let go.
    const at = await p.at('.pt:nth-child(2)');
    await p.drag(at, [at[0] - 50, at[1] + 40]);
    await p.until('OUT.length === 3', 'one change for the whole drag');
    await sleep(80);
    assert.deepEqual(JSON.parse(await p.eval('JSON.stringify([OUT.length, OUT[2].final])')), [3, true]);
  } finally { await p.cdp('Page.removeScriptToEvaluateOnNewDocument', { identifier }); await p.size(1440, 900); }
});

const chain = "{ name: 'Mine', nodes: [{ id: 'n', type: 'slider', label: 'Count', inputs: { value: 4, min: 1, max: 20 }, pos: [0, 0] }, { id: 'r', type: 'series', inputs: { count: '@n', step: 300 }, pos: [260, 0] }, { id: 'p', type: 'point', inputs: { x: '@r' }, pos: [500, 0] }, { id: 'b', type: 'box', inputs: { width: 100 }, pos: [500, 200] }, { id: 'a', type: 'place', label: 'Posts', inputs: { shape: '@b', planes: '@p' }, pos: [760, 60] }, { id: 'o', type: 'output', inputs: { geometry: '@a', name: 'Posts' }, pos: [1000, 60] }] }";
const load = async (g) => { await p.eval(`CK.M.load(${g}, { keep: true }); CK.V.placeMissing(); CK.V.sync(); CK.M.rebase(); CK.V.fit(null, true); CK.H.queueGraph(false)`); await settle(); await sleep(300); };
const ctrl = (k) => p.eval(`document.querySelector('#stage').focus(); document.querySelector('#stage').dispatchEvent(new KeyboardEvent('keydown', { key: '${k}', ctrlKey: true, bubbles: true, cancelable: true }))`);

await check('several nodes become one of your own', async () => {
  await fresh(); await load(chain);
  await p.eval("CK.V.select(['n','r','p','b','a'])");
  await ctrl('m');
  await p.until("!!document.querySelector('.ask input')");
  await shot('make_node');
  await p.eval("document.querySelector('.ask input').value = 'Row of posts'");
  await p.click(...(await p.at('.ask .second')));
  await p.until("CK.S.nodes.size === 2"); await settle();
  const row = (await nodes()).find((n) => n.type === 'my:row_of_posts');
  assert.ok(row && row.pos);
  assert.equal(await p.eval("CK.S.result.parts[0].pieces"), 4);
  assert.ok(await p.eval("!!CK.S.library['my:row_of_posts'] && CK.S.categories[0] === 'My nodes'"));
  await p.eval(`CK.V.edit('${row.id}', 'count', 7, true)`); await settle();
  assert.equal(await p.eval("CK.S.result.parts[0].pieces"), 7);
  await shot('own_node');
  await p.eval('CK.C.undo(); CK.C.undo()'); await settle();
  assert.equal((await nodes()).length, 6);
  await p.eval('CK.C.redo()'); await settle();
  assert.equal(await p.eval("CK.S.result.parts[0].pieces"), 4);
  await p.eval(`CK.C.unpack('${row.id}')`); await p.until("CK.S.nodes.size === 6"); await settle();
  assert.equal(await p.eval("CK.S.result.parts[0].pieces"), 4);
  assert.equal((await nodes()).filter((n) => n.type === 'slider')[0].inputs.max, 20);
});

await check('your own node is ready in another recipe', async () => {
  await fresh();
  await p.eval("CK.C.placed(CK.C.place('my:row_of_posts', [100, 100])); CK.V.sync()"); await settle();
  assert.equal(await p.eval("CK.S.result.parts[0].pieces"), 4);
  const copy = await p.eval("CK.M.copy([...CK.S.nodes.keys()])");
  assert.ok(JSON.parse(copy).blocks['my:row_of_posts'], 'a copy takes its definition along');
  await p.eval("CK.C.dropNode('my:row_of_posts')"); await p.until("!CK.S.library['my:row_of_posts']"); await settle();
  assert.equal(await p.eval("CK.M.state([...CK.S.nodes.keys()][0]).kind"), '', 'the recipe keeps its own');
});

await check('a panel shows values and a node can be off', async () => {
  await fresh(); await load(chain.replace("{ id: 'o'", "{ id: 'see', type: 'panel', inputs: { value: '@r' }, pos: [500, 330] }, { id: 'up', type: 'move', inputs: { geometry: '@a', by: [0, 0, 500] }, pos: [760, 330] }, { id: 'o'"));
  assert.equal(await p.eval("[...document.querySelectorAll('.node[data-id=\"see\"] .lines li')].map((x) => x.textContent).join()"), '00,1300,2600,3900');
  await p.eval("CK.V.edit('n', 'value', 60, true)"); await p.eval("CK.V.editMany('n', { max: 100, value: 60 })"); await settle();
  assert.equal(await p.eval("document.querySelectorAll('.node[data-id=\"see\"] .lines li').length"), 60);
  await p.eval("CK.V.select(['a'])"); await ctrl('e'); await settle();
  assert.equal((await node('a')).off, true);
  assert.equal(await p.eval("document.querySelector('.node[data-id=\"a\"]').classList.contains('off')"), true);
  assert.equal(await p.eval("CK.S.result.parts[0].pieces"), 1, 'only the box itself comes through');
  await shot('panel_off');
  await ctrl('e'); await settle();
  assert.equal((await node('a')).off, undefined);
});

await check('draft leaves out what is heavy and brings it back', async () => {
  await fresh(); await load("{ name: 'Heavy', nodes: [{ id: 'g', type: 'grid_points', inputs: { nx: 120, ny: 100, sx: 200, sy: 200 } }, { id: 'b', type: 'box', inputs: { width: 100 } }, { id: 'a', type: 'place', inputs: { shape: '@b', planes: '@g' } }, { id: 's', type: 'sphere', inputs: { radius: 900 } }, { id: 'o1', type: 'output', inputs: { geometry: '@a', name: 'Seats' } }, { id: 'o2', type: 'output', inputs: { geometry: '@s', name: 'Dome' } }] }");
  await p.until("CK.S.result.parts.length === 2");
  await p.click(...(await p.at('#bar button[aria-label="Draft"]')));
  await p.until("CK.S.result.parts.length === 1"); await settle();
  assert.match(await p.eval("document.querySelector('.status').textContent"), /^Draft, .*Seats left out/);
  assert.match(await p.eval("document.querySelector('.node[data-id=\"o1\"] .msg').textContent"), /Left out/);
  await shot('draft');
  await p.click(...(await p.at('#bar button[aria-label="Draft"]')));
  await p.until("CK.S.result.parts.length === 2");
  assert.ok(!(await p.eval('JSON.stringify(CK.M.data())')).includes('"draft"'));
});

await check('wires can be hidden, and an own node can be repeated', async () => {
  await fresh(); await load(chain);
  const sent = await p.eval("CK.S.result.ms");
  await p.eval("CK.V.select(['n'])"); await ctrl('h'); await p.eval("CK.V.select([])"); await settle();
  assert.equal(await p.eval("getComputedStyle(document.querySelector('.wire.quiet .a')).stroke"), 'none');
  assert.equal(await p.eval("document.querySelector('.port[data-from]').dataset.from"), 'Count');
  assert.equal(await p.eval("CK.M.data().nodes.find((n) => n.id === 'n').quiet"), true);
  await shot('quiet');
  await p.eval("CK.V.select(['n'])"); assert.notEqual(await p.eval("getComputedStyle(document.querySelector('.wire.quiet .a')).stroke"), 'none', 'a selected node shows them');
  await ctrl('h'); assert.equal(await p.eval("document.querySelectorAll('.wire.quiet, .port[data-from]').length"), 0);
  await load(`{ name: 'Rounds', nodes: [{ id: 'l', type: 'loop', inputs: { node: 'Grow', times: 5, a: 1 }, pos: [0, 0] }], blocks: { 'my:grow': { name: 'Grow', inputs: [{ name: 'x', label: 'X', type: 'number' }], outputs: [{ name: 'y', label: 'Y', type: 'number', from: 'f.result' }], nodes: [{ id: 'f', type: 'formula', inputs: { formula: 'x * 2', x: { from: 'in:x' } } }] } } }`);
  assert.deepEqual(await p.eval("[...document.querySelectorAll('.node[data-id=l] select option')].map((o) => o.textContent)"), ['Grow']);
  assert.ok(await p.eval("!!CK.M.data().blocks['my:grow']"), 'the definition stays while only a loop uses it');
  assert.ok(await p.eval("JSON.stringify(CK.S.result.nodes.l).includes('32')"), await p.eval("JSON.stringify(CK.S.result.nodes.l)"));
  await shot('loop');
});

await check('the node list is tidy: closed categories, headings, and recipe nodes apart', async () => {
  await p.go('?theme=light'); await p.eval("localStorage.clear()"); await fresh('24_furnished_tower');
  const cats = () => p.eval("[...document.querySelectorAll('.lib-cat')].map((b) => b.dataset.cat + (b.getAttribute('aria-expanded') === 'true' ? '+' : '')).join()");
  assert.match(await cats(), /^In this recipe,Controls\+,Maths,Lists,/);
  assert.equal(await p.eval("document.querySelectorAll('.lib-item').length"), 16, 'closed ones are not even built');
  await p.click(...(await p.at('.lib-cat[data-cat="Curves"]')));
  assert.equal(await p.eval("[...document.querySelectorAll('.lib-cat[data-cat=\"Curves\"] + .lib-items h4')].map((h) => h.textContent).join()"), 'Outlines and cells,Simple shapes,Smooth and special,Divide and measure,Cut and join,Change');
  await p.click(...(await p.at('.lib-cat[data-cat="In this recipe"]')));
  assert.ok(await p.eval("[...document.querySelectorAll('.lib-cat[data-cat=\"In this recipe\"] + .lib-items .lib-item')].some((b) => b.lastChild.textContent === 'Apartments')"));
  await shot('menu');
  await p.eval("(() => { const f = document.querySelector('.lib .find'); f.value = 'laser'; f.dispatchEvent(new Event('input')); })()");
  assert.ok(await p.eval("[...document.querySelectorAll('.lib-item')].some((b) => b.lastChild.textContent === 'Cutting file' && b.offsetParent)"), 'a search unfolds what it finds');
  await fresh();
  assert.ok(!(await cats()).includes('In this recipe'), 'gone with the recipe');
});

await check('a goal finds better settings, and one click uses them', async () => {
  await fresh(); await load("{ name: 'Search', nodes: [{ id: 'x', type: 'slider', publish: true, label: 'Wide', inputs: { value: 90, min: 0, max: 100 } }, { id: 'y', type: 'slider', publish: true, label: 'High', inputs: { value: 10, min: 0, max: 100 } }, { id: 'f', type: 'formula', inputs: { formula: '(x-30)^2 + (y-70)^2 + 5', x: '@x', y: '@y' } }, { id: 'g', type: 'goal', inputs: { value: '@f' } }] }");
  await p.until("CK.S.result.ok");
  await p.eval("CK.V.select(['g'])"); await settle(); await sleep(400);
  await shot('search_ready');
  await p.click(...(await p.at('.node[data-id="g"] .hunt .pick')));
  await p.until("document.querySelector('.hunt .designs') || document.querySelector('.hunt .bad')", 'the search to end', 45000);
  await shot('search_done');
  assert.match(await p.eval("document.querySelector('.hunt .designs b').textContent"), /^5$/);
  assert.equal((await node('x')).inputs.value, 90, 'nothing changes before you choose');
  await p.click(...(await p.at('.hunt .designs button'))); await settle();
  assert.deepEqual([(await node('x')).inputs.value, (await node('y')).inputs.value], [30, 70]);
  await ctrl('z'); await settle();
  assert.deepEqual([(await node('x')).inputs.value, (await node('y')).inputs.value], [90, 10], 'one undo step');
  await p.eval("CK.V.edit('f', 'formula', '(x-30)^2 + sin(y)', true)"); await settle();
  await p.click(...(await p.at('.node[data-id="g"] .hunt > .pick:last-child')));
  await sleep(500);
  await p.eval("CK.V.edit('f', 'formula', 'x', true)");
  await p.until("/recipe changed/.test(document.querySelector('.hunt').textContent)", 'the search to stop', 5000);
});

await check('150 nodes pan and zoom smoothly', async () => {
  await fresh();
  await p.eval(`(() => {
    const nodes = [];
    for (let i = 0; i < 150; i++) nodes.push(i % 5 === 0 ? { id: 'n' + i, type: 'slider', inputs: { value: i } } : { id: 'n' + i, type: 'formula', inputs: { formula: 'x + a + b', x: '@n' + (i - 1), a: '@n' + Math.max(0, i - 7), b: '@n' + Math.floor(i / 2) } });
    CricketUI.receive({ t: 'graph', graph: { name: 'Big', nodes }, ref: 'big', rev: 1000, origin: 'open' });
  })()`);
  const r = JSON.parse(await p.eval(`(async () => {
    const V = CK.V, out = {}, frame = () => new Promise((r) => requestAnimationFrame(r));
    let t = performance.now(); CK.M.data(); V.sync(); out.sync = performance.now() - t;
    t = performance.now(); V.arrange(); out.arrange = performance.now() - t;
    V.fit(null, true);
    const run = async (fn) => { let worst = 0, all = 0; for (let i = 0; i < 40; i++) { const a = performance.now(); fn(i); document.body.offsetWidth; const d = performance.now() - a; worst = Math.max(worst, d); all += d; await frame(); } return [all / 40, worst].map((x) => +x.toFixed(2)); };
    out.pan = await run((i) => { V.x += 5; V.apply(); });
    out.zoom = await run((i) => V.zoomAt(600, 400, 0.3 + i * 0.03));
    return JSON.stringify(out);
  })()`));
  console.log('      script and layout per frame in ms [mean, worst]:', JSON.stringify(r));
  assert.ok(r.pan[0] < 4 && r.zoom[0] < 8, 'fast enough');
  assert.ok(r.arrange < 1500, 'tidies up quickly');
  await shot('big');
});

await check('a right click opens only the menu of Cricket, not the one of the browser', async () => {
  await fresh();
  // The menu opens as the button comes up, so what the browser does next lands on the menu and not on the canvas.
  const stopped = await p.eval(`(() => {
    CK.menu([{ label: 'One', run() {} }], { x: 300, y: 300 });
    const at = (el) => { const e = new MouseEvent('contextmenu', { bubbles: true, cancelable: true }); el.dispatchEvent(e); return e.defaultPrevented; };
    const out = [at(document.querySelector('.menu')), at(document.querySelector('.menu button')), at(document.querySelector('#bar'))];
    const field = document.body.appendChild(document.createElement('input'));
    out.push(at(field));
    field.remove();
    CK.closePop();
    return JSON.stringify(out);
  })()`);
  assert.equal(stopped, '[true,true,true,false]', 'text fields keep theirs, for paste');
});

await p.close();
console.log(failed ? `${failed} failed` : 'All good');
process.exit(failed ? 1 : 0);
