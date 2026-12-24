/* Editors used on nodes and in the inspector. Each returns {el, set(value)}.
   onInput(value, final): final is false while something is being dragged. */
(function () {
  'use strict';
  const CK = window.CK;
  const { el, svg, clamp } = CK;
  const W = (CK.W = {});

  const niceStep = (v, int) => {
    if (int) return Math.abs(v) >= 1000 ? 10 : 1;
    const a = Math.abs(v);
    return a >= 1000 ? 10 : a >= 20 ? 1 : a >= 2 ? 0.1 : 0.01;
  };

  // Drag sideways to change, click to type. Sums such as 1200/3 work.
  W.number = (o) => {
    let value = o.value, start = null, moved = false, editing = false;
    const input = el('input', { class: 'num', type: 'text', inputmode: 'decimal', spellcheck: 'false', autocomplete: 'off', 'aria-label': o.label, placeholder: o.placeholder || '–' });
    const show = () => { input.value = CK.num(value); input.classList.toggle('faded', !!o.faded && o.faded()); };
    const lim = (v) => { if (o.min != null) v = Math.max(o.min, v); if (o.max != null) v = Math.min(o.max, v); return o.int ? Math.round(v) : v; };
    const give = (v, final) => { value = v; o.onInput(v, final); };
    const read = () => {
      if (!editing) return;
      if (o.many && o.many(input.value)) { show(); return; }
      const s = CK.sum(input.value);
      if (s == null && input.value.trim() !== '' && input.value !== CK.num(value)) { input.classList.remove('refused'); void input.offsetWidth; input.classList.add('refused'); }
      if (input.value.trim() === '' && o.clear) { value = null; o.clear(); } else if (s != null && lim(s) !== value) give(lim(s), true);
      show();
    };
    const step = () => o.step || niceStep(value || 0, o.int);
    input.addEventListener('pointerdown', (e) => {
      if (e.button || document.activeElement === input) return;
      e.preventDefault();
      start = { x: e.clientX, v: value == null ? 0 : value, id: e.pointerId };
      moved = false;
      input.setPointerCapture(e.pointerId);
    });
    input.addEventListener('pointermove', (e) => {
      if (!start) return;
      const dx = e.clientX - start.x;
      if (!moved && Math.abs(dx) < 4) return;
      if (!moved) { moved = true; document.body.classList.add('scrubbing'); }
      const s = step() * (e.shiftKey ? 10 : 1) * (e.altKey ? 0.1 : 1);
      const v = lim(CK.round(start.v + Math.round(dx / 3) * s, s));
      if (v !== value) { give(v, false); show(); }
    });
    const up = (e) => {
      if (!start) return;
      start = null;
      document.body.classList.remove('scrubbing');
      if (moved) o.onInput(value, true);
      else if (e.type === 'pointerup') { input.focus({ preventScroll: true }); input.select(); }
    };
    input.addEventListener('pointerup', up);
    input.addEventListener('pointercancel', up);
    input.addEventListener('focus', () => { editing = true; input.select(); });
    input.addEventListener('blur', () => { read(); editing = false; });
    input.addEventListener('keydown', (e) => {
      if (e.key === 'Enter') { read(); if (o.enter) o.enter(); else input.select(); }
      else if (e.key === 'Escape') { input.value = CK.num(value); editing = false; input.blur(); if (o.escape) o.escape(); }
      else if (e.key === 'ArrowUp' || e.key === 'ArrowDown') {
        e.preventDefault();
        read();
        const s = step() * (e.shiftKey ? 10 : 1) * (e.altKey ? 0.1 : 1);
        give(lim(CK.round((value || 0) + (e.key === 'ArrowUp' ? s : -s), s)), true);
        show();
        input.select();
      } else return;
      e.stopPropagation();
    });
    show();
    return { el: input, set: (v) => { value = v; if (!(editing && document.activeElement === input) && !start) show(); }, busy: () => !!start };
  };

  W.text = (o) => {
    const input = el(o.lines ? 'textarea' : 'input', { class: 'txt' + (o.mono ? ' mono' : ''), type: o.lines ? null : 'text', rows: o.lines, spellcheck: 'false', autocomplete: 'off', 'aria-label': o.label, placeholder: o.placeholder || '' });
    let value = o.value == null ? '' : String(o.value);
    input.value = value;
    if (o.faded && o.faded()) input.classList.add('faded');
    const read = () => { if (input.value !== value) { value = input.value; o.onInput(value, true); } };
    input.addEventListener('blur', read);
    input.addEventListener('keydown', (e) => {
      if (e.key === 'Enter' && (!o.lines || e.ctrlKey)) { read(); if (o.enter) o.enter(); }
      else if (e.key === 'Escape') { input.value = value; input.blur(); if (o.escape) o.escape(); } else return;
      e.stopPropagation();
    });
    return { el: input, set: (v) => { value = v == null ? '' : String(v); if (document.activeElement !== input) { input.value = value; input.classList.toggle('faded', !!o.faded && o.faded()); } } };
  };

  W.bool = (o) => {
    const b = el('button', { type: 'button', class: 'switch', role: 'switch', 'aria-label': o.label, 'aria-checked': String(!!o.value), onclick: () => { const v = b.getAttribute('aria-checked') !== 'true'; b.setAttribute('aria-checked', String(v)); o.onInput(v, true); } }, el('i'));
    return { el: b, set: (v) => b.setAttribute('aria-checked', String(!!v)) };
  };

  W.select = (o) => {
    const name = (v) => (v === '' ? 'none' : String(v).replace(/_/g, ' '));
    const s = el('select', { class: 'sel', 'aria-label': o.label, onchange: () => o.onInput(o.options.find((x) => String(x) === s.value), true) });
    const set = (v) => {
      s.replaceChildren(...o.options.map((x) => el('option', { value: x, text: name(x) })));
      if (!o.options.some((x) => String(x) === String(v))) s.prepend(el('option', { value: v == null ? '' : v, text: v == null ? '–' : `${v} (missing)` }));
      s.value = v == null ? '' : v;
    };
    set(o.value);
    return { el: s, set, options: (list) => { o.options = list; } };
  };

  // Ready-made choices with a picture: a button that opens all of them side by side.
  const drawing = (path, size) => { const s = CK.svg('svg', { viewBox: '0 0 40 40', width: size, height: size, class: 'pict' + ((path || '').length > 900 ? ' fine' : ''), 'aria-hidden': 'true' }); s.append(CK.svg('path', { d: path || '' })); return s; };
  const upper = (x) => String(x || '').replace(/^[a-z]/, (c) => c.toUpperCase());
  W.gallery = (o) => {
    let value = o.value;
    const b = el('button', { type: 'button', class: 'gal', 'aria-label': o.label, 'aria-haspopup': 'dialog', onclick: () => W.pictures(o.gallery, value, b, (v) => { set(v); o.onInput(v, true); }) });
    const set = (v) => {
      value = v;
      const g = o.gallery.find((x) => x.value === v);
      b.replaceChildren(drawing(g && g.path, 34), el('span', { class: 'gal-name', text: g ? upper(v) : `${v} (missing)` }), CK.icon('right', 11));
      if (g && g.note) b.dataset.tip = g.note; else delete b.dataset.tip;
    };
    set(value);
    return { el: b, set };
  };
  W.pictures = (list, now, anchor, done) => {
    const find = el('input', { class: 'txt', type: 'search', placeholder: 'Search', 'aria-label': 'Search these choices', spellcheck: 'false' });
    const note = el('p', { class: 'gal-note', 'aria-live': 'polite' }), grid = el('div', { class: 'gal-grid' });
    const box = el('div', { class: 'gallery', role: 'dialog', 'aria-label': 'Choose one' }, list.length > 12 && find, grid, note);
    const needs = (g) => (g.asks ? ` Asks for: ${Object.values(g.asks).map((a) => a.label.toLowerCase()).join(', ')}.` : '');
    const tell = (g) => { note.textContent = g ? `${(g.note || upper(g.value)).replace(/\.$/, '')}.${needs(g)}` : ''; };
    const show = () => {
      const q = find.value.trim().toLowerCase().split(/\s+/).filter(Boolean), out = [];
      let group;
      for (const g of list) {
        const all = `${g.value} ${g.group || ''} ${g.note || ''} ${needs(g)}`.toLowerCase();
        if (!q.every((w) => all.includes(w))) continue;
        if (g.group && g.group !== group) { group = g.group; out.push(el('h4', { text: group })); }
        out.push(el('button', { type: 'button', class: 'gal-card' + (g.value === now ? ' on' : ''), 'aria-pressed': String(g.value === now), data: { value: g.value }, onpointerenter: () => tell(g), onfocus: () => tell(g), onclick: () => { CK.closePop(); done(g.value); } }, drawing(g.path, 52), el('span', { text: upper(g.value) })));
      }
      grid.replaceChildren(...(out.length ? out : [el('p', { class: 'dim', text: 'Nothing found. Try another word' })]));
    };
    find.addEventListener('input', () => { show(); tell(list.find((g) => g.value === (grid.querySelector('.gal-card') || { dataset: {} }).dataset.value)); });
    find.addEventListener('keydown', (e) => { if (e.key === 'Enter') { const c = grid.querySelector('.gal-card'); if (c) { e.preventDefault(); c.click(); } } });
    // Arrow keys go to the nearest card that way.
    box.addEventListener('keydown', (e) => {
      const way = { ArrowRight: [1, 0], ArrowLeft: [-1, 0], ArrowDown: [0, 1], ArrowUp: [0, -1] }[e.key], here = document.activeElement;
      e.stopPropagation();
      if (!way || (here === find && !way[1])) return;
      const cards = [...grid.querySelectorAll('.gal-card')], mid = (c) => { const r = c.getBoundingClientRect(); return [r.left + r.width / 2, r.top + r.height / 2]; };
      e.preventDefault();
      if (here === find) { if (cards[0]) cards[0].focus(); return; }
      const [x, y] = mid(here);
      let best = null, least = Infinity;
      for (const c of cards) { const [cx, cy] = mid(c), a = (cx - x) * way[0] + (cy - y) * way[1], s = Math.abs((cx - x) * way[1]) + Math.abs((cy - y) * way[0]); if (a > 4 && a + s * 3 < least) { least = a + s * 3; best = c; } }
      if (best) best.focus(); else if (way[1] < 0 && find.isConnected) find.focus();
    });
    show();
    tell(list.find((g) => g.value === now));
    CK.pop(box, anchor);
    const on = grid.querySelector('.gal-card.on');
    if (on) grid.scrollTop = on.offsetTop - grid.offsetTop - 80;
    (find.isConnected ? find : on || grid.querySelector('.gal-card')).focus({ preventScroll: true });
  };

  W.slider = (o) => {
    let value = o.value, { min, max, step } = o, drag = false;
    const fillBar = el('i', { class: 'fill' }), thumb = el('i', { class: 'thumb' });
    const box = el('div', { class: 'slider', role: 'slider', tabindex: 0, 'aria-label': o.label }, el('i', { class: 'track' }), fillBar, thumb);
    const lo = () => Math.min(min, max), hi = () => Math.max(min, max);
    const snapTo = (v) => { v = clamp(v, lo(), hi()); if (step > 0) v = clamp(+(lo() + Math.round((v - lo()) / step) * step).toFixed(Math.max(CK.decimals(step), CK.decimals(lo()))), lo(), hi()); return v; };
    const show = () => {
      const t = hi() > lo() ? (clamp(value, lo(), hi()) - lo()) / (hi() - lo()) : 0;
      fillBar.style.width = thumb.style.left = t * 100 + '%';
      box.setAttribute('aria-valuenow', value);
      box.setAttribute('aria-valuemin', lo());
      box.setAttribute('aria-valuemax', hi());
    };
    const at = (e) => { const r = box.getBoundingClientRect(); return snapTo(lo() + (hi() - lo()) * clamp((e.clientX - r.left) / r.width, 0, 1)); };
    const give = (v, final) => { const changed = v !== value; value = v; show(); if (changed || final) o.onInput(v, final); };
    box.addEventListener('pointerdown', (e) => { if (e.button) return; e.preventDefault(); box.focus({ preventScroll: true }); box.setPointerCapture(e.pointerId); drag = true; box.classList.add('live'); give(at(e), false); });
    box.addEventListener('pointermove', (e) => { if (drag) give(at(e), false); });
    const up = () => { if (!drag) return; drag = false; box.classList.remove('live'); o.onInput(value, true); };
    box.addEventListener('pointerup', up);
    box.addEventListener('pointercancel', up);
    box.addEventListener('keydown', (e) => {
      const s = (step > 0 ? step : (hi() - lo()) / 100) * (e.shiftKey ? 10 : 1);
      const v = { ArrowRight: value + s, ArrowUp: value + s, ArrowLeft: value - s, ArrowDown: value - s, Home: lo(), End: hi(), PageUp: value + s * 10, PageDown: value - s * 10 }[e.key];
      if (v == null) return;
      e.preventDefault();
      e.stopPropagation();
      give(snapTo(v), true);
    });
    show();
    return { el: box, set: (v, range) => { value = v; if (range) ({ min, max, step } = range); if (!drag) show(); }, busy: () => drag };
  };

  // ---- two numbers at once: a square with a knob ----------------------------------------------
  W.pad = (o) => {
    let value = o.value, drag = false;
    const knob = el('i', { class: 'knob' }), across = el('i', { class: 'across' }), up = el('i', { class: 'up' }), says = el('span', { class: 'says' });
    const box = el('div', { class: 'pad', tabindex: 0, role: 'group', 'aria-label': `${o.label}. Arrow keys move the knob` }, across, up, knob);
    const ends = () => { const [a, b, c, d, step] = o.range(); return { x: [a, b], y: [c, d], step }; };
    const part = (v, [a, b]) => (a === b ? 0 : clamp((v - a) / (b - a), 0, 1));
    const fit = (v, [a, b], step) => { if (step > 0) v = +(a + Math.round((v - a) / step) * step).toFixed(Math.max(CK.decimals(step), CK.decimals(a))); return +clamp(v, Math.min(a, b), Math.max(a, b)).toFixed(6); };
    const show = () => {
      const r = ends(), x = part(value[0], r.x) * 100 + '%', y = 100 - part(value[1], r.y) * 100 + '%';
      knob.style.left = up.style.left = x;
      knob.style.top = across.style.top = y;
      says.textContent = `${CK.num(value[0])}, ${CK.num(value[1])}`;
    };
    const give = (v, final) => { const changed = v[0] !== value[0] || v[1] !== value[1]; value = v; show(); if (changed || final) o.onInput(v, final); };
    const at = (e) => { const q = box.getBoundingClientRect(), r = ends(); return [fit(r.x[0] + (r.x[1] - r.x[0]) * clamp((e.clientX - q.left) / q.width, 0, 1), r.x, r.step), fit(r.y[1] + (r.y[0] - r.y[1]) * clamp((e.clientY - q.top) / q.height, 0, 1), r.y, r.step)]; };
    box.addEventListener('pointerdown', (e) => { if (e.button) return; e.preventDefault(); e.stopPropagation(); box.focus({ preventScroll: true }); box.setPointerCapture(e.pointerId); drag = true; give(at(e), false); });
    box.addEventListener('pointermove', (e) => { if (drag) give(at(e), false); });
    const end = () => { if (drag) { drag = false; o.onInput(value, true); } };
    box.addEventListener('pointerup', end);
    box.addEventListener('pointercancel', end);
    box.addEventListener('keydown', (e) => {
      const d = { ArrowRight: [1, 0], ArrowLeft: [-1, 0], ArrowUp: [0, 1], ArrowDown: [0, -1] }[e.key], r = ends();
      if (!d) return;
      e.preventDefault(); e.stopPropagation();
      const s = (k) => (r.step > 0 ? r.step : Math.abs(k[1] - k[0]) / 100) * (e.shiftKey ? 10 : 1);
      give([fit(value[0] + d[0] * s(r.x), r.x, r.step), fit(value[1] + d[1] * s(r.y), r.y, r.step)], true);
    });
    show();
    return { el: el('div', { class: 'padbox' }, box, says), set: (v) => { if (!drag) { value = Array.isArray(v) && v.length === 2 ? v : [0, 0]; show(); } }, busy: () => drag };
  };

  // ---- colour ------------------------------------------------------------------------
  const HEX = /^#?([0-9a-f]{3}|[0-9a-f]{6})$/i;
  const hex6 = (s) => { const m = HEX.exec(String(s || '').trim()); if (!m) return null; const h = m[1].toLowerCase(); return '#' + (h.length === 3 ? [...h].map((c) => c + c).join('') : h); };
  const rgb = (h) => [1, 3, 5].map((i) => parseInt(h.slice(i, i + 2), 16));
  const toHsv = (h) => {
    const [r, g, b] = rgb(h).map((x) => x / 255), mx = Math.max(r, g, b), d = mx - Math.min(r, g, b);
    const hue = !d ? 0 : mx === r ? ((g - b) / d + 6) % 6 : mx === g ? (b - r) / d + 2 : (r - g) / d + 4;
    return [hue * 60, mx ? d / mx : 0, mx];
  };
  const fromHsv = ([h, s, v]) => '#' + [5, 3, 1].map((n) => { const k = (n + h / 60) % 6; return Math.round(255 * (v - v * s * Math.max(0, Math.min(k, 4 - k, 1)))).toString(16).padStart(2, '0'); }).join('');
  const PRESETS = ['#f4f1ea', '#c9c5bb', '#8b8d8a', '#3b3f41', '#c8a26a', '#8a5a34', '#a4452f', '#d98032', '#e3c04b', '#6f8f4e', '#2f7f79', '#3f6fa8'];
  W.hex = hex6;

  W.color = (o) => {
    let value = o.value || '';
    const chip = el('i', { class: 'chip' }), name = el('span', { class: 'chip-name' });
    const b = el('button', { type: 'button', class: 'colour' + (o.wide ? ' wide' : ''), 'aria-label': `${o.label}: choose a colour`, onclick: () => pick(b) }, chip, o.wide && name);
    const show = () => {
      const h = hex6(value);
      chip.style.background = h || '';
      chip.className = 'chip' + (h ? '' : value ? ' material' : ' none');
      name.textContent = value || 'none';
    };
    const give = (v, final) => { value = v; show(); o.onInput(v, final); };
    function pick(anchor) {
      let hsv = toHsv(hex6(value) || '#c8a26a');
      const knob = el('i'), sv = el('div', { class: 'sv', tabindex: 0, role: 'slider', 'aria-label': 'Strength and brightness' }, knob);
      const hk = el('i'), hue = el('div', { class: 'hue', tabindex: 0, role: 'slider', 'aria-label': 'Hue' }, hk);
      const field = W.text({ label: 'Colour code or material name', value, placeholder: '#rrggbb or a material name', onInput: (v) => { const h = hex6(v); if (h) hsv = toHsv(h); give(h || v.trim(), true); draw(); }, enter: () => CK.closePop() });
      const draw = () => {
        sv.style.background = `linear-gradient(#0000,#000),linear-gradient(90deg,#fff,hsl(${hsv[0]} 100% 50%))`;
        knob.style.left = hsv[1] * 100 + '%'; knob.style.top = (1 - hsv[2]) * 100 + '%'; hk.style.left = hsv[0] / 3.6 + '%';
        field.set(value);
        sv.setAttribute('aria-valuetext', value); hue.setAttribute('aria-valuenow', Math.round(hsv[0]));
      };
      const dragOn = (box, move) => {
        let on = false;
        const go = (e, final) => { const r = box.getBoundingClientRect(); move(clamp((e.clientX - r.left) / r.width, 0, 1), clamp((e.clientY - r.top) / r.height, 0, 1)); give(fromHsv(hsv), final); draw(); };
        box.addEventListener('pointerdown', (e) => { on = true; box.setPointerCapture(e.pointerId); go(e, false); });
        box.addEventListener('pointermove', (e) => on && go(e, false));
        box.addEventListener('pointerup', (e) => { if (on) { on = false; go(e, true); } });
      };
      dragOn(sv, (x, y) => { hsv = [hsv[0], x, 1 - y]; });
      dragOn(hue, (x) => { hsv = [Math.min(359.9, x * 360), hsv[1] || 0.6, hsv[2] || 0.8]; });
      const keys = (box, fn) => box.addEventListener('keydown', (e) => { const d = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, 1], ArrowDown: [0, -1] }[e.key]; if (!d) return; e.preventDefault(); fn(d); give(fromHsv(hsv), true); draw(); });
      keys(sv, (d) => { hsv = [hsv[0], clamp(hsv[1] + d[0] * 0.04, 0, 1), clamp(hsv[2] + d[1] * 0.04, 0, 1)]; });
      keys(hue, (d) => { hsv = [(hsv[0] + (d[0] + d[1]) * 5 + 360) % 360, hsv[1], hsv[2]]; });
      const sw = el('div', { class: 'presets' }, PRESETS.map((c) => el('button', { type: 'button', 'aria-label': c, style: { background: c }, onclick: () => { hsv = toHsv(c); give(c, true); draw(); } })));
      CK.pop(el('div', { class: 'picker', role: 'dialog', 'aria-label': 'Choose a colour' }, sv, hue, sw, field.el), anchor);
      draw();
      sv.focus({ preventScroll: true });
    }
    show();
    return { el: b, set: (v) => { value = v || ''; show(); } };
  };

  // ---- three numbers ------------------------------------------------------------------
  const triple = (v) => {
    if (Array.isArray(v) && v.length === 3 && v.every((x) => typeof x === 'number')) return v;
    const m = typeof v === 'string' && v.match(/-?[\d.]+(e-?\d+)?/gi);
    return m && m.length === 3 ? m.map(Number) : null;
  };
  W.triple = triple;
  // "6000, 0, 0" typed or pasted into one of the three boxes fills them all. Commas may be decimal when spaces or ; part the numbers.
  const three = (text) => {
    const s = String(text).trim().replace(/^[[(]\s*(.*?)\s*[\])]$/, '$1');
    for (const by of [/\s*;\s*|\s*,\s+|\s+/, /\s*[,;]\s*/]) {
      const n = s.split(by).map(CK.sum);
      if (n.length === 3 && n.every((x) => x != null)) return n;
    }
    return null;
  };
  W.xyz = (o) => {
    let v = triple(o.value);
    const parts = ['X', 'Y', 'Z'].map((a, i) => W.number({ value: v ? v[i] : null, label: `${o.label} ${a}`, faded: o.faded, many: (text) => { const t = three(text); if (!t) return false; v = t; parts.forEach((p, k) => p.set(t[k])); o.onInput(v, true); return true; }, placeholder: a.toLowerCase(), onInput: (n, final) => { v = (v || [0, 0, 0]).slice(); v[i] = n; o.onInput(v, final); } }));
    return { el: el('div', { class: 'xyz' }, parts.map((p) => p.el)), set: (x) => { v = triple(x); parts.forEach((p, i) => p.set(v ? v[i] : null)); } };
  };

  // ---- lists and other plain data, typed as text -----------------------------------------
  // A level plane reads as its origin: 0, 0, 0
  const level = (v) => v && Array.isArray(v.origin) && Object.keys(v).every((k) => k === 'origin' || (k === 'normal' && String(v.normal) === '0,0,1'));
  const showData = (v) => (v == null ? '' : level(v) ? v.origin.join(', ') : Array.isArray(v) && v.every((x) => typeof x !== 'object') ? v.join(', ') : typeof v === 'object' ? JSON.stringify(v) : String(v));
  const readData = (s, type) => {
    s = s.trim();
    if (!s) return null;
    if (/^[[{]/.test(s)) { try { return JSON.parse(s); } catch (e) { throw new Error('This list is not complete. Check the brackets and commas'); } }
    const items = s.split(/\s*[,;\n]\s*/).filter((x) => x !== '');
    const one = (x) => { if (type === 'text' || type === 'color') return x; if (/^(true|yes|on)$/i.test(x)) return true; if (/^(false|no|off)$/i.test(x)) return false; const n = CK.sum(x); if (n != null) return n; if (type === 'any') return x; throw new Error(`"${x}" is not a number`); };
    if ((type === 'point' || type === 'vector') && items.length === 3) return items.map(one);
    return items.length === 1 && type === 'any' ? one(items[0]) : items.map(one);
  };
  W.showData = showData;
  W.data = (o) => {
    const t = W.text({ label: o.label, value: showData(o.value), faded: o.faded, lines: o.lines, placeholder: o.placeholder || '1, 2, 3', enter: o.enter,
      onInput: (s) => { try { const v = readData(s, o.type); t.el.removeAttribute('aria-invalid'); o.onInput(v, true); } catch (e) { t.el.setAttribute('aria-invalid', 'true'); CK.toast(e.message, 'error'); } } });
    return { el: t.el, set: (v) => t.set(showData(v)) };
  };

  // ---- a curve drawn with points ------------------------------------------------------------
  // The same smooth curve as Cricket.monotone in nodes/controls.rb.
  const curveAt = (pts, x, smooth) => {
    const p = pts.slice().sort((a, b) => a[0] - b[0]).filter((q, i, a) => !i || q[0] !== a[i - 1][0]);
    if (x <= p[0][0]) return p[0][1];
    if (x >= p[p.length - 1][0]) return p[p.length - 1][1];
    const k = p.findIndex((q, i) => i && x <= q[0]) - 1, [x0, y0] = p[k], [x1, y1] = p[k + 1], h = x1 - x0, t = (x - x0) / h;
    if (!smooth || p.length < 3) return y0 + (y1 - y0) * t;
    const d = p.slice(1).map((q, i) => (q[1] - p[i][1]) / (q[0] - p[i][0]));
    const m = p.map((q, i) => (i === 0 ? d[0] : i === d.length ? d[i - 1] : d[i - 1] * d[i] <= 0 ? 0 : (2 * d[i - 1] * d[i]) / (d[i - 1] + d[i])));
    return y0 * (2 * t ** 3 - 3 * t * t + 1) + h * m[k] * (t ** 3 - 2 * t * t + t) + y1 * (3 * t * t - 2 * t ** 3) + h * m[k + 1] * (t ** 3 - t * t);
  };
  W.curveAt = curveAt;
  const SHAPES = { 'Straight': [[0, 0], [1, 1]], 'Ease in and out': [[0, 0], [0.25, 0.08], [0.75, 0.92], [1, 1]], 'Bell': [[0, 0], [0.5, 1], [1, 0]], 'Dip': [[0, 1], [0.5, 0], [1, 1]], 'Wave': [[0, 0.5], [0.25, 1], [0.75, 0], [1, 0.5]], 'Vase': [[0, 0.55], [0.3, 1], [0.72, 0.25], [1, 0.5]] };
  W.curve = (o) => {
    let pts = o.value.map((p) => p.slice()), smooth = o.smooth, drag = -1, focus = -1;
    const w = o.width, h = o.height || 104, pad = 9;
    const X = (x) => pad + x * (w - pad * 2), Y = (y) => h - pad - y * (h - pad * 2);
    const line = svg('path', { class: 'line' }), area = svg('path', { class: 'area' }), dots = svg('g');
    const grid = svg('path', { class: 'grid', d: [0, 0.25, 0.5, 0.75, 1].map((t) => `M${X(t)} ${Y(0)}V${Y(1)}M${X(0)} ${Y(t)}H${X(1)}`).join('') });
    const box = svg('svg', { class: 'curve', width: w, height: h, viewBox: `0 0 ${w} ${h}`, role: 'group', 'aria-label': `${o.label}. Click to add a point, double-click a point to remove it` }, grid, area, line, dots);
    const give = (final) => { draw(); o.onInput(pts.map((p) => [CK.round(p[0], 0.001), CK.round(p[1], 0.001)]), final); };
    const drop = (i) => { if (pts.length > 2) { pts.splice(i, 1); give(true); } else CK.toast('A curve needs at least two points'); };
    function draw() {
      let d = '';
      for (let i = 0; i <= 80; i++) d += `${i ? 'L' : 'M'}${X(i / 80).toFixed(1)} ${Y(curveAt(pts, i / 80, smooth)).toFixed(1)}`;
      line.setAttribute('d', d);
      area.setAttribute('d', `${d}L${X(1)} ${Y(0)}L${X(0)} ${Y(0)}Z`);
      while (dots.children.length > pts.length) dots.lastChild.remove();
      while (dots.children.length < pts.length) dots.append(svg('g', { class: 'pt', tabindex: 0, role: 'slider' }, svg('circle', { r: 11, class: 'hit' }), svg('circle', { r: 4 })));
      pts.forEach((p, i) => {
        const g = dots.children[i];
        g.setAttribute('transform', `translate(${X(p[0])} ${Y(p[1])})`);
        g.setAttribute('aria-label', `Point ${i + 1}`);
        g.setAttribute('aria-valuetext', `${CK.num(CK.round(p[0], 0.01))} across, ${CK.num(CK.round(p[1], 0.01))} up`);
        g.classList.toggle('on', i === drag);
      });
    }
    const where = (e) => { const r = box.getBoundingClientRect(), k = w / r.width; const s = e.shiftKey ? 0.05 : 0.001; return [((e.clientX - r.left) * k - pad) / (w - pad * 2), 1 - ((e.clientY - r.top) * k - pad) / (h - pad * 2)].map((v) => CK.round(Math.round(clamp(v, 0, 1) / s) * s, s)); };
    const index = (t) => { const g = t.closest('.pt'); return g ? [...dots.children].indexOf(g) : -1; };
    box.addEventListener('pointerdown', (e) => {
      if (e.button) return;
      e.preventDefault();
      drag = index(e.target);
      if (drag < 0) { const p = where(e); pts.push(p); pts.sort((a, b) => a[0] - b[0]); drag = pts.indexOf(p); give(false); }
      draw();
      dots.children[drag].focus({ preventScroll: true });
      box.setPointerCapture(e.pointerId);
    });
    box.addEventListener('pointermove', (e) => {
      if (drag < 0) return;
      const p = where(e);
      const lo = drag ? pts[drag - 1][0] + 0.005 : 0, hi = drag < pts.length - 1 ? pts[drag + 1][0] - 0.005 : 1;
      p[0] = clamp(p[0], lo, hi);
      if (p[0] !== pts[drag][0] || p[1] !== pts[drag][1]) { pts[drag] = p; give(false); }
    });
    const up = () => { if (drag >= 0) { drag = -1; give(true); } };
    box.addEventListener('pointerup', up);
    box.addEventListener('pointercancel', up);
    box.addEventListener('dblclick', (e) => { e.stopPropagation(); const hit = nearest(where(e)); if (hit >= 0 && focus === hit) drop(hit); });
    // A double-click on empty curve adds a point with its first click; only remove one that was there before.
    box.addEventListener('pointerdown', (e) => { focus = e.detail > 1 ? focus : index(e.target); }, true);
    const nearest = (p) => pts.findIndex((q) => Math.hypot((q[0] - p[0]) * w, (q[1] - p[1]) * h) < 12);
    box.addEventListener('contextmenu', (e) => { const i = index(e.target); e.preventDefault(); e.stopPropagation(); if (i >= 0) drop(i); });
    box.addEventListener('keydown', (e) => {
      const i = index(e.target);
      if (i < 0) return;
      const s = e.shiftKey ? 0.1 : 0.01, d = { ArrowLeft: [-s, 0], ArrowRight: [s, 0], ArrowUp: [0, s], ArrowDown: [0, -s] }[e.key];
      if (d) { const lo = i ? pts[i - 1][0] + 0.005 : 0, hi = i < pts.length - 1 ? pts[i + 1][0] - 0.005 : 1; pts[i] = [clamp(pts[i][0] + d[0], lo, hi), clamp(pts[i][1] + d[1], 0, 1)]; give(true); } else if (e.key === 'Delete' || e.key === 'Backspace') drop(i); else return;
      e.preventDefault();
      e.stopPropagation();
    });
    const shapes = el('button', { type: 'button', class: 'link', text: 'Shapes', onclick: () => CK.menu(Object.keys(SHAPES).map((k) => ({ label: k, run: () => { pts = SHAPES[k].map((p) => p.slice()); give(true); } })), shapes) });
    const round = el('button', { type: 'button', class: 'link', 'aria-pressed': String(!!smooth), text: smooth ? 'Smooth' : 'Straight', onclick: () => o.onSmooth(!smooth) });
    draw();
    return {
      el: el('div', { class: 'curve-box' }, box, el('div', { class: 'curve-foot' }, shapes, round)),
      set: (v, sm) => { if (drag >= 0) return; pts = v.map((p) => p.slice()); smooth = sm; round.textContent = sm ? 'Smooth' : 'Straight'; round.setAttribute('aria-pressed', String(!!sm)); draw(); }, busy: () => drag >= 0
    };
  };

  // ---- which editor suits an input ----------------------------------------------------------
  const NO_EDITOR = ['geometry', 'curve', 'surface', 'mesh', 'field', 'transform'];
  W.kind = (port, value) => {
    const v = value === undefined ? port.default : value, item = !port.access || port.access === 'item';
    if (NO_EDITOR.includes(port.type) && v == null) return null;
    if (NO_EDITOR.includes(port.type) && Array.isArray(v) && !v.length) return null;
    if (port.type === 'point' || port.type === 'vector') return item && (v == null || triple(v)) ? 'xyz' : 'data';
    if (!item || Array.isArray(v) || (v && typeof v === 'object')) return 'data';
    if (port.gallery) return 'gallery';
    if (port.options) return 'select';
    return { number: 'num', int: 'num', bool: 'bool', text: 'text', color: 'color' }[port.type] || 'data';
  };
  W.width = (kind, port) => (/^(formula|expression)$/.test(port.name) ? 140 : port.type === 'any' ? 56 : { num: 56, bool: 28, text: 84, color: 22, xyz: 118, data: 84,
    select: Math.min(112, 26 + Math.max(...(port.options || ['']).map((x) => CK.textW(String(x || 'none').replace(/_/g, ' '), '12px "Segoe UI"')))) }[kind] || 0);

  // o: {port, value (undefined = default), onInput, clear, label}
  W.make = (o) => {
    const p = o.port, kind = W.kind(p, o.value);
    let set = o.value !== undefined;
    const base = { label: o.label || p.label, value: set ? o.value : p.default, faded: () => !set, onInput: (v, final) => { set = v != null; o.onInput(v, final); }, clear: o.clear, enter: o.enter, escape: o.escape };
    let w;
    if (kind === 'num') w = W.number(Object.assign(base, { min: p.min, max: p.max, step: p.step, int: p.type === 'int' }));
    else if (kind === 'bool') w = W.bool(base);
    else if (kind === 'gallery') w = W.gallery(Object.assign(base, { gallery: p.gallery }));
    else if (kind === 'select') w = W.select(Object.assign(base, { options: p.options }));
    else if (kind === 'color') w = W.color(Object.assign(base, { wide: o.wide }));
    else if (kind === 'xyz') w = W.xyz(base);
    else if (kind === 'text') w = W.text(Object.assign(base, { lines: o.wide && /formula|expression/.test(p.name) ? 2 : 0, mono: /formula|expression/.test(p.name) }));
    else if (kind === 'data') w = W.data(Object.assign(base, { type: p.type, lines: o.wide ? 2 : 0, placeholder: p.type === 'any' ? '–' : p.type === 'point' ? '[[0,0,0], …]' : p.type === 'text' ? 'a, b, c' : '1, 2, 3' }));
    else return null;
    w.el.classList.add('ed-' + kind);
    return { el: w.el, kind, busy: w.busy, set: (v) => { set = v !== undefined; w.set(set ? v : p.default); } };
  };
})();
