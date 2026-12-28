// Run with node test/canvas_tools_ui_check.mjs and Ruby on PATH.
import assert from 'node:assert/strict';
import { open } from './ui_check.cdp.mjs';

const p = await open({ width: 1000, height: 740 });
const toggle = async label => {
  await p.eval("[...document.querySelectorAll('#corner button')].find(b => b.textContent === 'View').click()");
  await p.eval("Array.from(document.querySelectorAll('.menu button')).find(b => b.textContent.includes(" + JSON.stringify(label) + ")).click()");
};
try {
  await p.go('?theme=light');
  await p.eval("CK.H.send({t:'create_copy',graph:{name:'View test',nodes:[{id:'a',type:'box',pos:[300,100]},{id:'b',type:'output',pos:[0,100],inputs:{geometry:{from:'a.mesh'}}}]}})");
  await p.until('CK.S.result?.ok && CK.V.wires.size === 1');
  const path = 'CK.V.wires.values().next().value.d';
  const original = await p.eval(path);
  await toggle('Elbow wires');
  assert.match(await p.eval(path), /Q/);
  await toggle('Elbow wires');
  assert.equal(await p.eval(path), original);
  await toggle('Performance heatmap');
  await p.eval("CK.S.result.nodes.a.ms=200; CK.V.results()");
  assert.equal(await p.eval("CK.V.nodes.get('a').el.dataset.timing"), 'hot');
  await toggle('Performance heatmap');
  assert.equal(await p.eval("document.querySelectorAll('[data-timing]').length"), 0);
  await toggle('Geometry preview');
  await p.eval("CK.V.select(['a'])");
  await p.until("CK.V.nodes.get('a').el.querySelector('.geometry-sample canvas') !== null");
  await p.eval('CK.V.select([])');
  assert.equal(await p.eval("document.querySelectorAll('.geometry-sample').length"), 0);
  assert.deepEqual(p.errors, []);
  console.log('PASS: timing, wire routing and geometry preview');
} finally {
  await p.close();
}
