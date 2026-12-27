// What a review of the test version found on the canvas:  node test/review_ui_check.mjs
import assert from 'node:assert/strict';
import { open, sleep } from './ui_check.cdp.mjs';

const p = await open({ width: 1440, height: 900 });
await p.cdp('Page.addScriptToEvaluateOnNewDocument', { source: 'navigator.clipboard && (navigator.clipboard.writeText = async () => {})' });
const settle = async () => { await sleep(60); await p.idle(); };
const json = (s) => p.eval(`JSON.stringify(${s})`).then(JSON.parse);
let failed = 0;
const only = process.env.ONLY;
async function check(name, fn) {
  if (only && !name.includes(only)) return;
  try { p.errors.length = 0; await fn(); assert.deepEqual(p.errors, [], 'errors on the page'); console.log('ok    ' + name); } catch (e) { failed++; console.log(`FAIL  ${name}\n      ${String(e.stack).split('\n').slice(0, 7).join('\n      ')}`); }
}
await p.go('?theme=light');
await p.click(...(await p.at('.start-do .main')));
await p.until('CK.S.open && !!CK.S.result', 'a recipe', 45000);
const load = async (g) => { await p.eval(`CK.V.forgetOverview(); CK.M.load(${JSON.stringify(g)}); CK.V.placeMissing(); CK.V.sync(); CK.M.rebase(); CK.V.fit(null, true); CK.H.queueGraph(false)`); await settle(); await sleep(250); };
const f = (id, from, x, y) => ({ id, type: 'formula', pos: [x, y], inputs: { formula: 'x + 1', x: { from: from + '.result' } } });
const s = (id, x, y) => ({ id, type: 'slider', pos: [x, y], inputs: { value: 3 } });
const pair = { name: 'P', nodes: [s('a', 0, 0), s('b', 0, 200), { id: 'c', type: 'sum', pos: [500, 100], inputs: { values: { from: ['a.value', 'b.value'] } } }], groups: [{ title: 'G', nodes: ['a', 'b'], collapsed: true }] };
const press = (key) => p.key(key);

await check('more inputs of a node open and close', async () => {
  await load({ name: 'N', nodes: [{ id: 'h', type: 'how_made', pos: [0, 0], inputs: {} }] });
  const rows = () => p.eval("document.querySelectorAll('.node[data-id=h] .port.in').length"), few = await rows();
  await p.click(...(await p.at('.node[data-id=h] .fold')));
  assert.ok((await rows()) > few);
  await p.click(...(await p.at('.node[data-id=h] .fold')));
  assert.equal(await rows(), few);
});

await check('Delete after a click on a merged wire removes nothing', async () => {
  await load(pair);
  const at = await json("(() => { const x = [...CK.V.wires.values()].find((q) => q.w.all), h = x.paths[0], q = h.getPointAtLength(h.getTotalLength() / 2), m = h.getScreenCTM(); return [q.x * m.a + m.e, q.y * m.d + m.f]; })()");
  await p.click(...at);
  assert.equal(await p.eval('!!CK.S.selWire && CK.S.sel.size === 0'), true);
  await press('Delete');
  assert.deepEqual(await json("[CK.S.nodes.size, CK.M.data().nodes[2].inputs.values.from.length]"), [3, 2]);
});

await check('an input fed from a collapsed group is not taken apart', async () => {
  await load(pair);
  const d = await p.at('.node[data-id=c] .port.in[data-port=values] > .dot');
  await p.drag(d, [d[0] - 60, d[1] + 200]);
  await settle();
  assert.equal(await p.eval('CK.M.data().nodes[2].inputs.values.from.length'), 2);
});

await check('rename opens the group of a hidden node', async () => {
  await load({ ...pair, nodes: [...pair.nodes, { id: 'n', type: 'note', pos: [0, 400], inputs: { text: 'hi' } }], groups: [{ title: 'G', nodes: ['a', 'n'], collapsed: true }] });
  await p.eval("CK.V.renameNode('a')");
  assert.equal(await p.eval("!!document.querySelector('.node[data-id=a] .rename')"), true);
  await press('Escape');
  await p.eval('CK.V.fold(CK.S.groups, true)');
  await p.eval("CK.V.renameNode('n')");
  assert.equal(await p.eval("!!document.querySelector('.note-edit')"), true);
  await press('Escape');
});

const three = () => ({ name: 'T', nodes: ['a', 'b', 'c', 'd'].map((id, i) => (i ? f(id, 'abc'[i - 1], i * 6000, 0) : s(id, 0, 0))).map((n) => (n.id === 'b' ? { ...n, inputs: { formula: 'x + 1', x: { from: 'a.value' } } } : n)), groups: [{ title: 'One', nodes: ['a', 'b'], collapsed: true }, { title: 'Two', nodes: ['c', 'd'], collapsed: true }] });
const boxes = () => json('CK.S.groups.map((g) => g.at)');

await check('a new node leaves the overview as it is', async () => {
  await load(three());
  const at = await boxes(), look = () => json("[...document.querySelectorAll('.group.shut')].map((e) => e.style.transform)"), was = await look();
  await p.eval("(() => { const n = CK.M.add('slider', [200, 300], {}); CK.V.sync(); CK.V.select([n.id]); CK.M.commit(); })()");
  assert.deepEqual([await boxes(), await look(), await p.eval('CK.V.overview()')], [at, was, true]);
  await p.eval('CK.C.undo()');
  assert.deepEqual(await look(), was);
});

await check('pasted collapsed groups do not lie on each other', async () => {
  await load(three());
  await p.eval("CK.V.select(['a','b']); (() => { const t = CK.C.copy(); CK.C.paste(t, [1000, 650]); CK.C.paste(t, [1900, 900]); })()");
  await settle();
  const at = await boxes();
  assert.equal(at.length, 4);
  assert.equal(new Set(at.map(String)).size, 4, String(at));
});

await check('wrong places of boxes are found again', async () => {
  for (const at of [{ x: 1 }, 5, ['a', 2], [1]]) { const g = three(); g.groups[0].at = at; await load(g); assert.ok((await boxes()).every((q) => q.length === 2 && q.every(Number.isFinite))); }
});

await check('a node in two groups goes along with one of them', async () => {
  await load({ name: 'X', nodes: [s('x', 0, 0), s('a', 0, 250), s('b', 600, 0), s('c', 900, 500)], groups: [{ title: 'A', nodes: ['x', 'a'], collapsed: true }, { title: 'B', nodes: ['x', 'b'], collapsed: true }] });
  const places = () => json("[...document.querySelectorAll('.group.shut')].map((e) => e.style.transform)"), was = await places();
  const h = await p.at('.group:nth-child(2) .gtitle');
  await p.drag(h, [h[0] + 90, h[1] + 120]);
  await settle();
  const now = await places();
  assert.equal(now[0], was[0]); assert.notEqual(now[1], was[1]);
});

await check('undo forgets which group was picked', async () => {
  await load(three());
  await p.eval("CK.S.selGroup = CK.S.groups[0]; CK.S.nodes.get('a').label = 'Q'; CK.M.commit(); CK.C.undo()");
  assert.equal(await p.eval('CK.S.selGroup === null || CK.S.groups.includes(CK.S.selGroup)'), true);
});

const big = (n) => ({ name: 'Big', nodes: Array.from({ length: n }, (_, i) => (i ? f('n' + i, 'n' + (i - 1), (i % 20) * 260, Math.floor(i / 20) * 170) : s('n0', 0, 0))).map((q) => (q.id === 'n1' ? { ...q, inputs: { formula: 'x + 1', x: { from: 'n0.value' } } } : q)) });
const lost = () => p.eval("(() => { const r = CK.V.stage.getBoundingClientRect(); return [...CK.V.nodes.values()].filter((v) => !v.away && v.out).filter((v) => { const [x, y] = CK.V.toScreen(v.n.pos[0], v.n.pos[1]); return x > r.left - 50 && x < r.right && y > r.top - 50 && y < r.bottom; }).length; })()");

await check('nodes left out of view come back', async () => {
  const g = big(320);
  g.groups = [{ title: 'Far', nodes: g.nodes.slice(280).map((n) => n.id) }, { title: 'Two', nodes: g.nodes.slice(0, 60).map((n) => n.id) }];
  await load(g);
  await p.eval('CK.V.glideTo(40, 40, 1, true)');
  assert.ok(await p.eval("CK.V.nodes.get('n300').out"));
  await p.eval('CK.V.fold(CK.S.groups, true)');
  await p.eval('CK.V.fold([CK.S.groups[0]], false)');
  assert.equal(await p.eval("[...CK.V.nodes.values()].filter((v) => !v.away && v.el.classList.contains('out')).length"), 0);
});

await check('a larger window shows what is in it', async () => {
  await load(big(320));
  await p.cdp('Emulation.setDeviceMetricsOverride', { width: 700, height: 420, deviceScaleFactor: 1, mobile: false });
  await sleep(150);
  await p.eval('CK.V.measure(); CK.V.glideTo(40, 40, 1, true)');
  await p.cdp('Emulation.setDeviceMetricsOverride', { width: 2200, height: 1400, deviceScaleFactor: 1, mobile: false });
  await sleep(250);
  assert.equal(await lost(), 0);
  await p.cdp('Emulation.setDeviceMetricsOverride', { width: 1440, height: 900, deviceScaleFactor: 1, mobile: false });
  await sleep(150);
});

await check('a chain of 3202 nodes: layout and pulling a wire', async () => {
  const [ms, last, along] = await json(`(() => {
    const nodes = Array.from({ length: 3202 }, (_, i) => ({ id: 'n' + i, w: 160, h: 60, ins: { x: 20 }, outs: { r: 20 } })).reverse();
    const wires = Array.from({ length: 3201 }, (_, i) => ({ from: 'n' + i, out: 'r', to: 'n' + (i + 1), in: 'x' }));
    const pos = CK.layout(nodes, wires);
    const keep = CK.S.nodes;
    CK.S.nodes = new Map(nodes.map((n, k) => { const i = 3201 - k; return [n.id, { id: n.id, type: 'formula', inputs: i ? { x: { from: 'n' + (i - 1) + '.result' } } : {} }]; }));
    const t = performance.now(), a = CK.M.along('n0').size, b = CK.M.along('n3201', true).size, ms = performance.now() - t;
    CK.S.nodes = keep;
    return [ms, pos.get('n3201')[0] > pos.get('n0')[0], [a, b]];
  })()`);
  assert.ok(last); assert.deepEqual(along, [3202, 3202]);
  assert.ok(ms < 500, `${ms} ms`);
});

await check('saving waits for the last change', async () => {
  await load(three());
  await p.eval("CK.H.log.length = 0; CK.V.edit('a', 'value', 7, true); CK.H.send({ t: 'cut', node: 'a' })");
  await settle(); await sleep(200); await settle();
  const log = await json("CK.H.log.map((m) => m.t).filter((t) => ['graph', 'set', 'cut'].includes(t))");
  assert.equal(log.at(-1), 'cut'); assert.ok(log.length >= 2, log.join());
});

await check('copying a node takes only the own nodes it needs', async () => {
  const t = JSON.parse(await p.eval(`(() => { CK.S.extra.blocks = { 'my:secret': { name: 'Secret', code: 'private', inputs: [], outputs: [] } }; const t = CK.M.copy(['a']); delete CK.S.extra.blocks; return t; })()`));
  assert.equal(t.blocks, undefined); assert.equal(t.name, undefined);
});

await check('a Parts list inside a node of your own has the button', async () => {
  assert.deepEqual(await json(`(() => { CK.S.extra.blocks = { 'my:a': { nodes: [{ id: 'q', type: 'my:b' }] }, 'my:b': { nodes: [{ id: 'l', type: 'parts_list' }] }, 'my:c': { nodes: [{ id: 'l', type: 'box' }] } }; const r = ['my:a', 'my:c', 'parts_list'].map((type) => CK.M.onClick({ type, inputs: {} })); delete CK.S.extra.blocks; return r; })()`), [true, false, true]);
});

await check('undo and redo give back exactly what was there', async () => {
  await load(three());
  const r = await json(`(() => {
    const M = CK.M, S = CK.S, now = () => JSON.stringify(M.data()), steps = [now()], kinds = [], on = [];
    const off = M.on((w, i) => { if (w === 'change') on.push(i.cosmetic); });
    const act = [() => { S.nodes.get('a').pos = [5, 6]; }, () => { M.set(S.nodes.get('a'), 'value', 9); }, () => { S.nodes.get('b').label = 'New'; }, () => { M.add('note', [1, 1], {}); },
      () => { M.add('box', [9, 9], {}); }, () => { S.groups[0].title = 'Other'; }, () => { M.remove(['c']); }, () => { S.extra.draft = { on: true, skip: [] }; }, () => { S.name = 'Named'; }];
    for (const f of act) { f(); M.commit(); steps.push(now()); }
    const same = [now() === steps.at(-1), M.commit()], said = on.splice(0);
    for (let k = steps.length - 2; k >= 0; k--) { M.undo(); same.push(now() === steps[k]); }
    for (let k = 1; k < steps.length; k++) { M.redo(); same.push(now() === steps[k]); }
    return [said, same];
  })()`);
  assert.deepEqual(r[0], [true, false, false, true, false, true, false, false, true]);
  assert.equal(r[1][1], false); r[1].splice(1, 1);
  assert.ok(r[1].every(Boolean), String(r[1]));
});

await check('recording a moved node in a recipe of 3202 is quick', async () => {
  const ms = await p.eval(`(() => { CK.V.forgetOverview(); const g = ${JSON.stringify(null)} || { name: 'Big', nodes: Array.from({ length: 3202 }, (_, i) => ({ id: 'n' + i, type: 'slider', pos: [i, i], inputs: { value: i } })) };
    CK.M.load(g); const t = []; for (let k = 0; k < 15; k++) { CK.S.nodes.get('n' + k * 7).pos = [k, -k]; const a = performance.now(); CK.M.commit(null, true); t.push(performance.now() - a); } return t.sort((a, b) => a - b)[7]; })()`);
  console.log(`      ${ms.toFixed(1)} ms`);
  assert.ok(ms < 40, `${ms} ms`);
});

await check('a dragged slider of a slow recipe shows boxes and is worked out at the end', async () => {
  await load(three());
  const r = JSON.parse(await p.eval(`(async () => {
    const out = [], nap = (ms) => new Promise((f) => setTimeout(f, ms)), H = CK.H, was = H.cost(); let boxes = 20;
    window.sketchup = { cricket: (s) => { const m = JSON.parse(s); out.push([m.t, m.value, m.final]); if (m.t === 'peek') setTimeout(() => H.receive({ t: 'peeked', ms: boxes }), 40); if (m.t === 'set') setTimeout(() => H.receive({ t: 'result', rev: m.rev, ok: true, ms: 1, nodes: {}, parts: [], stats: {} }), 20); } };
    const drag = async (cost, n, last) => { out.length = 0; H.cost(cost); window.dispatchEvent(new PointerEvent('pointerdown')); for (let v = 1; v <= n; v++) { CK.V.edit('a', 'value', v, false); await nap(15); } await nap(250); const during = out.slice(); window.dispatchEvent(new PointerEvent('pointerup')); if (last !== false) CK.V.edit('a', 'value', n, true); await nap(150); return [during, out.slice(during.length)]; };
    const slow = await drag(900, 12), quick = await drag(10, 12), middle = await drag(300, 12);
    boxes = 600; const heavy = await drag(900, 12), after = await drag(900, 12);
    boxes = 20; const work = await drag(900, 12, false);
    H.cost(0); H.receive({ t: 'result', ok: true, ms: 9000, nodes: {}, parts: [], stats: {} }); const told = H.cost();
    delete window.sketchup; H.reset(); H.cost(was);
    return JSON.stringify({ slow, quick, middle, heavy, after, told, work });
  })()`));
  assert.ok(r.slow[0].length >= 2 && r.slow[0].every((m) => m[0] === 'peek'), JSON.stringify(r.slow));
  assert.deepEqual(r.slow[1].filter((m) => m[0] === 'set'), [['set', 12, true]]);
  assert.ok(r.quick[0].filter((m) => m[0] === 'set').length >= 2, JSON.stringify(r.quick));
  assert.equal(r.heavy[0].length, 1, 'boxes that take too long are tried once'); assert.deepEqual(r.after[0], []);
  assert.deepEqual(r.after[1].filter((m) => m[0] === 'set'), [['set', 12, true]]);
  assert.equal(r.work[1].filter((m) => m[0] === 'set').length, 1, 'letting go is enough'); assert.equal(r.work[0].filter((m) => m[0] === 'set').length, 0);
  assert.equal(r.told, 9000, 'a slow recipe is known before the first drag');
  assert.ok(r.middle[0].every((m) => m[0] === 'peek'), JSON.stringify(r.middle));
  assert.deepEqual(r.middle[1].filter((m) => m[0] === 'set'), [['set', 12, true]]);
});

await p.close();
process.exit(failed ? 1 : 0);
