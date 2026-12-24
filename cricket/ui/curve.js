/* The curve window: one curve_map node, edited without the canvas. */
(function () {
  'use strict';
  const CK = window.CK, $ = (id) => document.getElementById(id);
  const HEAVY = 400; // ms; slower recipes are rebuilt when the point is let go
  let cur = null, widget = null, waiting = false, pending = null, last = 0, size = '';

  const out = (m) => { if (window.sketchup && window.sketchup.cricket) window.sketchup.cricket(JSON.stringify(m)); else setTimeout(() => out(m), 200); };
  const text = (id, s) => { $(id).textContent = s || ''; $(id).hidden = !s; };

  function push(final) {
    if (!final && last > HEAVY) return;
    pending = { t: 'set', points: cur.points, smooth: cur.smooth, final };
    flush();
  }
  // One change at a time; the newest one wins.
  function flush() {
    if (waiting || !pending) return;
    const m = pending;
    pending = null;
    waiting = true;
    if (last > HEAVY) $('busy').textContent = 'Rebuilding…';
    setTimeout(() => out(m), last > HEAVY ? 30 : 0); // lets the text above appear first
  }

  function build() {
    if (!cur) return;
    const r = $('plot').getBoundingClientRect(), w = Math.max(200, Math.floor(r.width)), h = Math.max(90, Math.floor(r.height) - 24);
    if (widget && size === `${w} ${h}`) { widget.set(cur.points, cur.smooth); return; }
    if (widget && widget.busy()) return;
    size = `${w} ${h}`;
    widget = CK.W.curve({
      value: cur.points, smooth: cur.smooth, width: w, height: h, label: cur.label,
      onInput: (v, final) => { cur.points = v; push(!!final); },
      onSmooth: (v) => { cur.smooth = v; widget.set(cur.points, v); push(true); }
    });
    $('plot').replaceChildren(widget.el);
  }

  window.CricketCurve = {
    receive(m) {
      if (m.t === 'curve') {
        if (waiting || pending || (widget && widget.busy())) return; // the person's own change is newer
        cur = { points: m.points, smooth: m.smooth, label: m.label };
        if (!last) last = m.ms == null ? HEAVY + 1 : m.ms; // unknown counts as slow until the first change
        $('label').textContent = m.label;
        $('recipe').textContent = m.recipe;
        text('note', m.note);
        text('error', '');
        build();
      } else if (m.t === 'done') {
        waiting = false;
        if (m.ms != null) last = m.ms;
        $('busy').textContent = '';
        text('error', m.error);
        flush();
      }
    }
  };

  const dark = matchMedia('(prefers-color-scheme: dark)');
  const theme = () => { document.documentElement.dataset.theme = CK.store.get('theme', null) || (dark.matches ? 'dark' : 'light'); };
  theme();
  dark.addEventListener('change', theme);
  new ResizeObserver(build).observe($('plot'));
  out({ t: 'ready' });
})();
