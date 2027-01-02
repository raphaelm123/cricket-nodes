// Starts the dev server and a hidden Edge or Chrome with its own empty profile, and drives the page.
import { spawn } from 'node:child_process';
import { existsSync, mkdtempSync, rmSync, writeFileSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..');
const BROWSERS = [process.env.CRICKET_BROWSER, 'C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe', 'C:/Program Files/Microsoft/Edge/Application/msedge.exe',
  'C:/Program Files/Google/Chrome/Application/chrome.exe', '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome', '/usr/bin/google-chrome', '/usr/bin/chromium'];
export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

export async function open({ width = 1440, height = 900, query = '', fixtures = 'test/fixtures' } = {}) {
  const profile = mkdtempSync(join(tmpdir(), 'cricket-ui-'));
  const start = (at) => spawn('ruby', [join(ROOT, 'tools/dev_server.rb'), at, join(ROOT, fixtures)], { stdio: ['ignore', 'pipe', 'inherit'], env: Object.assign({}, process.env, { CRICKET_NODES: join(profile, 'my_nodes') }) }); // never the person's own nodes
  const ready = () => new Promise((ok, bad) => { server.stdout.on('data', (d) => { const m = /http:\S+/.exec(String(d)); if (m) ok(m[0]); }); server.on('exit', () => bad(new Error('The dev server stopped'))); });
  let server = start('0');
  const base = await ready();
  const exe = BROWSERS.find((b) => b && existsSync(b));
  if (!exe) throw new Error('No Edge or Chrome found. Set CRICKET_BROWSER');
  const browser = spawn(exe, ['--headless=new', '--remote-debugging-port=0', `--user-data-dir=${profile}`, '--no-first-run', '--no-default-browser-check', '--disable-extensions', '--disable-sync', '--hide-scrollbars', `--window-size=${width},${height}`, 'about:blank'], { stdio: 'ignore' });
  let port;
  for (let i = 0; i < 100 && !port; i++) { await sleep(100); try { port = readFileSync(join(profile, 'DevToolsActivePort'), 'utf8').split('\n')[0]; } catch { /* not yet */ } }
  const targets = await (await fetch(`http://127.0.0.1:${port}/json`)).json();
  const ws = new WebSocket(targets.find((t) => t.type === 'page').webSocketDebuggerUrl);
  await new Promise((r) => { ws.onopen = r; });
  let n = 0;
  const wait = new Map(), errors = [];
  ws.onmessage = (e) => {
    const m = JSON.parse(e.data);
    if (m.id) { const w = wait.get(m.id); wait.delete(m.id); if (m.error) w[1](new Error(m.error.message)); else w[0](m.result); }
    if (m.method === 'Runtime.exceptionThrown') errors.push(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text);
    if (m.method === 'Runtime.consoleAPICalled' && m.params.type === 'error') errors.push(m.params.args.map((a) => a.value || a.description).join(' '));
  };
  const cdp = (method, params = {}) => new Promise((a, b) => { wait.set(++n, [a, b]); ws.send(JSON.stringify({ id: n, method, params })); });
  await cdp('Page.enable');
  await cdp('Runtime.enable');
  await cdp('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 1, mobile: false });

  const p = { cdp, errors, base };
  p.eval = async (code) => {
    const r = await cdp('Runtime.evaluate', { expression: code, awaitPromise: true, returnByValue: true });
    if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description || r.exceptionDetails.text);
    return r.result.value;
  };
  p.until = async (code, what = code, ms = 8000) => { const t = Date.now(); while (Date.now() - t < ms) { if (await p.eval(code)) return; await sleep(30); } throw new Error('Timed out waiting for: ' + what); };
  p.idle = () => p.until('CK.H.idle() && !CK.V.busy()', 'the page to settle');
  p.base = base;
  p.go = async (q = query) => { await cdp('Page.navigate', { url: base + q }); await p.until('window.CK && CK.S && CK.S.specs.size > 0', 'the page to load'); };
  p.size = (w, h, scale = 1) => cdp('Emulation.setDeviceMetricsOverride', { width: w, height: h, deviceScaleFactor: scale, mobile: false });
  p.shot = async (file, clip) => { await sleep(60); const r = await cdp('Page.captureScreenshot', { format: 'png', ...(clip ? { clip: { ...clip, scale: 1 } } : {}) }); writeFileSync(file, Buffer.from(r.data, 'base64')); };
  let mods = 0, at = [0, 0], held = 'none';
  const mouse = (type, x, y, o = {}) => { at = [x, y]; return cdp('Input.dispatchMouseEvent', { type, x, y, modifiers: mods, button: o.button || (type === 'mouseMoved' ? held : 'left'), buttons: { none: 0, left: 1, right: 2, middle: 4 }[held], clickCount: o.count || (type === 'mouseMoved' ? 0 : 1), ...o.more }); };
  p.move = (x, y) => mouse('mouseMoved', x, y);
  p.down = (x, y, button = 'left', count = 1) => { held = button; return mouse('mousePressed', x, y, { button, count }); };
  p.up = (button = 'left', count = 1) => { held = 'none'; return mouse('mouseReleased', at[0], at[1], { button, count }); };
  p.click = async (x, y, button = 'left') => { await p.move(x, y); await p.down(x, y, button); await p.up(button); };
  p.double = async (x, y) => { await p.click(x, y); await p.down(x, y, 'left', 2); await p.up('left', 2); };
  p.drag = async (a, b, { steps = 8, button = 'left', hold = false } = {}) => { await p.move(...a); await p.down(...a, button); for (let i = 1; i <= steps; i++) { await p.move(a[0] + ((b[0] - a[0]) * i) / steps, a[1] + ((b[1] - a[1]) * i) / steps); await sleep(8); } if (!hold) await p.up(button); };
  p.wheel = (x, y, dy) => cdp('Input.dispatchMouseEvent', { type: 'mouseWheel', x, y, deltaX: 0, deltaY: dy, modifiers: mods });
  const CODES = { Enter: 13, Escape: 27, Tab: 9, Delete: 46, Backspace: 8, Home: 36, End: 35, ArrowUp: 38, ArrowDown: 40, ArrowLeft: 37, ArrowRight: 39, F2: 113, F6: 117, ' ': 32 };
  p.key = async (key, { ctrl, shift, alt } = {}) => {
    const m = (alt ? 1 : 0) | (ctrl ? 2 : 0) | (shift ? 8 : 0), code = CODES[key] || (/^[a-z0-9]$/i.test(key) ? key.toUpperCase().charCodeAt(0) : 0); // '.' must not look like Delete
    const text = ctrl || alt ? undefined : key.length === 1 ? key : key === 'Enter' ? '\r' : undefined;
    await cdp('Input.dispatchKeyEvent', { type: text ? 'keyDown' : 'rawKeyDown', key, code: key.length === 1 && /[a-z]/i.test(key) ? 'Key' + key.toUpperCase() : key, windowsVirtualKeyCode: code, modifiers: m, text });
    await cdp('Input.dispatchKeyEvent', { type: 'keyUp', key, windowsVirtualKeyCode: code, modifiers: m });
  };
  // Copy, cut and paste as page events, so the real clipboard of this computer is left alone.
  let held_text = '';
  p.clip = async (kind) => { held_text = await p.eval(`(() => { const d = new DataTransfer(); d.setData('text/plain', ${JSON.stringify(held_text)}); document.dispatchEvent(new ClipboardEvent('${kind}', { clipboardData: d, cancelable: true })); return d.getData('text/plain'); })()`); };
  p.type = async (text) => { for (const c of text) await p.key(c); };
  p.hold = (m) => { mods = (m?.alt ? 1 : 0) | (m?.ctrl ? 2 : 0) | (m?.shift ? 8 : 0); };
  // Middle of an element in window coordinates
  p.at = async (sel) => { const r = await p.eval(`(() => { const e = document.querySelector(${JSON.stringify(sel)}); if (!e) return null; const r = e.getBoundingClientRect(); return [r.left + r.width / 2, r.top + r.height / 2]; })()`); if (!r) throw new Error('Nothing matches ' + sel); return r; };
  // The dev server stops, and comes back at the same address without knowing anything.
  p.serverStop = () => new Promise((r) => { server.on('exit', r); server.kill(); });
  p.serverStart = async () => { server = start(new URL(base).port); await ready(); };
  p.close = async () => {
    try { await cdp('Browser.close'); } catch { /* already gone */ }
    ws.close();
    server.kill();
    await new Promise((r) => { if (browser.exitCode != null) r(); else { browser.on('exit', r); setTimeout(() => { browser.kill(); r(); }, 3000); } });
    for (let i = 0; i < 10; i++) { try { rmSync(profile, { recursive: true, force: true }); break; } catch { await sleep(200); } }
  };
  return p;
}
