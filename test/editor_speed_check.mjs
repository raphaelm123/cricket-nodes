// Run with node test/editor_speed_check.mjs. No SketchUp, browser or model files required.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';
const source = name => readFileSync(new URL('../cricket/ui/' + name + '.js', import.meta.url), 'utf8');
let dialog, frame, paints = 0;
function el(tag, props = {}, ...kids) {
  return { tag, ...props, textContent: props.text, value: '', kids: kids.flat(),
    setAttribute() {}, append(...items) { this.kids.push(...items); },
    replaceChildren(...items) { this.kids = items; }, classList: { toggle() {} },
    showModal() {}, focus() {}, remove() {}, close() { this.onclose(); },
    style: { setProperty() {}, set transform(v) { paints++; } } };
}
const CK = { el, svg: el, ms: n => n + ' ms', $: el, tipHide() {},
  clamp: (x, a, b) => Math.max(a, Math.min(b, x)) };
const env = { ResizeObserver: class { constructor(cb) { this.notify = cb; } }, window: { CK }, document: { getElementById() {}, body: { append(d) { dialog = d; } } },
  setTimeout() {}, clearTimeout() {}, cancelAnimationFrame() {},
  requestAnimationFrame(fn) { assert.equal(frame, undefined); frame = fn; return 1; } };
runInNewContext(source('model'), env);
runInNewContext(source('canvas').replace(/\}\)\(\);\s*$/, `
  stage = world = nodeLayer = wireLayer = el();
  rect = { left: 0, top: 0, width: 900, height: 600 };
  wireStyles = drawGroups = () => {};
  Object.assign(V, { drawWires, syncWires, related, heat, onWheel, panFrom, sizes, foldedMap: folded });
})();`), env);
runInNewContext(source('inspect'), env);
const { S, V } = CK;
S.open = true;
for (let i = 0; i < 3202; i++) {
  const id = 'n' + i;
  const n = { id, label: 'Part ' + i, pos: [i * 20, 0], type: 'number',
    inputs: i ? { a: { from: 'n' + (i - 1) + '.out' } } : {} };
  S.nodes.set(id, n);
  V.nodes.set(id, { n, w: 10, h: 10, el: el(), time: el(), ins: {}, outs: {} });
}
V.syncWires();
assert.equal(V.wires.size, 3201);
const originalWire = V.wires.values().next().value.d;
CK.canvasTools = { elbows: () => true };
V.redrawWires();
for (const wire of V.wires.values()) {
  assert.match(wire.d, /Q/);
  assert.doesNotMatch(wire.d, /NaN|Infinity/);
}
delete CK.canvasTools;
V.redrawWires();
assert.equal(V.wires.values().next().value.d, originalWire);
const ids = new Set(['n1']);
assert.equal(V.related(ids).size, 2);
const wire = [...V.related(ids)][0];
V.heat(new Set([wire.w.key]));
assert.equal(wire.hot, true);
V.heat(new Set());
assert.equal(wire.hot, false);
let scans = 0;
for (const [map, key] of [[V.wires, 'values'], [V.nodes, Symbol.iterator]]) {
  const orig = map[key];
  map[key] = function () { scans++; return orig.call(this); };
}
S.nodes.get('n1').pos[0] = 5000;
V.drawWires(ids);
assert.equal(scans, 0);
CK.C = { selected() {} };
V.select(['n1']);
assert.equal(V.nodes.get('n1').out, false);
V.select(['n2']);
assert.equal(V.nodes.get('n1').out, true);
V.select([]);
for (let i = 0; i < 1000; i++) V.select(['n' + (i * 13 % 3202)]);
V.select([]);
assert.equal(scans, 0);
assert.equal(V.nodes.get('n1').out, true);
assert.equal(V.wires.values().next().value.ends[2], 5000);
S.nodes.get('n2').inputs.a.from = ['n0.out', 'n1.out'];
const box = { x: 10, y: 10, w: 15 };
V.foldedMap.set('n0', box);
V.foldedMap.set('n1', box);
V.syncWires();
assert.equal(V.related(ids).size, 1);
assert.equal([...V.related(ids)][0].w.all.length, 2);
S.nodes.get('n2').inputs.a.from = 'n0.out';
V.syncWires();
assert.equal(V.related(ids).size, 0);
for (let i = 0; i < 20; i++) V.onWheel({ target: { closest() {} }, preventDefault() {},
  clientX: 100, clientY: 200, deltaX: 0, deltaY: 10 });
assert.equal(paints, 0);
frame();
assert.equal(paints, 1);
assert.ok(Math.abs(V.z - Math.exp(-0.32)) < 1e-10);
assert.ok(Math.abs(V.toWorld(100, 200)[0] - 100) < 1e-10);
frame = undefined;
const pan = V.panFrom({ button: 1, clientX: 0, clientY: 0 });
const startX = V.x;
for (let i = 1; i <= 30; i++) pan.move({ clientX: -500 * i, clientY: 0 });
assert.equal(V.x, startX - 15000);
assert.equal(paints, 1);
frame();
frame = undefined;
assert.equal(paints, 2);
const hidden = V.nodes.get('n10');
assert.equal(hidden.out, true);
hidden.el.dataset = { id: 'n10' };
const resize = h => V.sizes.notify([{ target: hidden.el, borderBoxSize: [{ blockSize: h }] }]);
resize(0);
assert.equal(hidden.h, 10);
pan.move({ clientX: 0, clientY: 0 });
frame();
frame = undefined;
assert.equal(hidden.out, false);
resize(0);
assert.equal(hidden.h, 10);
resize(18);
assert.equal(hidden.h, 18);
// Pan along a row of 3,202 nodes. Cross a boundary, reverse, then jump.
const view = [V.x, V.y, V.z];
V.z = 1; V.y = 0; V.x = 0;
V.drawWires();
let peak = 0;
for (const x of [...Array.from({ length: 100 }, (_, i) => i * 30), 800, 49000, 0]) {
  const hiddenBefore = new Set([...V.nodes.values()].filter(v => v.out));
  V.x = -x;
  V.apply();
  let restored = 0;
  for (const [id, v] of V.nodes) {
    if (hiddenBefore.has(v) && !v.out) restored++;
    if (v.n.pos[0] <= x + 900 && v.n.pos[0] + v.w >= x) assert.ok(!v.out, id);
  }
  if (x <= 2970 && x > 800) peak = Math.max(peak, restored);
}
assert.ok(peak <= 13, 'large layout burst: ' + peak);
console.log('Peak restored nodes per steady pan frame:', peak);
[V.x, V.y, V.z] = view;
V.apply();
S.result = { ms: 12, nodes: { n2: { ms: 1, warning: 'Check size' }, n3: { ms: 11 } } };
S.sel.add('n3');
let revealed;
V.select = () => {};
V.stage = el();
V.reveal = id => { revealed = id; };
CK.inspectRecipe();
assert.equal(dialog.kids[1].kids.length, 1);
dialog.close();
S.result.parts = [{ name: 'Seats' }, { name: 'Rails' }];
S.result.stats = { write_ms: 400, drawing: { prepared: 10, built: 300, cleared: 20, placed: 65,
  cleanup: 5, rebuilt: 1, reused: 1, slowest: [[1, 300, 180, 95]] } };
CK.inspectRecipe();
const profile = dialog.kids[1].kids[1];
assert.equal(profile.tag, 'details');
assert.match(profile.kids.at(-1).text, /Mesh build 180 ms.*Edge smoothing 95 ms/);
assert.match(profile.kids[0].text, /1 rebuilt.*1 reused/);
assert.equal(profile.kids.at(-2).kids[0].text, '2. Rails');
assert.equal(profile.kids.at(-2).kids[1].text, '300 ms');
let [, , input, tabs, , list, footer] = dialog.kids;
assert.equal(list.kids.length, 50);
assert.equal(list.kids[0].kids[1].text, '11 ms');
footer.kids[2].onclick();
assert.equal(footer.kids[1].textContent, '51–100 of 3202');
// Keyboard selection must use the visible page, including after a model re-send.
const firstOnPage = list.kids[0].kids[0].kids[1].slice(3);
S.nodes.set(firstOnPage, { ...S.nodes.get(firstOnPage) });
input.onkeydown({ key: 'Enter' });
assert.equal(revealed, firstOnPage);
CK.inspectRecipe();
const stale = dialog.kids[5].kids[0];
const original = S.nodes.get('n3');
S.nodes.set('n3', { ...original, type: 'box' });
stale.onclick();
assert.equal(revealed, firstOnPage);
S.nodes.set('n3', original);
CK.inspectRecipe();
[, , input, tabs, , list, footer] = dialog.kids;
tabs.kids[1].onclick();
assert.equal(list.kids.length, 1);
tabs.kids[3].onclick();
assert.equal(footer.kids[1].textContent, '1–50 of 3198');
tabs.kids[2].onclick();
assert.equal(list.kids.length, 2);
input.value = 'check size';
input.oninput();
assert.equal(list.kids.length, 1);
list.kids[0].onclick();
assert.equal(revealed, 'n2');
console.log('PASS: 3202 nodes, drag, culling, folded wires, rewiring, wheel, inspector navigation');
