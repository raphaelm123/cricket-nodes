// Run with node test/palette_check.mjs. Use the shipped reference for the catalogue.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';
const read = path => readFileSync(new URL('../' + path, import.meta.url), 'utf8');
let popup, placed, message;
function el(tag, props = {}, ...kids) {
  return { tag, ...props, kids: kids.flat(), value: '', focus() {}, closest() { return popup; },
    setAttribute(k,v) { this[k] = v; }, removeAttribute(k) { delete this[k]; },
    append(...args) { this.kids.push(...args); }, replaceChildren(...args) { this.kids = args; },
    addEventListener(k,fn) { this[k] = fn; }, scrollIntoView() {} };
}
const CK = { el, toast: text => { message = text; }, store: { get: (_, fallback) => fallback, set() {} }, icon: el, nodeIcon: el,
  num: String, decimals: () => 0, round: Math.round, closePop() {}, place() {},
  pop: node => { popup = node; }, C: { place(type) { placed = { type, id: 'new', inputs: {} };
    CK.S.nodes.set('new', placed); return placed; }, placed() {} } };
for (const name of ['model', 'palette']) runInNewContext(read('cricket/ui/' + name + '.js'), { window: { CK } });
const { S } = CK;
S.open = true;
for (const part of read('docs/NODES.md').split(/^## /m).slice(1)) {
  const category = part.split('\n')[0];
  S.categories.push(category);
  for (const body of part.split(/^### /m).slice(1)) {
    const [,id,name] = body.match(/^\x60(\w+)\x60 (.+)/);
    const ports = re => Array.from(body.matchAll(re), ([,name,type,def]) =>
      ({ name, label: name, type, required: def === '**required**' }));
    const inputs = ports(/^\| \x60(\w+)\x60 \| (?:list of |grid of |any nesting of )?(\w+) \| ([^|]*) \|/gm);
    const outputs = ports(/(?:^Gives: |; )\x60(\w+)\x60 (?:list of |grid of |any nesting of )?(\w+)/gm);
    S.specs.set(id, { id, name, category, doc: body.split('\n')[2], inputs, outputs });
  }
}
assert.equal(S.specs.size, 400);
const show = (text, wire) => {
  CK.palette({ text, wire, x: 200, y: 200, at: [0,0] });
  const [box, list, info] = popup.kids;
  const input = box.kids[1];
  const rows = list.kids.filter(x => x.role === 'option');
  return { input, rows, info, first: rows[0]?.kids[1].kids[0].text,
    press: key => input.keydown({ key, preventDefault() {}, stopPropagation() {} }) };
};
for (const [q, id] of Object.entries({
  'push pull': 'extrude', 'push/pull': 'extrude', 'boolean union': 'solid_join',
  'bbox': 'bounding_box', 'radial array': 'array_polar', 'extrdue': 'extrude',
  'rectngle': 'rectangle', 'cirkle': 'circle', 'cirrcle': 'circle', 'seri': 'series',
  'mesh_topology': 'mesh_topology', 'paint': 'set_colour'
})) assert.equal(show(q).first, S.specs.get(id).name, q);
assert.match(show('0..100').first, /^Slider/);
assert.match(show('x*2+a').first, /^Formula/);
for (const spec of S.specs.values()) assert.ok(CK.match(spec, spec.name) > 0, spec.id);
S.nodes.set('rect', { id: 'rect', type: 'rectangle', inputs: {} });
const wire = { id: 'rect', side: 'out', port: 'curve' };
const result = show('', wire);
assert.equal(result.first, 'Extrude');
assert.match(JSON.stringify(result.info.kids), /18 mm/);
assert.match(JSON.stringify(result.info.kids), /Connect/);
result.press('ArrowDown');
assert.equal(result.input['aria-activedescendant'], 'hit1');
result.press('ArrowUp');
result.press('Enter');
assert.equal(placed.type, 'extrude');
assert.equal(placed.inputs.curve.from, 'rect.curve');
const reverse = show('rectngle', { id: 'new', side: 'in', port: 'curve' });
assert.equal(reverse.first, 'Rectangle');
assert.match(JSON.stringify(reverse.info.kids), /Connect/);
const stale = show('extrude', wire);
S.nodes.set('rect', { ...S.nodes.get('rect') });
const previous = placed;
stale.press('Enter');
assert.equal(placed, previous);
assert.match(message, /recipe changed/);
const none = show('zzzzzzzzzzz', wire);
assert.equal(none.rows.length, 0);
assert.ok(none.info.hidden);
assert.equal(none.input['aria-activedescendant'], undefined);
console.log('PASS: 400 names, aliases, typos, sliders, formulas, keyboard preview and connected placement');
