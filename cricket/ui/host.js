/* Talking to the host: SketchUp's HtmlDialog, or tools/dev_server.rb over HTTP. */
(function () {
  'use strict';
  const CK = window.CK;
  const H = (CK.H = { online: null, busySince: 0 });
  const inSketchUp = () => !!(window.sketchup && typeof window.sketchup.cricket === 'function');
  let rev = 0, floor = 0, shown = -1;
  let waiting = null, watchdog = 0;      // the one message whose result has not come yet
  let pending = null, timer = 0, due = 0; // the next one: {t: 'graph'} or {t: 'set', ...}
  const handlers = {};
  H.on = (t, fn) => { handlers[t] = fn; };
  H.kind = () => (inSketchUp() ? 'sketchup' : 'dev');
  H.log = []; // the last messages out, for tests and trouble-shooting

  const setOnline = (v) => { if (H.online !== v) { H.online = v; if (handlers.online) handlers.online(v); } };

  // What saves or uses the model as it is now waits for the last change, or it would work with the one before.
  const AFTER = ['create_copy', 'example', 'cut', 'sheets', 'work_out', 'save_pack', 'bake', 'film', 'press', 'dimension', 'place_handle', 'handles'];
  let held = [];
  const release = () => { if (!held.length || !H.idle()) return; const list = held; held = []; list.forEach(H.send); };
  const drop = () => { if (held.length && handlers.dropped) handlers.dropped(); held = []; };

  H.send = (msg) => {
    if (AFTER.includes(msg.t)) {
      if (msg.ref == null) msg = Object.assign({}, msg, { ref: CK.S.ref });
      if (!H.idle()) { held.push(msg); flush(); return; }
    }
    // Keep diagnostics without retaining up to 200 complete recipe snapshots.
    H.log.push(msg.t === 'graph' ? { t: msg.t, ref: msg.ref, rev: msg.rev, cosmetic: msg.cosmetic } : msg);
    if (H.log.length > 200) H.log.shift();
    if (inSketchUp()) { window.sketchup.cricket(JSON.stringify(msg)); return; }
    if (location.protocol === 'file:') { setOnline(false); if (msg.t === 'ready') setTimeout(() => H.send(msg), 300); return; } // SketchUp may add its side a little later
    fetch('/rpc', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(msg) })
      .then((r) => { if (!r.ok) throw new Error('HTTP ' + r.status); return r.json(); })
      .then((list) => { setOnline(true); [].concat(list).forEach((m) => { try { H.receive(m); } catch (e) { console.error(e); } }); }, () => {
        setOnline(false);
        if (msg.t === 'graph' || msg.t === 'set') { waiting = null; H.queueGraph(false, 1500); }
        else if (msg.t === 'ready') setTimeout(() => H.send(msg), 1500);
      });
  };

  // ---- changes: one at a time, the newest wins ---------------------------------
  H.queueGraph = (cosmetic, delay) => {
    CK.canvasTools?.invalidate();
    CK.recovery?.schedule();
    if (pending && pending.t === 'graph') pending.cosmetic = pending.cosmetic && cosmetic;
    else pending = { t: 'graph', cosmetic: cosmetic && !pending };
    arm(delay != null ? delay : cosmetic ? 300 : 30);
  };
  // SketchUp and this window share one thread: while SketchUp works, a slider under the mouse stands still. So only a recipe that is
  // quick enough follows the mouse. Any other waits until the button is let go. Boxes where changed parts will be ('peek') show
  // meanwhile, but only where they take no time to speak of.
  const LIVE = 50, OFTEN = 100, SMOOTH = 50;
  let cost = 0, calc = 0, down = false, peeking = false, peeked = '', asked = '', open = null;
  const heavy = new Set(); // controls whose boxes take too long: those only show the result
  H.cost = (ms, work) => { if (ms != null) { cost = ms; calc = work || 0; } return cost; };
  const holding = () => down && cost >= OFTEN && !!pending && pending.moving;
  window.addEventListener('pointerdown', () => { down = true; }, true);
  // A blur or lost release can leave the last slider value without a final event.
  const up = () => {
    down = false;
    setTimeout(() => {
      if (down || !pending || !pending.moving) return;
      pending.moving = false;
      if (pending.t === 'set') pending.final = true;
      peeked = '';
      CK.recovery?.schedule();
      arm(0);
    }, 0);
  };
  ['pointerup', 'pointercancel', 'blur'].forEach((t) => window.addEventListener(t, up, true));
  function peek(p) {
    const what = JSON.stringify([p.node, p.input, p.value]);
    if (peeking || waiting || calc > SMOOTH || heavy.has(p.node) || what === peeked || H.kind() !== 'sketchup') return;
    peeking = true;
    peeked = what;
    asked = p.node;
    H.send({ t: 'peek', node: p.node, input: p.input, value: p.value, ref: CK.S.ref });
  }
  H.queueSet = (node, input, value, final) => {
    CK.canvasTools?.invalidate();
    if (final !== false) CK.recovery?.schedule();
    if (pending && pending.t === 'graph') pending.cosmetic = false;
    else if (pending && (pending.node !== node || pending.input !== input)) pending = { t: 'graph', cosmetic: false };
    else pending = { t: 'set', node, input, value, final };
    pending.moving = final === false;
    if (final !== false) { peeked = ''; arm(30); return; }
    if (holding()) { clearTimeout(timer); timer = 0; if (pending.t === 'set') peek(pending); }
    else arm(cost < LIVE ? 30 : Math.min(cost, 200));
  };
  function arm(delay) {
    const at = performance.now() + delay;
    if (timer && due <= at) return;
    clearTimeout(timer);
    due = at;
    timer = setTimeout(() => { timer = 0; flush(); }, delay);
  }
  function flush() {
    if (!pending || waiting || !CK.S.open) return;
    const p = pending;
    pending = null;
    clearTimeout(timer);
    timer = 0;
    rev += 1;
    const msg = p.t === 'graph' ? { t: 'graph', graph: CK.M.data(), rev, ref: CK.S.ref, cosmetic: !!p.cosmetic }
      : { t: 'set', node: p.node, input: p.input, value: p.value, final: !!p.final, rev, ref: CK.S.ref };
    waiting = { rev, at: performance.now(), counts: !msg.cosmetic };
    if (!H.busySince) H.busySince = performance.now();
    clearTimeout(watchdog);
    watchdog = setTimeout(() => {
      if (!waiting) return;
      waiting = null;
      if (handlers.silent) handlers.silent();
      if (pending) flush(); else drop();
    }, 25000);
    H.send(msg);
    if (handlers.busy) handlers.busy(true);
  }
  H.idle = () => !waiting && !pending;
  H.reset = () => { waiting = null; pending = null; peeking = false; clearTimeout(timer); timer = 0; H.busySince = 0; };

  H.receive = (msg) => {
    if (!msg || !msg.t) return;
    setOnline(true);
    if (msg.t === 'graph') {
      H.reset();
      release();
      if (msg.ref !== open) { open = msg.ref; cost = calc = 0; heavy.clear(); }
      rev = Math.max(rev, msg.rev || 0);
      floor = msg.rev == null ? rev : msg.rev;
      shown = -1;
    }
    if (msg.t === 'result') {
      const r = msg.rev == null ? rev : msg.rev;
      const answered = waiting && r >= waiting.rev;
      if (answered) { if (waiting.counts) { cost = performance.now() - waiting.at; calc = msg.ms || 0; } waiting = null; clearTimeout(watchdog); }
      else { cost = Math.max(cost, (msg.stats && msg.stats.total_ms) || msg.ms || 0); calc = Math.max(calc, msg.ms || 0); } // known before the first drag
      const fresh = r >= floor && r >= shown && CK.S.open;
      if (fresh) { shown = r; if (handlers.result) handlers.result(msg); }
      if (answered) {
        if (pending) { if (pending.cosmetic) arm(300); else if (!holding()) flush(); }
        if (!waiting && !pending) H.busySince = 0;
        if (handlers.busy) handlers.busy(!!waiting);
        if (msg.error) drop(); else if (held.length && pending) flush(); else release();
      }
      return;
    }
    if (msg.t === 'peeked') { peeking = false; if ((msg.ms || 0) > SMOOTH) heavy.add(asked); if (holding() && pending.t === 'set') peek(pending); return; }
    if (handlers[msg.t]) handlers[msg.t](msg);
    // SketchUp answers a change it cannot use with an error toast and no result: do not wait for one.
    if (msg.t === 'toast' && msg.level === 'error' && waiting) {
      waiting = null;
      clearTimeout(watchdog);
      if (!pending) H.busySince = 0;
      if (handlers.busy) handlers.busy(false);
      drop();
      flush();
    }
  };
})();
