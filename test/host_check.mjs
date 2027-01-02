// Which answers the browser canvas uses (docs/CONTRACT.md, "Browser only"), and that SketchUp gets what it always got.
// No browser and no Ruby needed.
//   node test/host_check.mjs
// The real host.js with a pretend clock and a pretend server, whose answers come when the check says so.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';

const HOST = readFileSync(process.env.HOST_JS || new URL('../cricket/ui/host.js', import.meta.url), 'utf8');
let bad = 0;
const check = async (name, fn) => { try { await fn(); console.log('ok   ' + name); } catch (e) { bad++; console.log('FAIL ' + name + '\n     ' + String(e.stack).split('\n').slice(0, 14).join('\n     ')); } };
const plain = (x) => JSON.parse(JSON.stringify(x));

function page({ sketchup = false } = {}) {
  const events = {}, asked = [], said = [], told = [], errors = [];
  let now = 0, n = 0;
  const timers = new Map();
  const CK = { S: { ref: 'doc-old-1', open: true }, M: { data: () => ({ nodes: [CK.S.ref] }) }, recovery: { schedule() {} } };
  const window = { CK, addEventListener(name, fn) { (events[name] ||= []).push(fn); } };
  if (sketchup) window.sketchup = { cricket: (json) => told.push(json) };
  const fetch = (path, { body }) => new Promise((yes, no) => {
    const sent = JSON.parse(body);
    asked.push(Object.assign(sent, { answer: async (...list) => { yes({ ok: true, json: async () => plain(list) }); await settle(); }, lose: async () => { no(new Error('gone')); await settle(); } }));
  });
  runInNewContext(HOST, { window, fetch, location: { protocol: 'http:' }, console: { error: (e) => errors.push(e) }, performance: { now: () => now }, crypto: globalThis.crypto,
    setTimeout(fn, ms = 0) { timers.set(++n, { fn, at: now + ms }); return n; }, clearTimeout(k) { timers.delete(k); } });
  const { H } = CK;
  H.on('result', (m) => said.push(m));
  H.on('graph', (m) => { CK.S.ref = m.ref; CK.S.open = true; said.push(m); });
  ['exposed', 'toast', 'components', 'library', 'script_ok', 'script_bad'].forEach((k) => H.on(k, (m) => said.push(m)));
  // Lets the clock run, timer by timer.
  const pass = async (ms) => {
    const end = now + ms;
    for (;;) {
      const next = [...timers].filter(([, t]) => t.at <= end).sort((a, b) => a[1].at - b[1].at || a[0] - b[0])[0];
      if (!next) break;
      timers.delete(next[0]);
      now = Math.max(now, next[1].at);
      next[1].fn();
      await settle();
    }
    now = end;
  };
  const fire = (name) => (events[name] || []).forEach((fn) => fn({}));
  let run = 0;
  // What the server would say to a request.
  const result = (to, more = {}) => ({ t: 'result', rev: to.rev, run: ++run, server: 'aaaaaaaa', ref: to.ref, edit: to.edit, ok: true, ms: 5, nodes: {}, parts: [], stats: {}, ...more });
  const drag = (v) => H.queueSet('s', 'value', v, false), set = (v) => H.queueSet('s', 'value', v, true);
  return { H, CK, asked, said, told, errors, pass, fire, result, drag, set, used: () => said.filter((m) => m.t === 'result').map((m) => m.edit), last: () => asked.at(-1), window };
}
// The answer to an opening.
const opening = (p, to, ref) => [{ t: 'graph', ref, rev: 0, graph: { nodes: [] }, origin: 'open' }, p.result({ rev: 0, ref, edit: to.edit }), { t: 'components', items: [] }];
const kinds = (p) => p.said.splice(0).map((m) => (m.t === 'toast' ? m.text : m.t === 'graph' ? 'graph ' + m.ref : m.t));
const AGAIN = 'The recipe changed meanwhile. Please do that again';
const settle = async () => { for (let i = 0; i < 12; i++) await null; };

await check('every message says which tab it is from, and which edit the canvas is at', async () => {
  const p = page(), q = page();
  p.H.send({ t: 'ready' });
  q.H.send({ t: 'ready' });
  assert.match(p.asked[0].tab, /^[a-z0-9]{8,}$/);
  assert.notEqual(p.asked[0].tab, q.asked[0].tab);
  p.set(1);
  await p.pass(50);
  assert.deepEqual([p.asked[1].t, p.asked[1].edit, p.asked[1].ref, p.asked[1].tab], ['set', 1, 'doc-old-1', p.asked[0].tab]);
  await p.asked[1].answer(p.result(p.asked[1]));
  p.H.queueGraph(true); // a node was moved: the model stays as it is
  await p.pass(400);
  assert.deepEqual([p.last().t, p.last().edit, p.last().cosmetic], ['graph', 1, true]);
  p.H.send({ t: 'help', page: 'first_steps' });
  assert.equal(p.last().page, 'first_steps', 'the fields of a message stay as they are');
});

await check('an answer that comes after the next change was sent is not used', async () => {
  const p = page();
  p.set(1);
  await p.pass(50);
  const first = p.last();
  await p.pass(25000); // nobody waits any longer
  p.set(2);
  await p.pass(50);
  const second = p.last();
  assert.equal(second.edit, 2);
  const late = p.result(first);
  await first.answer(late);
  assert.deepEqual(p.used(), []);
  assert.equal(p.H.idle(), false, 'the second is still on its way');
  await second.answer(p.result(second));
  assert.deepEqual(p.used(), [2]);
  assert.equal(p.H.idle(), true);
});

await check('after a lost change the whole recipe is sent, not one value', async () => {
  for (const how of ['silence', 'connection']) {
    const p = page();
    p.set(1);
    await p.pass(50);
    assert.equal(p.last().t, 'set');
    if (how === 'silence') await p.pass(25000); else await p.last().lose();
    p.set(2);
    await p.pass(1600);
    assert.deepEqual([p.last().t, p.last().edit], ['graph', 2], how);
    await p.last().answer(p.result(p.last()));
    p.set(3);
    await p.pass(250);
    assert.equal(p.last().t, 'set', 'and then single values again');
  }
});

await check('the same edit worked out again is used, and the older run is not', async () => {
  const p = page();
  p.set(1);
  await p.pass(50);
  const one = p.result(p.last()), two = p.result(p.last());
  await p.last().answer(one);
  p.H.send({ t: 'work_out', node: 'x' });
  assert.deepEqual([p.last().t, p.last().edit], ['work_out', 1]);
  await p.last().answer(two);
  assert.deepEqual(p.said.map((m) => m.run), [1, 2]);
  p.H.send({ t: 'work_out', node: 'x' });
  await p.last().answer(one);
  assert.deepEqual(p.said.map((m) => m.run), [1, 2]);
});

await check('while dragging an older edit may be shown, and only forwards', async () => {
  const p = page();
  p.fire('pointerdown');
  for (const v of [1, 2, 3]) p.drag(v);
  await p.pass(50);
  const three = p.last();
  assert.equal(three.edit, 3);
  p.drag(4); p.drag(5);
  await three.answer(p.result(three));
  assert.deepEqual(p.used(), [3]);
  const five = p.last();
  assert.equal(five.edit, 5);
  p.drag(6);
  await five.answer(p.result(five));
  assert.deepEqual(p.used(), [3, 5]);
  const six = p.last();
  p.H.send({ t: 'work_out' }); // its answer carries an edit from before
  await p.pass(0);
  p.H.receive(p.result({ rev: 99, ref: 'doc-old-1', edit: 4 }));
  assert.deepEqual(p.used(), [3, 5], '4 after 5');
  p.drag(7);
  p.fire('pointerup');
  p.set(8);
  await six.answer(p.result(six));
  assert.deepEqual(p.used(), [3, 5], 'let go: only the last value counts');
  await p.pass(300);
  const eight = p.asked.filter((m) => m.t !== 'work_out').at(-1);
  assert.equal(eight.edit, 8);
  await eight.answer(p.result(eight));
  assert.deepEqual(p.used(), [3, 5, 8]);
});

await check('after a restart of the server its runs start again, and count', async () => {
  const p = page();
  p.set(1);
  await p.pass(50);
  await p.last().answer(p.result(p.last(), { run: 50 }));
  p.set(2);
  await p.pass(50);
  await p.last().answer({ t: 'resend' });
  await p.pass(50);
  assert.deepEqual([p.last().t, p.last().edit, p.last().ref], ['graph', 2, 'doc-old-1']);
  await p.last().answer(p.result(p.last(), { run: 1, server: 'bbbbbbbb' }));
  assert.deepEqual(p.used(), [1, 2]);
  assert.equal(p.H.idle(), true);
});

await check('work that was asked for is done after the recipe was sent again', async () => {
  const p = page();
  p.H.send({ t: 'work_out', node: 'x' });
  await p.last().answer({ t: 'resend' });
  await p.pass(50);
  assert.equal(p.last().t, 'graph');
  await p.last().answer(p.result(p.last()));
  assert.deepEqual([p.last().t, p.last().node, p.asked.length], ['work_out', 'x', 3]);
});

await check('work that was asked for is given up when another recipe was opened meanwhile', async () => {
  const p = page();
  p.H.send({ t: 'work_out', node: 'x' });
  const work = p.last();
  p.H.send({ t: 'open', ref: 'doc-old-2' });
  await p.last().answer(...opening(p, p.last(), 'doc-old-2'));
  await work.answer({ t: 'resend' });
  // A server that always says what the real one would.
  for (let i = 0; i < 12; i++) { const to = p.last(); await to.answer(to.t === 'work_out' && to.ref !== 'doc-old-2' ? { t: 'resend' } : p.result(to)); await p.pass(50); }
  assert.ok(p.asked.length <= 3, `${p.asked.length} messages, and nobody did anything`);
  assert.equal(p.H.idle(), true);
});

await check('the recipe on the screen goes along with everything that puts another one there', async () => {
  const p = page(), kept = (m) => m.keep && [m.keep.ref, m.keep.changed, m.keep.graph.nodes];
  p.set(1);
  await p.pass(50);
  assert.equal(p.last().keep, undefined);
  await p.last().answer(p.result(p.last()));
  for (const m of [{ t: 'new' }, { t: 'open', ref: 'doc-old-2' }, { t: 'example', id: 'x' }, { t: 'create_copy', graph: {} }, { t: 'open_file', graph: {} }]) {
    p.H.send(m);
    assert.deepEqual(kept(p.last()), ['doc-old-1', false, ['doc-old-1']], m.t);
    assert.equal(m.keep, undefined, 'the message itself stays as it is');
  }
  // A change that another tab made impossible.
  p.set(2);
  await p.pass(50);
  await p.last().answer({ t: 'elsewhere' });
  p.H.takeOver();
  assert.deepEqual(kept(p.last()), ['doc-old-1', true, ['doc-old-1']]);
  // Nothing open: nothing to keep.
  const q = page();
  q.CK.S.open = false;
  q.H.send({ t: 'new' });
  assert.equal(q.last().keep, undefined);
});

await check('a slider that plays is stopped before another recipe is opened', async () => {
  const p = page();
  let stops = 0;
  p.H.on('opening', () => { stops++; assert.equal(p.asked.some((m) => m.t === 'new'), false); });
  p.H.send({ t: 'help' });
  assert.equal(stops, 0);
  p.H.send({ t: 'new' });
  assert.deepEqual([stops, p.last().t], [1, 'new']);
  const s = page({ sketchup: true });
  s.H.on('opening', () => stops++);
  s.H.send({ t: 'new' });
  assert.equal(stops, 1, 'not in SketchUp');
});

await check('a change that was refused is no longer waited for', async () => {
  const p = page();
  p.set(1);
  await p.pass(50);
  p.set(2);
  await p.last().answer({ t: 'refused', edit: 1 });
  assert.equal(p.last().edit, 2);
  await p.last().answer(p.result(p.last()));
  assert.equal(p.H.idle(), true);
});

await check('another tab has the server: nothing is sent until this one takes it back', async () => {
  const p = page();
  let away = 0, here = 0;
  p.H.on('elsewhere', () => away++);
  p.H.on('here', () => here++);
  p.set(1);
  await p.pass(50);
  await p.last().answer({ t: 'elsewhere' });
  assert.deepEqual([away, here, p.H.idle()], [1, 0, true]);
  p.set(2);
  p.H.queueGraph(false);
  p.H.send({ t: 'work_out' });
  await p.pass(30000);
  assert.equal(p.asked.length, 1);
  p.H.takeOver();
  assert.equal(p.last().t, 'take_over');
  const to = p.last();
  await to.answer({ t: 'init' }, { t: 'graph', ref: 'doc-old-9', graph: { nodes: [] }, rev: 3, origin: 'open' }, p.result({ rev: 3, ref: 'doc-old-9', edit: to.edit }), { t: 'components', items: [] });
  assert.deepEqual([away, here, p.CK.S.ref, p.said.at(-2).ref], [1, 1, 'doc-old-9', 'doc-old-9']);
  const had = p.asked.length;
  p.set(3);
  await p.pass(250);
  assert.equal(p.asked.length, had + 1);
  assert.equal(p.last().ref, 'doc-old-9');
});

await check('a server that knows no recipe gets the one on the screen when a tab takes over', async () => {
  const p = page();
  p.set(1);
  await p.pass(50);
  await p.last().answer({ t: 'elsewhere' });
  p.H.takeOver();
  await p.last().answer({ t: 'init' }, { t: 'components', items: [] });
  await p.pass(50);
  assert.deepEqual([p.last().t, p.last().ref], ['graph', 'doc-old-1']);
});

await check('a recipe that is opened replaces the one on the screen', async () => {
  const p = page();
  p.H.send({ t: 'open', ref: 'doc-old-2' });
  await p.last().answer(...opening(p, p.last(), 'doc-old-2'));
  assert.deepEqual(kinds(p), ['graph doc-old-2', 'result', 'components']);
  p.H.send({ t: 'pack', graph: {} });
  await p.last().answer({ t: 'library', items: {} }, { t: 'exposed', graph: {}, ids: [], text: '' });
  assert.deepEqual(kinds(p), ['library', 'exposed']);
});

await check('a changed recipe that comes after a switch to another one is dropped', async () => {
  const p = page();
  p.H.send({ t: 'open', ref: 'doc-old-2' });
  const open = p.last();
  p.H.send({ t: 'pack', graph: {} });
  await open.answer(...opening(p, open, 'doc-old-2'));
  kinds(p);
  await p.last().answer({ t: 'library', items: {} }, { t: 'exposed', graph: {}, ids: [], text: 'done' }, { t: 'toast', level: 'info', text: 'after' });
  assert.deepEqual(kinds(p), ['library', AGAIN]);
});

await check('a changed recipe that comes after an edit is dropped', async () => {
  const p = page();
  p.H.send({ t: 'draft', graph: {}, on: true });
  const draft = p.last();
  p.H.queueGraph(true);
  await draft.answer({ t: 'exposed', graph: {}, ids: [], text: 'done' });
  assert.deepEqual(kinds(p), ['exposed'], 'a node that was moved is no edit');
  p.H.send({ t: 'draft', graph: {}, on: true });
  const again = p.last();
  p.set(1);
  await again.answer({ t: 'exposed', graph: {}, ids: [], text: 'done' });
  assert.deepEqual(kinds(p), [AGAIN]);
  p.H.send({ t: 'script', graph: {}, node: 'x', script: {} });
  const script = p.last();
  p.set(2);
  await script.answer({ t: 'script_ok', node: 'x' }, { t: 'exposed', graph: {}, ids: [], text: 'done' });
  assert.deepEqual(p.said.map((m) => [m.t, m.text]), [['script_bad', AGAIN]], 'the window with the script stays open');
});

await check('of two recipes that are opened quickly the last one asked for wins', async () => {
  for (const turned of [false, true]) {
    const p = page();
    p.H.send({ t: 'open', ref: 'doc-old-2' });
    p.H.send({ t: 'open', ref: 'doc-old-3' });
    const [two, three] = p.asked, answers = [() => two.answer(...opening(p, two, 'doc-old-2')), () => three.answer(...opening(p, three, 'doc-old-3'))];
    if (turned) answers.reverse();
    await answers[0]();
    await answers[1]();
    assert.deepEqual(kinds(p), ['graph doc-old-3', 'result', 'components'], 'and nothing is said about the other');
    assert.equal(p.CK.S.ref, 'doc-old-3');
  }
});

await check('an opening loses against an edit made meanwhile, and the server gets the recipe back', async () => {
  const p = page();
  p.H.send({ t: 'open_file', graph: {} });
  const open = p.last();
  p.set(1);
  await open.answer(...opening(p, open, 'doc-old-2'));
  assert.deepEqual(kinds(p), [AGAIN]);
  await p.pass(50);
  assert.deepEqual([p.asked.length, p.last().t, p.last().ref, p.last().edit], [2, 'graph', 'doc-old-1', 1]);
  await p.last().answer(p.result(p.last()));
  assert.deepEqual(kinds(p), ['result']);
});

await check('the last change of a recipe is kept before a file is opened', async () => {
  const p = page();
  p.set(1);
  p.H.send({ t: 'open_file', graph: {} });
  assert.deepEqual(p.asked.map((m) => m.t), ['set']);
  await p.last().answer(p.result(p.last()));
  assert.deepEqual(p.asked.map((m) => m.t), ['set', 'open_file']);
});

// Written down with host.js as it was in 0.10.0: HOST_JS=old_host.js node test/host_check.mjs
const AS_BEFORE = [
  '{"t":"ready"}',
  '{"t":"set","node":"s","input":"value","value":5,"final":true,"rev":4,"ref":7}',
  '{"t":"peek","node":"s","input":"value","value":6,"ref":7}',
  '{"t":"peek","node":"s","input":"value","value":7,"ref":7}',
  '{"t":"set","node":"s","input":"value","value":7,"final":true,"rev":5,"ref":7}',
  '{"t":"graph","graph":{"nodes":[7]},"rev":6,"ref":7,"cosmetic":true}',
  '{"t":"cut","node":"c","ref":7}',
  '{"t":"graph","graph":{"nodes":[7]},"rev":7,"ref":7,"cosmetic":false}',
  '{"t":"set","node":"s","input":"value","value":9,"final":true,"rev":8,"ref":7}',
  '{"t":"graph","graph":{"nodes":[7]},"rev":9,"ref":7,"cosmetic":false}',
];
await check('SketchUp gets the messages it always got, letter for letter', async () => {
  const p = page({ sketchup: true }), say = (m) => p.H.receive(m), last = () => JSON.parse(p.told.at(-1));
  p.H.send({ t: 'ready' });
  say({ t: 'graph', ref: 7, rev: 3, graph: {}, origin: 'open' });
  say({ t: 'result', rev: 3, ok: true, ms: 20, nodes: {}, parts: [], stats: {} });
  p.set(5);
  await p.pass(50);
  say({ t: 'result', rev: last().rev, ok: true, ms: 20 });
  p.fire('pointerdown');
  p.H.cost(900, 20);
  p.drag(6); p.drag(7);
  say({ t: 'peeked', ms: 10 });
  p.fire('pointerup');
  await p.pass(50);
  p.H.queueGraph(true);
  p.H.send({ t: 'cut', node: 'c' });
  say({ t: 'result', rev: last().rev, ok: true, ms: 20 });
  await p.pass(400);
  say({ t: 'result', rev: last().rev, ok: true, ms: 20 });
  p.set(8); p.H.queueSet('other', 'value', 1, true);
  await p.pass(25100);
  p.set(9);
  await p.pass(250);
  say({ t: 'toast', level: 'error', text: 'no' });
  p.H.queueGraph(false);
  await p.pass(50);
  assert.deepEqual(p.told, AS_BEFORE);
});

await check('in SketchUp a result counts by its rev, whatever else it says', async () => {
  const p = page({ sketchup: true });
  p.set(1);
  await p.pass(50);
  p.H.receive({ t: 'result', rev: 1, run: 4, server: 'aaaaaaaa', ref: 'doc-old-1', ok: true, ms: 5 });
  assert.equal(p.said.length, 1);
  assert.equal(p.H.idle(), true);
});

if (bad) { console.log(bad + ' failed'); process.exit(1); }
console.log('All good');
