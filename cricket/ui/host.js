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

  // ---- in a browser only (docs/CONTRACT.md) ------------------------------------
  // There a recipe can be open in two tabs, and an answer can come late or never. So every message says from which tab it is and
  // which edit the canvas is at, and every result says which edit it was made from and which run made it.
  const TAB = (Math.random().toString(36).slice(2) + '0000000000').slice(0, 10);
  const OPENS = ['new', 'open', 'example', 'create_copy', 'open_file', 'take_over']; // these bring another recipe
  let wanted = 0;          // the edit that the canvas is at
  let used = null;         // the last result that was used: {server, run, edit}
  let good = null;         // its edit, as long as its recipe is open
  let moving = false;      // a slider is dragged or plays
  let owner = true;        // false: another tab is at work
  let whole = false;       // a change may be lost: the next message takes the whole recipe along
  let turn = 0;            // goes up with everything that opens a recipe
  const from = new WeakMap(); // what was on the screen when a message was sent
  const place = () => ({ ref: CK.S.open ? CK.S.ref : null, wanted, turn });
  // What goes along with everything that puts another recipe on the screen: after a restart, or when another tab was at work, the
  // server may not have this one, or not its last change.
  const keep = () => (CK.S.open ? { keep: { ref: CK.S.ref, graph: CK.M.data(), changed: good !== wanted } } : {});
  H.takeOver = () => { if (!owner) H.send({ t: 'take_over' }); };
  // While a slider moves an older edit will do, as long as the picture goes forward.
  const usable = (m) => m.ref === CK.S.ref && (!used || used.server !== m.server || m.run > used.run) && (m.edit === wanted || (moving && m.edit > (used ? used.edit : -1)));

  // An answer that brings a whole recipe replaces what is on the screen. Only when that is still what it was when it was asked for:
  // otherwise it would undo an edit, or turn one recipe into another. => the part of the answer that can be used
  function inTime(sent, list) {
    const at = list.findIndex((m) => m.t === 'graph' || m.t === 'exposed'), then = from.get(sent), here = place();
    if (at < 0 || (then.ref === here.ref && then.wanted === here.wanted && then.turn === here.turn)) return list;
    list = list.slice(0, at);
    if (then.turn !== here.turn) return list; // another one was opened since: nobody waits for this
    const text = 'The recipe changed meanwhile. Please do that again';
    if (OPENS.includes(sent.t) && CK.S.open) { whole = true; queue(false, 0); } // the server went on to the other recipe
    if (sent.t === 'script') return [{ t: 'script_bad', text }]; // its window stays, with the code
    return list.concat({ t: 'toast', level: 'error', text });
  }

  function answer(sent, list) {
    const first = list[0] || {};
    const mine = waiting && waiting.msg === sent;
    setOnline(true);
    if (first.t === 'elsewhere') {
      owner = whole = false;
      held = [];
      H.reset();
      clearTimeout(watchdog);
      if (handlers.busy) handlers.busy(false);
      if (handlers.elsewhere) handlers.elsewhere();
    } else {
      if (!owner && (sent.t === 'ready' || sent.t === 'take_over')) { owner = true; if (handlers.here) handlers.here(); }
      inTime(sent, list).forEach((m) => { try { H.receive(m, sent); } catch (e) { console.error(e); } });
      // The server does not have the recipe that is on the screen.
      if (first.t === 'resend' || (sent.t === 'take_over' && CK.S.open && !list.some((m) => m.t === 'graph'))) {
        whole = true;
        if (sent.t === 'work_out' && sent.ref === CK.S.ref) held.push(sent); // of another recipe it would be refused for ever
        queue(false, 0);
      }
      if (mine && waiting && waiting.msg === sent) { waiting = null; clearTimeout(watchdog); next(); }
    }
  }
  function lost(sent) {
    setOnline(false);
    if (sent.t === 'ready') setTimeout(() => H.send(sent), 1500);
    else if (waiting && waiting.msg === sent) { waiting = null; whole = true; queue(false, 1500); }
  }

  // What saves or uses the model as it is now waits for the last change, or it would work with the one before.
  const AFTER = ['create_copy', 'example', 'open_file', 'cut', 'sheets', 'work_out', 'save_pack', 'bake', 'film', 'press', 'dimension', 'place_handle', 'handles'];
  let held = [];
  const release = () => { if (!held.length || !H.idle()) return; const list = held; held = []; list.forEach(H.send); };
  const drop = () => { if (held.length && handlers.dropped) handlers.dropped(); held = []; };

  H.send = (msg) => {
    if (!owner && msg.t !== 'take_over' && !inSketchUp()) return;
    if (OPENS.includes(msg.t) && !inSketchUp() && handlers.opening) handlers.opening(); // a slider that plays would change the old one on and on
    if (AFTER.includes(msg.t)) {
      if (msg.ref == null) msg = Object.assign({}, msg, { ref: CK.S.ref });
      if (!H.idle()) { held.push(msg); flush(); return; }
    }
    // Keep diagnostics without retaining up to 200 complete recipe snapshots.
    H.log.push(msg.t === 'graph' ? { t: msg.t, ref: msg.ref, rev: msg.rev, cosmetic: msg.cosmetic } : msg);
    if (H.log.length > 200) H.log.shift();
    if (inSketchUp()) { window.sketchup.cricket(JSON.stringify(msg)); return; }
    if (location.protocol === 'file:') { setOnline(false); if (msg.t === 'ready') setTimeout(() => H.send(msg), 300); return; } // SketchUp may add its side a little later
    if (OPENS.includes(msg.t)) turn += 1;
    from.set(msg, place());
    fetch('/rpc', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(Object.assign({}, msg, { tab: TAB, edit: wanted }, OPENS.includes(msg.t) ? keep() : {})) })
      .then((r) => { if (!r.ok) throw new Error('HTTP ' + r.status); return r.json(); })
      .then((list) => answer(msg, [].concat(list)), () => lost(msg));
  };

  // ---- changes: one at a time, the newest wins ---------------------------------
  H.queueGraph = (cosmetic, delay) => {
    if (!owner) return;
    if (!cosmetic) wanted += 1;
    queue(cosmetic, delay);
  };
  function queue(cosmetic, delay) {
    CK.canvasTools?.invalidate();
    CK.recovery?.schedule();
    if (pending && pending.t === 'graph') pending.cosmetic = pending.cosmetic && cosmetic;
    else pending = { t: 'graph', cosmetic: cosmetic && !pending };
    arm(delay != null ? delay : cosmetic ? 300 : 30);
  }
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
      if (down) return;
      moving = false;
      if (!pending || !pending.moving) return;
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
    if (!owner) return;
    wanted += 1;
    moving = final === false;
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
    const p = whole && !inSketchUp() ? { t: 'graph', cosmetic: false } : pending;
    whole = false;
    pending = null;
    clearTimeout(timer);
    timer = 0;
    rev += 1;
    const msg = p.t === 'graph' ? { t: 'graph', graph: CK.M.data(), rev, ref: CK.S.ref, cosmetic: !!p.cosmetic }
      : { t: 'set', node: p.node, input: p.input, value: p.value, final: !!p.final, rev, ref: CK.S.ref };
    waiting = { rev, at: performance.now(), counts: !msg.cosmetic, msg };
    if (!H.busySince) H.busySince = performance.now();
    clearTimeout(watchdog);
    watchdog = setTimeout(() => {
      if (!waiting) return;
      waiting = null;
      whole = true;
      if (handlers.silent) handlers.silent();
      if (pending) flush(); else drop();
    }, 25000);
    H.send(msg);
    if (handlers.busy) handlers.busy(true);
  }
  H.idle = () => !waiting && !pending;
  H.reset = () => { waiting = null; pending = null; peeking = false; clearTimeout(timer); timer = 0; H.busySince = 0; moving = false; };
  // What follows when the answer to a change is there.
  function next(failed) {
    if (pending) { if (pending.cosmetic) arm(300); else if (!holding()) flush(); }
    if (!waiting && !pending) H.busySince = 0;
    if (handlers.busy) handlers.busy(!!waiting);
    if (failed) drop(); else if (held.length && pending) flush(); else release();
  }

  // sent: the message that this is an answer to. Only known in a browser.
  H.receive = (msg, sent) => {
    if (!msg || !msg.t) return;
    setOnline(true);
    if (msg.t === 'graph') {
      H.reset();
      release();
      if (msg.ref !== open) { open = msg.ref; cost = calc = 0; heavy.clear(); }
      rev = Math.max(rev, msg.rev || 0);
      floor = msg.rev == null ? rev : msg.rev;
      shown = -1;
      good = null;
    }
    if (msg.t === 'result') {
      const r = msg.rev == null ? rev : msg.rev;
      const byRev = inSketchUp() || msg.run == null;
      const answered = waiting && (byRev ? r >= waiting.rev : waiting.msg === sent);
      if (answered) { if (waiting.counts) { cost = performance.now() - waiting.at; calc = msg.ms || 0; } waiting = null; clearTimeout(watchdog); }
      else { cost = Math.max(cost, (msg.stats && msg.stats.total_ms) || msg.ms || 0); calc = Math.max(calc, msg.ms || 0); } // known before the first drag
      const fresh = CK.S.open && (byRev ? r >= floor && r >= shown : usable(msg));
      if (fresh) {
        shown = r;
        if (!byRev) { used = { server: msg.server, run: msg.run, edit: msg.edit }; good = msg.edit; }
        if (handlers.result) handlers.result(msg);
      }
      if (answered) next(msg.error);
      return;
    }
    if (msg.t === 'peeked') { peeking = false; if ((msg.ms || 0) > SMOOTH) heavy.add(asked); if (holding() && pending.t === 'set') peek(pending); return; }
    if (handlers[msg.t]) handlers[msg.t](msg);
    // SketchUp answers a change it cannot use with an error toast and no result: do not wait for one.
    if (msg.t === 'toast' && msg.level === 'error' && waiting && (!sent || waiting.msg === sent)) {
      waiting = null;
      clearTimeout(watchdog);
      if (!pending) H.busySince = 0;
      if (handlers.busy) handlers.busy(false);
      drop();
      flush();
    }
  };
})();
