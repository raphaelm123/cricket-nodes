// Run with node test/welcome_ui_check.mjs in an isolated browser profile.
import assert from 'node:assert/strict';
import { open } from './ui_check.cdp.mjs';

const p = await open({ width: 960, height: 720 });
const action = async label => {
  const selector = 'dialog.welcome[open] button';
  await p.eval('Array.from(document.querySelectorAll(' + JSON.stringify(selector) +
    ')).find(b => b.textContent === ' + JSON.stringify(label) + ').click()');
};
const storage = "localStorage.getItem('cricket.localRecovery.v1')";
try {
  await p.go('?theme=light');
  await p.until('document.querySelectorAll("#start .card").length >= 49');
  assert.equal(await p.eval(storage), null);
  await p.eval("CK.browseExamples()");
  await p.eval("(() => { const s = document.querySelector('dialog[open] select'); s.selectedIndex = 3; s.dispatchEvent(new Event('change')); })()");
  assert.ok(await p.eval('Array.from(document.querySelectorAll("dialog[open] .card:not([hidden]) small")).some(s => parseInt(s.textContent) > 80)'));
  assert.ok(await p.eval('Array.from(document.querySelectorAll("dialog[open] .card:not([hidden]) small")).every(s => parseInt(s.textContent) > 80)'));
  await action('Close');
  await p.eval('CK.guide()');
  await action('Next');
  await action('Next');
  await p.eval("(() => { const s = document.querySelector('dialog[open] input'); s.value = 32; s.dispatchEvent(new Event('input')); })()");
  await action('Next');
  await action('Create recipe');
  await p.until('CK.S.open && CK.S.result && CK.S.result.ok');
  assert.equal(await p.eval('CK.M.wires().length'), 3);
  assert.equal(await p.eval("CK.S.nodes.get('thickness').inputs.value"), 32);
  assert.equal(await p.eval(storage), null);
  const original = await p.eval('CK.S.ref');
  await p.eval('CK.recovery.open()');
  await action('Enable local recovery');
  await action('Close');
  await p.eval("CK.V.edit('thickness', 'value', 44, true)");
  await p.until("JSON.parse(" + storage + ")[0].graph.nodes.find(n => n.id === 'thickness').inputs.value === 44");
  await p.go('?theme=light');
  await p.eval('CK.recovery.open()');
  await action('Open a copy');
  await p.until("CK.S.name.endsWith('(recovered)') && CK.S.result && CK.S.result.ok");
  assert.notEqual(await p.eval('CK.S.ref'), original);
  assert.equal(await p.eval("CK.S.nodes.get('thickness').inputs.value"), 44);
  await p.eval('CK.recovery.open()');
  await action('Turn off and delete copies');
  assert.ok(await p.eval(storage));
  await action('Confirm deletion of all local recovery copies');
  assert.equal(await p.eval(storage), null);
  assert.deepEqual(p.errors, []);
  console.log('PASS: gallery filter, guided recipe, local recovery and separate component');
} finally {
  await p.close();
}
