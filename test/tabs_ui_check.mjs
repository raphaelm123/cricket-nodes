// Two browser tabs, a server that was started again, and files, in a real browser:  node test/tabs_ui_check.mjs
// The other tab is a frame in the same page: another canvas, which talks to the same server.
import assert from 'node:assert/strict';
import { open, sleep } from './ui_check.cdp.mjs';

const p = await open();
let failed = 0;
const only = process.env.ONLY;
async function check(name, fn) {
  if (only && !name.includes(only)) return;
  try { p.errors.length = 0; await fn(); assert.deepEqual(p.errors, [], 'errors on the page'); console.log('ok    ' + name); } catch (e) { failed++; console.log(`FAIL  ${name}\n      ${String(e.stack).split('\n').slice(0, 6).join('\n      ')}`); }
}
const TOWER = 'Twisting tower', SHELL = 'Folded shell', FILES = { [TOWER]: '01_twisting_tower', [SHELL]: '30_folded_shell' };
// at: 'window' is this tab, 'frames[0]' the other one
const example = async (name, at = 'window') => { await p.eval(`${at}.CK.H.send({ t: 'example', id: '${FILES[name]}' })`); await shows(name, at); };
const shows = (name, at = 'window') => p.until(`${at}.CK.S.open && ${at}.CK.S.name === ${JSON.stringify(name)} && ${at}.CK.H.idle()`, `${name} in ${at}`, 20000);
const floors = (n) => p.eval(`CK.S.nodes.get('floors').inputs.value = ${n}; CK.M.commit()`);
const list = (at = 'window') => p.eval(`${at}.CK.S.components.map((c) => c.name)`);
const otherTab = async () => {
  await p.eval("(() => { const f = document.createElement('iframe'); f.src = '/'; f.style.cssText = 'position:fixed;left:0;top:0;width:400px;height:300px;pointer-events:none'; document.body.append(f); })()");
  await p.until('frames[0] && frames[0].CK && frames[0].CK.S && frames[0].CK.S.specs.size > 0', 'the other tab');
};
// As the other tab gets it from the server when it opens the recipe again.
const stored = (name, at) => p.eval(`(async () => { const c = ${at}.CK.S.components.find((c) => c.name === '${name}'); return (await (await fetch('/rpc', { method: 'POST', body: JSON.stringify({ t: 'open', ref: c.ref }) })).json())[0].graph; })()`);

await check('a change in one tab leaves the recipe of the other tab alone', async () => {
  await p.go();
  await example(TOWER);
  await otherTab();
  await example(SHELL, 'frames[0]');
  await floors(31);
  await sleep(1500);
  assert.equal((await stored(SHELL, 'frames[0]')).name, SHELL, 'the folded shell was overwritten');
});

await check('the other tab says so, and takes over with what was done here and there', async () => {
  await p.go();
  await example(TOWER);
  await otherTab();
  await example(SHELL, 'frames[0]');
  await floors(31);
  await p.until("!!document.querySelector('#elsewhere[open] .main')", 'the question');
  const before = await p.eval('CK.S.nodes.size');
  await p.key('Delete'); // no key gets to the canvas behind it
  assert.equal(await p.eval('CK.S.nodes.size'), before);
  await p.key('Escape');
  assert.ok(await p.eval("!!document.querySelector('#elsewhere[open]')"), 'Escape does not put it away');
  await p.click(...await p.at('#elsewhere .main'));
  await shows(SHELL);
  assert.equal(await p.eval("!!document.querySelector('#elsewhere')"), false);
  assert.ok((await list()).includes(TOWER + ' (kept)'), `the change is not lost: ${await list()}`);
});

await check('after the server was started again, the recipe here is not lost to another tab', async () => {
  await p.go();
  await example(TOWER);
  await floors(31);
  await p.idle();
  await p.serverStop();
  await p.serverStart();
  await otherTab();
  await example(SHELL, 'frames[0]');
  await floors(32);
  await sleep(1500);
  assert.equal((await stored(SHELL, 'frames[0]')).name, SHELL, 'the folded shell was overwritten');
  await p.click(...await p.at('#elsewhere .main'));
  await shows(SHELL);
  await p.eval(`CK.H.send({ t: 'open', ref: CK.S.components.find((c) => c.name === '${TOWER}').ref })`);
  await shows(TOWER);
  assert.equal(await p.eval("CK.S.nodes.get('floors').inputs.value"), 32);
});

await check('a file opens beside the recipe that is open, not over it', async () => {
  await p.go();
  await example(TOWER);
  const had = (await list()).length;
  const file = { cricket: 1, name: 'From a file', nodes: [{ id: 'b', type: 'box', inputs: {}, pos: [0, 0] }] };
  // The file window of the browser cannot be used here, so the file is put in when it would open.
  await p.eval(`(() => { const click = HTMLInputElement.prototype.click; HTMLInputElement.prototype.click = function () {
    if (this.type !== 'file') return click.call(this);
    const d = new DataTransfer(); d.items.add(new File([${JSON.stringify(JSON.stringify(file))}], 'a.json')); this.files = d.files; this.dispatchEvent(new Event('change')); }; })()`);
  await p.eval('CK.C.import()');
  await shows('From a file');
  assert.equal((await stored(TOWER, 'window')).name, TOWER, 'the twisting tower was overwritten');
  assert.deepEqual([(await list()).includes(TOWER), (await list()).includes('From a file'), (await list()).length], [true, true, had + 1]);
  await p.eval(`CK.H.send({ t: 'open', ref: CK.S.components.find((c) => c.name === '${TOWER}').ref })`);
  await shows(TOWER);
});

await check('while a slider plays another example opens at once', async () => {
  await p.go();
  await example(TOWER);
  await p.eval("CK.C.play('floors')");
  await sleep(700);
  await example(SHELL);
});

await p.close();
if (failed) { console.log(failed + ' failed'); process.exit(1); }
console.log('All good');
