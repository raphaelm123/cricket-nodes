// Run with node test/slider_queue_check.mjs. No SketchUp model required.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { runInNewContext } from 'node:vm';
const source = readFileSync(new URL('../cricket/ui/host.js', import.meta.url), 'utf8');
for (const event of ['pointerup', 'pointercancel', 'blur', 'final']) {
  const events = {}, sent = [], timers = new Map();
  let id = 0, saved = 0;
  const CK = { S: { ref: '1', open: true }, recovery: { schedule() { saved++; } } };
  const window = { CK, sketchup: { cricket(json) { sent.push(JSON.parse(json)); } },
    addEventListener(name, fn) { events[name] = fn; } };
  runInNewContext(source, { window, performance: { now: () => 1 },
    setTimeout(fn) { timers.set(++id, fn); return id; }, clearTimeout(k) { timers.delete(k); } });
  const { H } = CK;
  H.cost(900, 20);
  events.pointerdown();
  for (let i = 1; i <= 100; i++) H.queueSet('a', 'value', i, false);
  assert.deepEqual(sent.map(x => x.t), ['peek']);
  H.receive({ t: 'peeked', ms: 12 });
  assert.equal(sent.at(-1).value, 100);
  if (event === 'final') { events.pointerup(); H.queueSet('a', 'value', 101, true); }
  else events[event]();
  while (!sent.some(x => x.t === 'set')) {
    assert.ok(timers.size);
    const [key, fn] = timers.entries().next().value;
    timers.delete(key);
    fn();
  }
  const last = sent.at(-1);
  assert.equal(last.value, event === 'final' ? 101 : 100);
  assert.equal(last.final, true);
  assert.equal(saved, 1);
  H.receive({ t: 'peeked', ms: 12 });
  H.receive({ t: 'result', rev: last.rev, ms: 20 });
  assert.equal(H.idle(), true);
  assert.equal(sent.filter(x => x.t === 'set').length, 1);
  H.send({ t: 'graph', graph: { nodes: [1] }, cosmetic: true });
  assert.equal(H.log.at(-1).graph, undefined);
  assert.equal(H.log.at(-1).cosmetic, true);
  assert.deepEqual(sent.at(-1).graph.nodes, [1]);
}
console.log('PASS: 100 drag edits, release, cancellation, blur, final value and graph diagnostics');
