/* The canvas: draws nodes, wires and groups, and turns mouse moves into edits. */
(function () {
  'use strict';
  const CK = window.CK;
  const { el, svg, S, M, W, H, clamp } = CK;
  const V = (CK.V = { x: 0, y: 0, z: 1, nodes: new Map(), wires: new Map() });
  const MIN = 0.12, MAX = 3;
  let stage, world, groupLayer, wireLayer, nodeLayer, over, marquee, hint, rect;
  let act = null, space = false, mouse = { x: 0, y: 0 };

  // ---- view ---------------------------------------------------------------------
  let calm = 0;
  const varied = {};
  const vary = (e, name, v) => { if (varied[name] !== v) { varied[name] = v; e.style.setProperty(name, v); } };
  function applyView() {
    world.style.transform = `translate(${V.x}px,${V.y}px) scale(${V.z})`;
    cull();
    const s = stage.style, minor = 24 * V.z, major = 120 * V.z;
    // Plain properties, not variables: a changed variable makes the browser restyle every node.
    s.backgroundPosition = `${V.x}px ${V.y}px`;
    s.backgroundSize = `${major}px ${major}px, ${major}px ${major}px, ${minor}px ${minor}px, ${minor}px ${minor}px`;
    stage.classList.toggle('sparse', minor < 11);
    stage.classList.toggle('far', V.z < 0.45);
    vary(wireLayer, '--ws', V.z > 0.5 ? 1 : V.z > 0.28 ? 1.6 : 2.4);
    if (V.z < 0.45) vary(world, '--big', V.z > 0.28 ? '34px' : '56px'); // names stay readable from afar; few steps, as each one restyles every node
    CK.$('#zoom').textContent = Math.round(V.z * 100) + '%';
    // Keep the layer on the graphics card while moving; let it redraw crisp when it stops.
    // Not in a large recipe: there the layer is so big that keeping it takes seconds.
    if (cover) world.style.willChange = ''; else if (!calm) world.style.willChange = 'transform';
    clearTimeout(calm);
    calm = setTimeout(() => { calm = 0; world.style.willChange = ''; }, 160);
  }
  V.apply = applyView;
  // In a large recipe only what is in or near the window is painted. `cover` is the area that is ready; it is looked at again when the view leaves it.
  const MANY = 300;
  let cover = null, coverZoom = 0;
  function cull(again, ids, links) {
    if (!rect || !nodeLayer) return;
    const many = V.nodes.size - folded.size > MANY;
    if (!many && !cover) return;
    const w = rect.width / V.z, h = rect.height / V.z, x = -V.x / V.z, y = -V.y / V.z;
    if (many && !again && cover && x >= cover[0] && y >= cover[1] && x + w <= cover[2] && y + h <= cover[3] && w * 4 > cover[2] - cover[0]) return;
    // Only the dragged nodes and their links moved within the current viewport.
    const partial = ids && many && cover;
    const c = partial ? cover : many ? [x - w * 0.5, y - h * 0.5, x + w * 1.5, y + h * 1.5] : [-Infinity, -Infinity, Infinity, Infinity];
    // During a steady pan, lay out smaller strips as the viewport crosses
    // a boundary. Keep the existing margin on the axis that did not move.
    if (many && !again && cover && V.z === coverZoom) {
      for (let axis = 0; axis < 2; axis++) {
        const size = axis ? h : w, start = axis ? y : x;
        const lo = cover[axis], hi = cover[axis + 2];
        if (Math.abs(hi - lo - 2 * size) > 0.01) continue;
        const shift = start < lo ? start - lo - size * 0.2
          : start + size > hi ? start + size - hi + size * 0.2 : 0;
        if (Math.abs(shift) <= size * 0.5) {
          c[axis] = lo + shift;
          c[axis + 2] = hi + shift;
        }
      }
    }
    if (!partial) coverZoom = V.z;
    cover = many ? c : null;
    const hide = (o, e, out) => { if (!!o.out !== out) { o.out = out; e.classList.toggle('out', out); } };
    const nodes = partial ? Array.from(ids, id => [id, V.nodes.get(id)]) : V.nodes;
    for (const [id, v] of nodes) if (v && !v.away && v.n.pos) { const p = v.n.pos; hide(v, v.el, !S.sel.has(id) && (p[0] > c[2] || p[1] > c[3] || p[0] + v.w < c[0] || p[1] + v.h < c[1])); }
    for (const q of partial ? links : V.wires.values()) if (q.ends) { const [x1, y1, x2, y2] = q.ends; hide(q, q.g, Math.min(x1, x2) - 270 > c[2] || Math.max(x1, x2) + 270 < c[0] || Math.min(y1, y2) - 10 > c[3] || Math.max(y1, y2) + 10 < c[1]); }
  }
  V.measure = () => { rect = stage.getBoundingClientRect(); };
  V.toWorld = (cx, cy) => [(cx - rect.left - V.x) / V.z, (cy - rect.top - V.y) / V.z];
  V.toScreen = (x, y) => [x * V.z + V.x + rect.left, y * V.z + V.y + rect.top];
  V.mouse = () => mouse;
  V.centre = () => V.toWorld(rect.left + rect.width / 2, rect.top + rect.height / 2);
  V.inside = (p) => p.x > rect.left && p.x < rect.right && p.y > rect.top && p.y < rect.bottom;
  // Accumulate every input at its own cursor position, then paint once per frame.
  let pendingView = 0;
  function scheduleView() {
    if (!pendingView) pendingView = requestAnimationFrame(() => { pendingView = 0; applyView(); });
  }
  V.zoomAt = (cx, cy, z, wheel = false) => {
    z = clamp(z, MIN, MAX);
    const [wx, wy] = V.toWorld(cx, cy);
    V.z = z;
    V.x = cx - rect.left - wx * z;
    V.y = cy - rect.top - wy * z;
    if (wheel) scheduleView(); else applyView();
  };
  V.zoomBy = (k) => { stopGlide(); V.zoomAt(rect.left + rect.width / 2, rect.top + rect.height / 2, V.z * k); };
  let glide = 0;
  const stopGlide = () => { cancelAnimationFrame(glide); glide = 0; };
  V.glideTo = (x, y, z, now) => {
    stopGlide();
    if (now || CK.reduced()) { V.x = x; V.y = y; V.z = z; applyView(); return; }
    const a = [V.x, V.y, V.z], t0 = performance.now();
    const go = () => {
      const t = Math.min(1, (performance.now() - t0) / 220), k = 1 - (1 - t) ** 3;
      V.x = a[0] + (x - a[0]) * k; V.y = a[1] + (y - a[1]) * k; V.z = a[2] + (z - a[2]) * k;
      applyView();
      glide = t < 1 ? requestAnimationFrame(go) : 0;
    };
    go();
  };
  V.bounds = (ids) => {
    let b = null;
    for (const id of ids) {
      const n = S.nodes.get(id), v = V.nodes.get(id), f = folded.get(id);
      if (!f && (!n || !v || !n.pos)) continue;
      const q = f ? [f.x, f.y, f.x + f.w, f.y + BOX_H] : [n.pos[0], n.pos[1], n.pos[0] + v.w, n.pos[1] + v.h];
      b = b ? [Math.min(b[0], q[0]), Math.min(b[1], q[1]), Math.max(b[2], q[2]), Math.max(b[3], q[3])] : q;
    }
    return b;
  };
  V.fit = (ids, now) => {
    const all = !ids || !ids.length;
    const b = V.bounds(all ? S.nodes.keys() : ids);
    if (!b) { V.glideTo(rect.width / 2 - 100, rect.height / 2 - 60, 1, now); return; }
    if (all && S.groups.length) { b[0] -= 14; b[1] -= 34; b[2] += 14; b[3] += 14; }
    const m = Math.min(48, rect.width * 0.05), z = clamp(Math.min((rect.width - m * 2) / (b[2] - b[0]), (rect.height - m * 2) / (b[3] - b[1])), MIN, ids && ids.length ? 1.4 : 1.15);
    V.glideTo((rect.width - (b[0] + b[2]) * z) / 2, (rect.height - (b[1] + b[3]) * z) / 2, z, now);
  };
  // The first look at a recipe: all of it when that is readable, otherwise its left end.
  V.first = () => {
    V.fit(null, true);
    const b = V.bounds(S.nodes.keys()), z = 0.5;
    if (!b || V.z >= z) return;
    V.glideTo(36 - (b[0] - 14) * z, (rect.height - (b[1] + b[3]) * z) / 2, z, true);
  };
  V.reveal = (id) => {
    V.openGroups([id]);
    const b = V.bounds([id]);
    if (!b) return;
    const [x0, y0] = V.toScreen(b[0], b[1]), [x1, y1] = V.toScreen(b[2], b[3]);
    if (V.z > 0.45 && x0 > rect.left && y0 > rect.top && x1 < rect.right && y1 < rect.bottom) return;
    const z = Math.max(V.z, 0.8);
    V.glideTo(rect.width / 2 - ((b[0] + b[2]) / 2) * z, rect.height / 2 - ((b[1] + b[3]) / 2) * z, z);
  };

  // ---- nodes -----------------------------------------------------------------------
  const TITLE = '600 12.5px "Bahnschrift", "DIN Alternate", "Segoe UI", sans-serif', LABEL = '12px "Segoe UI", system-ui, sans-serif';
  const CONTROLS = ['slider', 'slider_2d', 'toggle', 'button', 'choice', 'colour', 'text'];
  const CURVES = ['curve_map', 'profile']; // controls that are a curve with points to drag
  // Inputs that nearly always come from a wire show no editor until they hold a value.
  const quiet = (p, k) => p.default == null && (k === 'xyz' || (k === 'data' && !(p.type === 'any' && (p.access || 'item') === 'item')));
  const hasEditor = (p) => { const k = W.kind(p, undefined); return quiet(p, k) ? null : k; };
  const isFormula = (p) => !p.gallery && /^(formula|expression)$/.test(p.name);

  const NOTE = { normal: '12.5px "Segoe UI", system-ui, sans-serif', heading: '600 21px "Bahnschrift", "Segoe UI", sans-serif' };
  const noteWidth = (n) => { const big = n.inputs.size === 'heading'; return clamp(Math.ceil((Math.max(...String(n.inputs.text || 'Double-click to write').split('\n').map((s) => CK.textW(s, NOTE[big ? 'heading' : 'normal']))) + 28) / 8) * 8, 96, big ? 560 : 280); };
  function widthOf(n, ports) {
    const title = CK.textW(M.title(n), TITLE) + 70;
    if (n.type === 'note') return noteWidth(n);
    if (n.type === 'slider_2d') return clamp(Math.ceil((title + 20) / 8) * 8, 176, 280);
    if (n.type === 'slider') return clamp(Math.ceil((title + 50 + (n.publish ? 19 : 0) + (n.note ? 19 : 0) + (val(n, 'unit') ? 26 : 0)) / 8) * 8, 200, 336);
    if (n.type === 'text') return clamp(Math.ceil((title + 40) / 8) * 8, 200, 280);
    if (CONTROLS.includes(n.type)) return clamp(Math.ceil((title + 20) / 8) * 8, 152, 280);
    if (CURVES.includes(n.type)) return 248;
    if (n.type === 'drawing_set') return 344;
    if (n.type === 'panel') return clamp(Math.ceil((title + 20) / 8) * 8, 208, 344);
    let left = 0, right = 0;
    for (const p of ports.ins) { if (p.gallery) { left = Math.max(left, 96); continue; } const k = p.broken ? null : hasEditor(p); left = Math.max(left, 14 + CK.textW(p.label, LABEL) + (k ? 10 + W.width(k, p) : 0)); }
    for (const p of ports.outs) right = Math.max(right, 14 + CK.textW(p.label, LABEL) + 34);
    return clamp(Math.ceil(Math.max(title, left + right + 14, 128) / 8) * 8, 128, 344);
  }

  // Inputs that are filled by clicking or dragging, never typed.
  const KEPT = V.KEPT = { dimension: 'link', drawing_set: 'moves', tagged_geometry: 'link', table_file: 'data' };

  // Inputs to show now, and how many are folded away.
  function visible(n, ports) {
    const open = S.expanded.has(n.id);
    const f = ports.ins.find(isFormula), vars = f ? new Set(String(val(n, f.name)).match(/[A-Za-z_]\w*/g) || []) : null;
    const first = (p) => M.isWire(n.inputs[p.name]) || n.inputs[p.name] !== undefined || p.required || p.broken || (f && (p === f || vars.has(p.name)));
    const list = ports.ins.filter((p) => !(CURVES.includes(n.type) && ['points', 'smooth'].includes(p.name)) && !(KEPT[n.type] === p.name) && !p.gallery);
    let room = f ? 0 : 4 - list.filter(first).length;
    const show = list.filter((p) => first(p) || room-- > 0);
    const hidden = list.length - show.length;
    if (hidden < 2 || open) return { list, hidden: 0, open: open && hidden >= 2 };
    return { list: show, hidden, open: false };
  }

  const signature = (n, ports, vis) => JSON.stringify([n.type, n.label, n.publish, n.show_when && [M.ruleText(n), M.hidden(n)], n.note, S.specs.has(n.type), vis.hidden, vis.open,
    vis.list.map((p) => [p.name, p.label, M.isWire(n.inputs[p.name]), p.broken, W.kind(p, M.isWire(n.inputs[p.name]) ? undefined : n.inputs[p.name])]), ports.outs.map((p) => p.name),
    n.lists, n.type === 'loop' && M.ownNames(), n.type === 'choice' && n.inputs.options, n.type === 'slider' && n.inputs.unit, n.type === 'picture' && n.inputs.image, n.type === 'note' && n.inputs, n.type === 'tagged_geometry' && n.inputs.tag, n.type === 'table_file' && n.inputs.name, /^dimension(_angle)?$/.test(n.type) && [!!n.inputs.link, M.isWire(n.inputs.from), M.isWire(n.inputs.to)]]);

  const dot = (p) => el('i', { class: `dot t-${p.type} a-${p.access || 'item'}` });
  const val = (n, name) => { const v = n.inputs[name]; return v === undefined || M.isWire(v) ? M.inPort(n, name).default : v; };

  // Changes one input. final = false while dragging.
  V.edit = (id, port, value, final) => {
    const n = S.nodes.get(id);
    if (!n) return;
    const c = M.choice(n);
    if (c && c.asks && c.port.name === port && value !== undefined) { V.editMany(id, M.choose(n, value)); return; }
    M.set(n, port, value);
    H.queueSet(id, port, value === undefined ? null : value, final);
    if (final) { M.commit(`${id}.${port}`, true); V.sync(); }
    if (CK.I) CK.I.values(id);
    const v = V.nodes.get(id);
    if (v) v.refresh(port);
  };
  // Changes several inputs in one step.
  V.editMany = (id, inputs) => {
    const n = S.nodes.get(id);
    if (!n) return;
    for (const k in inputs) M.set(n, k, inputs[k]);
    M.commit();
    V.sync();
    if (CK.I) CK.I.values(id);
  };

  // Letters beside a port that changes its list.
  function marks(n, side, p) {
    const on = M.LISTS.filter(([k]) => M.listWays(n, side, p.name).includes(k));
    return on.length ? el('span', { class: 'ways', 'data-tip': on.map((x) => x[1]).join(' + '), 'aria-label': on.map((x) => x[1]).join(', ') }, on.map((x) => el('b', { text: x[2] }))) : null;
  }

  function outRow(p, n) {
    return el('div', { class: 'port out', data: { port: p.name, side: 'out' } }, el('span', { class: 'badge' }), marks(n, 'out', p), el('span', { class: 'pname', text: p.label }), dot(p));
  }

  // Text on the canvas: no ports, no title.
  function buildNote(n) {
    const text = n.inputs.text || '';
    return { live: {}, box: el('article', { class: `node note c-${n.inputs.colour || 'yellow'}${n.inputs.size === 'heading' ? ' heading' : ''}`, tabindex: -1, data: { id: n.id }, 'aria-label': `Note: ${text}` },
      el('div', { class: 'note-text' + (text ? '' : ' blank'), text: text || 'Double-click to write' }), el('span', { class: 'time' }), el('div', { class: 'msg', hidden: true })) };
  }
  V.editNote = (id) => {
    V.openGroups([id]);
    const v = V.nodes.get(id), n = S.nodes.get(id), old = n.inputs.text || '';
    const span = v.el.querySelector('.note-text'), f = el('textarea', { class: 'note-edit', 'aria-label': 'Text of the note', spellcheck: 'false' });
    f.value = old;
    const grow = () => { f.style.height = 'auto'; f.style.height = f.scrollHeight + 'px'; };
    let over = false;
    const end = (ok) => {
      if (over) return;
      over = true;
      const t = f.value.trim();
      f.replaceWith(span);
      if (!(ok ? t : old)) M.remove([id]); else if (ok) n.inputs.text = t;
      M.commit(); V.sync(); CK.C.selected();
      stage.focus({ preventScroll: true });
    };
    f.addEventListener('keydown', (e) => { e.stopPropagation(); if (e.key === 'Escape') end(false); if (e.key === 'Enter' && e.ctrlKey) end(true); });
    f.addEventListener('input', grow);
    f.addEventListener('blur', () => end(true));
    v.el.style.width = Math.max(v.w, 200) + 'px';
    span.replaceWith(f);
    grow();
    f.focus({ preventScroll: true });
  };

  function build(n, ports, vis) {
    if (n.type === 'note') return buildNote(n);
    const spec = M.spec(n), live = {}, now = (name) => val(S.nodes.get(n.id), name);
    const put = (name, w) => { live[name] = w; return w.el; };
    const onInput = (name) => (v, final) => V.edit(n.id, name, v, final);
    const head = el('header', { class: 'head' }, spec ? CK.nodeIcon(spec.id, spec.category, 17) : CK.icon('help', 15), el('span', { class: 'title', text: M.title(n) }));
    const box = el('article', { class: 'node' + (spec ? '' : ' broken') + (CONTROLS.includes(n.type) ? ' control' : ''), tabindex: -1, data: { id: n.id }, 'aria-label': `${M.title(n)}, ${spec ? spec.name : 'unknown node'}` }, head);
    head.append(el('span', { class: 'time' }));
    if (n.note) head.append(el('span', { class: 'flag', 'data-tip': n.note }, CK.icon('note', 13)));
    const when = M.inInfo(n) && M.ruleText(n), away = when && M.hidden(n);
    if (n.publish || when) head.append(el('span', { class: 'flag' + (when ? ' when' : '') + (away ? ' away' : ''), 'data-tip': when ? `In SketchUp's Entity Info only when ${when}${away ? '. Not shown now' : ''}` : "Shown in SketchUp's Entity Info" }, CK.icon('pin', 13)));
    if (M.showable(n)) head.append(el('button', { type: 'button', class: 'flag eye', tabindex: -1, 'aria-label': 'Show this result in SketchUp', 'data-tip': 'Show this result in SketchUp', onclick: () => CK.C.preview(n.id) }, CK.icon('eye', 14)));
    let outs = ports.outs;

    if (CONTROLS.includes(n.type) && spec) {
      const main = outs[0];
      outs = outs.slice(1);
      head.classList.add('port', 'out');
      head.dataset.port = main.name;
      head.dataset.side = 'out';
      if (n.type === 'slider') {
        const range = () => ({ min: now('min'), max: now('max'), step: now('step') });
        const type = (v) => {
          const r = range(), more = { value: v };
          if (v < Math.min(r.min, r.max)) more.min = v;
          if (v > Math.max(r.min, r.max)) more.max = v;
          if (r.step > 0 && CK.decimals(v) > CK.decimals(r.step)) more.step = +(10 ** -CK.decimals(v)).toFixed(8);
          if (Object.keys(more).length > 1) V.editMany(n.id, more); else V.edit(n.id, 'value', v, true);
        };
        const unit = now('unit');
        head.append(put('value', W.number({ value: now('value'), step: range().step, label: `${M.title(n)} value`, onInput: (v, final) => { if (final) type(v); else { const r = range(); V.edit(n.id, 'value', clamp(v, Math.min(r.min, r.max), Math.max(r.min, r.max)), false); } } })));
        if (unit) head.append(el('span', { class: 'unit', text: unit === 'deg' ? '°' : unit }));
        const s = W.slider(Object.assign({ value: now('value'), label: M.title(n), onInput: onInput('value') }, range()));
        live.slide = { set: () => s.set(now('value'), range()) };
        const small = (name, label) => put(name, W.number({ value: now(name), label, onInput: onInput(name) }));
        box.append(el('div', { class: 'body' }, s.el, el('div', { class: 'range' }, small('min', 'Smallest'), el('button', { type: 'button', class: 'play', 'aria-label': 'Play: run through all values', 'data-tip': 'Play: run through all values', onclick: () => CK.C.play(n.id) }, CK.icon('play', 11), CK.icon('stop', 11)), el('label', { 'data-tip': 'Size of one step' }, 'step ', small('step', 'Step')), small('max', 'Largest'))));
      } else if (n.type === 'toggle') head.append(put('value', W.bool({ value: now('value'), label: M.title(n), onInput: onInput('value') })));
      else if (n.type === 'button') box.append(el('div', { class: 'body' }, el('button', { type: 'button', class: 'wide-btn pick', text: 'Press', onclick: () => V.edit(n.id, 'value', (+now('value') || 0) + 1, true) })));
      else if (n.type === 'slider_2d') {
        const pad = W.pad({ value: now('value'), range: () => ['x_min', 'x_max', 'y_min', 'y_max', 'step'].map(now), label: M.title(n), onInput: onInput('value') });
        box.append(el('div', { class: 'body' }, put('value', pad)));
        live.pad = { set: () => pad.set(now('value')) };
      } else if (n.type === 'colour') head.append(put('value', W.color({ value: now('value'), label: M.title(n), onInput: onInput('value') })));
      else if (n.type === 'text') box.append(el('div', { class: 'body' }, put('value', W.text({ value: now('value'), label: M.title(n), placeholder: 'Type here', onInput: onInput('value') }))));
      else {
        const list = () => [].concat(now('options') || []).map(String);
        const edit = el('button', { type: 'button', class: 'btn tiny', 'aria-label': 'Edit the options', 'data-tip': 'Edit the options', onclick: () => editOptions(n.id, edit, list()) }, CK.icon('edit', 13));
        box.append(el('div', { class: 'body row' }, put('value', W.select({ value: now('value'), options: list(), label: M.title(n), onInput: onInput('value') })), edit));
      }
    }
    if (head.dataset.port) head.append(dot(ports.outs[0]));
    const gal = ports.ins.find((p) => p.gallery);
    if (gal) box.append(el('div', { class: 'body' }, put(gal.name, W.make({ port: gal, value: n.inputs[gal.name], label: `${M.title(n)}: ${gal.label}`, onInput: onInput(gal.name) }))));
    const portBox = el('div', { class: 'ports' });
    if (!CONTROLS.includes(n.type)) {
      const ins = el('div', { class: 'ins' });
      for (const p of vis.list) {
        const v = n.inputs[p.name], wired = M.isWire(v);
        if (n.type === 'picture' && p.name === 'image') continue;
        if (n.type === 'model_geometry' && p.name === 'link') {
          ins.append(el('div', { class: 'port in fixed', data: { port: p.name, side: 'in' } }, el('span', { class: 'pname', title: v ? v.text : '', text: v ? v.text || 'Picked' : 'Nothing picked' })));
          continue;
        }
        if (n.type === 'loop' && p.name === 'node' && M.ownNames().length) p.options = M.ownNames();
        const row = el('div', { class: 'port in' + (p.broken ? ' lost' : '') + (wired ? ' wired' : '') + (p.required && v === undefined ? ' needs' : '') + (p.wire === false ? ' fixed' : ''), data: { port: p.name, side: 'in' } }, p.wire !== false && dot(p), el('span', { class: 'pname', text: p.label }), marks(n, 'in', p));
        if (!wired && !p.broken) {
          const w = v === undefined && quiet(p, W.kind(p, v)) ? null : W.make({ port: p, value: v, label: `${M.title(n)}: ${p.label}`, onInput: onInput(p.name), clear: () => V.edit(n.id, p.name, undefined, true) });
          if (w) row.append(put(p.name, w));
        }
        ins.append(row);
      }
      if (vis.hidden || vis.open) ins.append(el('button', { type: 'button', class: 'fold', 'aria-expanded': String(vis.open), onclick: () => V.unfold(n.id, !vis.open), text: vis.open ? 'Show less' : `${vis.hidden} more` }));
      if (ins.children.length) portBox.append(ins);
    }
    if (outs.length) portBox.append(el('div', { class: 'outs' }, outs.map((p) => outRow(p, n))));
    if (portBox.children.length) box.append(portBox);
    if (n.type === 'model_geometry') box.append(el('div', { class: 'body' }, el('button', { type: 'button', class: 'wide-btn pick', title: 'Select things in SketchUp, then press this', text: 'Use selection', onclick: () => CK.C.pick(n.id) })));
    if (n.type === 'tagged_geometry') box.append(el('div', { class: 'body' }, el('button', { type: 'button', class: 'wide-btn pick', text: n.inputs.tag ? `Tag: ${n.inputs.tag}` : 'Choose a tag', onclick: () => CK.C.tags(n.id) })));
    if (n.type === 'table_file') box.append(el('div', { class: 'body' }, el('button', { type: 'button', class: 'wide-btn pick', 'data-tip': n.inputs.name || 'CSV, text or Excel', text: n.inputs.name ? 'Choose another file' : 'Choose a file', onclick: () => CK.C.table(n.id) })));
    if (n.type === 'panel') box.append(el('ol', { class: 'lines', tabindex: -1, 'aria-label': 'Values' }));
    if (n.type === 'cut_file') box.append(el('div', { class: 'body' }, el('button', { type: 'button', class: 'wide-btn pick', text: 'Save DXF or SVG', onclick: () => CK.C.saveCut(n.id) })));
    if (/^dimension(_angle)?$/.test(n.type) && !M.isWire(n.inputs.from) && !M.isWire(n.inputs.to)) box.append(el('div', { class: 'body' }, el('button', { type: 'button', class: 'wide-btn pick', 'data-tip': n.type === 'dimension' ? 'Then click two corners, middles of edges or centres of holes in SketchUp' : 'Then click the corner in SketchUp, and a point on each side of it', text: n.inputs.link ? 'Pick again' : 'Pick points', onclick: () => CK.C.dimension(n.id) })));
    if (n.type === 'script' || M.script(n)) box.append(el('div', { class: 'body' }, el('button', { type: 'button', class: 'wide-btn pick', text: n.type === 'script' ? 'Write the script' : 'Open the script', onclick: () => CK.script.open(n.id) })));
    if (n.type === 'export') box.append(el('div', { class: 'body' }, el('button', { type: 'button', class: 'wide-btn pick', text: 'Save everything', onclick: () => CK.C.savePack(n.id) })));
    if (M.onClick(n)) box.append(el('div', { class: 'body' }, el('button', { type: 'button', class: 'wide-btn pick work-out', disabled: true, 'data-tip': 'It is not worked out by itself, so that changing the model stays quick', text: 'Work out the list', onclick: () => CK.C.workOut(n.id) })));
    if (n.type === 'drawing_set') box.append(CK.paper.body(n.id));
    if (n.type === 'goal') box.append(el('div', { class: 'body hunt', 'aria-live': 'polite' }, CK.hunt.body(n.id)));
    if (n.type === 'picture') box.append(el('div', { class: 'body picture' }, n.inputs.image && el('img', { src: n.inputs.image, alt: '', draggable: 'false' }), el('button', { type: 'button', class: 'wide-btn pick', text: n.inputs.image ? 'Change picture' : 'Choose picture', onclick: () => CK.C.picture(n.id) })));
    if (CURVES.includes(n.type) && spec) {
      box.append(el('div', { class: 'body' }, put('points', (() => {
        const c = W.curve({ value: now('points'), smooth: now('smooth'), width: 230, label: M.title(n), onInput: onInput('points'), onSmooth: (v) => V.edit(n.id, 'smooth', v, true) });
        return { el: c.el, set: () => c.set(now('points'), now('smooth')), busy: c.busy };
      })())));
    }
    if (!spec) box.append(el('div', { class: 'msg', text: `This version of Cricket has no node called "${n.type}"` }));
    else box.append(el('div', { class: 'msg', hidden: true }));
    box.append(el('div', { class: 'big', 'aria-hidden': 'true' }, el('span', { text: M.title(n) })));
    return { box, live };
  }

  function editOptions(id, anchor, list) {
    const t = el('textarea', { rows: Math.max(4, list.length + 1), class: 'txt', 'aria-label': 'Options, one per line', spellcheck: 'false' });
    t.value = list.join('\n');
    const save = () => {
      const opts = t.value.split('\n').map((x) => x.trim()).filter((x, i, a) => x && a.indexOf(x) === i);
      if (!opts.length || opts.join('\n') === list.join('\n') || !S.nodes.has(id)) return;
      const now = val(S.nodes.get(id), 'value'), at = list.indexOf(now);
      V.editMany(id, { options: opts, value: opts.includes(now) ? now : opts[Math.min(Math.max(at, 0), opts.length - 1)] });
    };
    t.addEventListener('keydown', (e) => { if (e.key === 'Enter' && e.ctrlKey) CK.closePop(); });
    CK.pop(el('div', { class: 'optlist' }, el('div', { class: 'menu-title', text: 'Options, one per line' }), t), anchor, save);
    t.focus();
  }

  V.unfold = (id, open) => { if (open) S.expanded.add(id); else S.expanded.delete(id); V.sync(); };

  // The last message or size of each node is remembered so a new result only touches what changed.
  function refreshState(id) {
    if (folded.has(id)) return;
    const v = V.nodes.get(id), n = S.nodes.get(id);
    if (!v || !n) return;
    const st = S.specs.has(n.type) ? M.state(id) : { kind: 'err', text: '' };
    const r = S.result && S.result.nodes && S.result.nodes[id], ms = r && r.ms >= 40 ? CK.ms(r.ms) : '';
    CK.canvasTools?.timing(v, r);
    const text = st.kind === 'wait' && M.onClick(n) && r && r.later === 'click' ? 'Not worked out yet' : st.kind === 'wait' && !/^Off/.test(st.text) ? 'Waiting for ' + ((/'(.*)'/.exec(st.text) || [])[1] || 'another node') : st.text;
    const left = M.leftOut(n), idle = !!(r && r.idle), key = `${st.kind}|${text}|${ms}|${M.shows(id)}|${S.sel.has(id)}|${n.off}|${left}|${idle}`;
    if (n.type === 'panel') showLines(v, r && r.lines);
    if (M.onClick(n)) { const b = v.el.querySelector('.work-out'); if (b) b.disabled = !(r && r.later === 'click'); }
    if (v.key !== key) {
      v.key = key;
      const c = v.el.classList;
      ['err', 'warn', 'wait'].forEach((k) => c.toggle(k, st.kind === k));
      c.toggle('previewing', M.shows(id));
      c.toggle('picked', S.sel.has(id));
      c.toggle('off', !!n.off || left || idle);
      const note = text || (n.off ? 'Switched off' : left ? 'Left out of this draft' : idle ? 'Not needed now' : '');
      if (S.specs.has(n.type)) if (v.note !== note) { // redrawn only when it changes: a press on its button also selects the node
        v.note = note; v.msg.textContent = note; v.msg.hidden = !note;
        if (/^The lists have different lengths/.test(st.text)) v.msg.append(' ', el('button', { type: 'button', class: 'fix', text: 'Match the lists', onclick: () => CK.C.match(id) }));
      }
      v.time.textContent = ms;
      v.time.classList.toggle('slow', !!r && r.ms >= 200);
    }
    for (const port in v.badges) {
      const o = M.output(id, port), t = M.badge(o), b = v.badges[port];
      if (b.textContent !== t) b.textContent = t;
    }
  }

  // What comes through a panel. Only drawn again when it changed.
  function showLines(v, lines) {
    const key = JSON.stringify(lines || null);
    if (v.lines === key) return;
    v.lines = key;
    v.el.querySelector('.lines').replaceChildren(...(lines && lines.length ? lines.map((x) => (x.head ? el('li', { class: 'head' }, el('b', { text: x.head }), el('small', { text: CK.big(x.count) })) : x.more ? el('li', { class: 'head', text: `and ${CK.big(x.more)} more` }) : el('li', {}, x.n != null && el('small', { text: x.n }), el('span', { text: x.text })))) : [el('li', { class: 'head', text: lines ? 'Nothing here' : 'No result yet' })]));
  }

  // Brings the page in line with the recipe. Cheap when little changed.
  V.sync = () => {
    const fresh = [], used = M.usedOuts();
    for (const [id, v] of V.nodes) if (!S.nodes.has(id)) { sizes.unobserve(v.el); v.el.remove(); V.nodes.delete(id); }
    const over0 = overview;
    findFolded();
    for (const n of S.nodes.values()) {
      if (folded.has(n.id)) { putAway(n); continue; }
      const ports = M.ports(n, used), vis = visible(n, ports), sig = signature(n, ports, vis);
      let v = V.nodes.get(n.id);
      if (v && v.away && v.sig === sig) { v.away = false; nodeLayer.append(v.el); sizes.observe(v.el); }
      if (!v || v.sig !== sig) {
        const { box, live } = build(n, ports, vis);
        const w = widthOf(n, ports), focus = v && v.el.contains(document.activeElement) && document.activeElement.getAttribute('aria-label');
        box.style.width = w + 'px';
        if (v && !v.away) { sizes.unobserve(v.el); v.el.replaceWith(box); } else nodeLayer.append(box);
        v = { el: box, live, sig, n, w, h: 60, key: '', ins: {}, outs: {}, msg: box.querySelector('.msg'), time: box.querySelector('.time'), badges: {} };
        box.querySelectorAll('.outs .port').forEach((r) => { v.badges[r.dataset.port] = r.querySelector('.badge'); });
        v.refresh = (skip) => { for (const k in v.live) if (k !== skip || k === 'value') v.live[k].set(M.isWire(v.n.inputs[k]) ? undefined : CONTROLS.includes(v.n.type) ? val(v.n, k) : v.n.inputs[k]); };
        V.nodes.set(n.id, v);
        sizes.observe(box);
        fresh.push(v);
        if (focus) { const f = [...box.querySelectorAll('[aria-label]')].find((x) => x.getAttribute('aria-label') === focus); if (f) f.focus({ preventScroll: true }); }
      } else { v.n = n; v.refresh(); }
      if (n.pos) move(v, n);
      refreshState(n.id);
    }
    for (const v of fresh) { // all reads together, after all writes
      v.h = v.el.offsetHeight;
      v.cap = bigSize(M.title(v.n), v.w - 20, v.h - 8);
      v.el.querySelectorAll('.port').forEach((r) => { (r.dataset.side === 'in' ? v.ins : v.outs)[r.dataset.port] = r.offsetTop + r.offsetHeight / 2; });
    }
    fresh.forEach((v) => v.el.style.setProperty('--cap', v.cap + 'px'));
    syncWires();
    syncGroups();
    CK.canvasTools?.refresh();
    if (over0 && !overview && !allOpen && !folding) V.first(); // the nodes are at their own places again, perhaps far away
  };
  // The largest size at which a name fits the node when it stands alone on it.
  function bigSize(text, w, h) {
    const words = text.split(/\s+/).map((x) => CK.textW(x, TITLE.replace('12.5px', '100px')) / 100);
    for (let s = 64; s > 12; s -= 2) {
      let lines = 1, x = 0;
      for (const word of words) { if (x && x + 0.3 + word > w / s) { lines++; x = word; } else x += (x ? 0.3 : 0) + word; }
      if (Math.max(...words) * s <= w && lines * s * 1.06 <= h) return s;
    }
    return 12;
  }
  const move = (v, n) => { const t = `translate(${n.pos[0]}px,${n.pos[1]}px)`; if (v.at !== t) { v.at = t; v.el.style.transform = t; } };
  const sizes = new ResizeObserver((list) => {
    // Culled nodes have no layout box. Retain their measured bounds for
    // wires, groups and hit testing until they return to the viewport.
    let changed = false;
    for (const e of list) {
      const v = V.nodes.get(e.target.dataset.id);
      if (!v || v.el !== e.target || v.away || v.out) continue;
      const h = e.borderBoxSize[0].blockSize;
      if (h > 0 && h !== v.h) { v.h = h; changed = true; }
    }
    if (changed) drawGroups();
  });

  V.results = () => { for (const id of V.nodes.keys()) refreshState(id); wireStyles(); drawGroups(true); };
  V.selection = () => { for (const id of V.nodes.keys()) refreshState(id); wireStyles(); drawGroups(); cull(true); };
  V.flash = (ids) => { if (!CK.reduced()) ids.forEach((id) => { const v = V.nodes.get(id); if (v) { v.el.classList.remove('flash'); void v.el.offsetWidth; v.el.classList.add('flash'); setTimeout(() => v.el.classList.remove('flash'), 1800); } }); };

  // ---- automatic layout ------------------------------------------------------------------
  // Notes stay beside the node they were nearest to. Returns what puts them back there.
  function notes(only) {
    const others = [...S.nodes.values()].filter((n) => n.type !== 'note' && n.pos), size = (n) => V.nodes.get(n.id) || { w: 0, h: 0 };
    const list = [...S.nodes.values()].filter((n) => n.type === 'note' && (!only || only.has(n.id))).map((n) => {
      const far = (o) => Math.hypot(Math.max(o.pos[0] - n.pos[0] - size(n).w, n.pos[0] - o.pos[0] - size(o).w, 0), Math.max(o.pos[1] - n.pos[1] - size(n).h, n.pos[1] - o.pos[1] - size(o).h, 0));
      const near = n.pos && others.length ? others.reduce((a, b) => (far(b) < far(a) ? b : a)) : null;
      return { n, near, by: near && [n.pos[0] - near.pos[0], n.pos[1] - near.pos[1]] };
    });
    return () => {
      for (const { n, near, by } of list) {
        const b = near ? null : V.bounds(others.map((o) => o.id)) || [0, 0, 0, 0], v = size(n);
        n.pos = near ? [near.pos[0] + by[0], near.pos[1] + by[1]] : [b[0], b[1] - 60];
        const hit = () => [...S.nodes.values()].find((o) => o !== n && o.pos && o.pos[0] < n.pos[0] + v.w + 8 && o.pos[0] + size(o).w + 8 > n.pos[0] && o.pos[1] < n.pos[1] + v.h + 8 && o.pos[1] + size(o).h + 8 > n.pos[1]);
        for (let o, k = 0; k < 100 && (o = hit()); k++) n.pos[1] = Math.round(o.pos[1] - v.h - 10);
      }
    };
  }
  V.arrange = (ids) => {
    if (folded.size) { allOpen = true; V.sync(); allOpen = false; } // the layout needs the real size of every node
    const only = ids && ids.length > 1 ? new Set(ids) : null;
    const pick = [...S.nodes.values()].filter((n) => (!only || only.has(n.id)) && n.type !== 'note'), beside = notes(only);
    if (!pick.length) return;
    const groupOf = {};
    S.groups.forEach((g, i) => g.nodes.forEach((id) => { groupOf[id] = i; }));
    const list = pick.map((n) => { const v = V.nodes.get(n.id); return { id: n.id, w: v.w, h: v.h, ins: v.ins, outs: v.outs, group: groupOf[n.id] }; });
    const old = only && V.bounds(ids);
    const pos = CK.layout(list, M.wires().filter((w) => !w.lost));
    let x0 = 0, y0 = 0;
    if (old) { x0 = old[0] - Math.min(...[...pos.values()].map((p) => p[0])); y0 = old[1] - Math.min(...[...pos.values()].map((p) => p[1])); }
    pos.forEach((p, id) => { S.nodes.get(id).pos = [Math.round(p[0] + x0), Math.round(p[1] + y0)]; });
    beside();
    V.sync();
  };
  // Finds places for nodes that have none. Returns true when the whole recipe was arranged.
  V.placeMissing = () => {
    const missing = [...S.nodes.values()].filter((n) => !n.pos);
    if (!missing.length) return false;
    V.sync();
    if (missing.length > S.nodes.size * 0.4) { V.arrange(); return true; }
    const wires = M.wires(), left = new Set(missing.map((n) => n.id));
    const free = (n, v) => { // slide down until nothing is in the way
      for (let k = 0; k < 200; k++) {
        const hit = [...S.nodes.values()].find((m) => m !== n && m.pos && m.pos[0] < n.pos[0] + v.w + 16 && m.pos[0] + V.nodes.get(m.id).w + 16 > n.pos[0] && m.pos[1] < n.pos[1] + v.h + 16 && m.pos[1] + V.nodes.get(m.id).h + 16 > n.pos[1]);
        if (!hit) return;
        n.pos[1] = hit.pos[1] + V.nodes.get(hit.id).h + 18;
      }
    };
    for (let round = 0; left.size && round < 60; round++) for (const id of [...left]) {
      const n = S.nodes.get(id), v = V.nodes.get(id);
      const src = wires.filter((w) => w.to === id && !w.lost && S.nodes.get(w.from).pos), dst = wires.filter((w) => w.from === id && S.nodes.get(w.to).pos);
      if (src.length) { const a = src.map((w) => V.nodes.get(w.from)); n.pos = [Math.max(...a.map((q) => q.n.pos[0] + q.w)) + 72, a.reduce((t, q) => t + q.n.pos[1], 0) / a.length]; }
      else if (dst.length) { const q = V.nodes.get(dst[0].to); n.pos = [q.n.pos[0] - v.w - 72, q.n.pos[1] + (q.ins[dst[0].in] || 14) - 14]; }
      else if (round < 30) continue;
      else { const b = V.bounds(S.nodes.keys()) || [0, 0, 0, 0]; n.pos = [b[0], b[3] + 40]; }
      n.pos = n.pos.map(Math.round);
      free(n, v);
      left.delete(id);
    }
    V.sync();
    return false;
  };

  // ---- wires --------------------------------------------------------------------------------
  const curve = (x1, y1, x2, y2) => {
    const dx = x2 - x1, d = dx >= 0 ? clamp(dx * 0.5, Math.min(28, 14 + Math.abs(y2 - y1) / 4), 180) : clamp(-dx * 0.6 + 40, 40, 260);
    return `M${x1} ${y1}C${x1 + d} ${y1} ${x2 - d} ${y2} ${x2} ${y2}`;
  };
  // Keep the first and last segment horizontal so wires leave ports cleanly.
  function elbow(a, b, w) {
    const [x, y] = a, [u, v] = b;
    if (u - x >= 36) {
      const mid = (x + u) / 2, sign = Math.sign(v - y), r = Math.min(10, Math.abs(v - y) / 2);
      if (!r) return { d: 'M' + x + ' ' + y + 'H' + u };
      return { d: ['M',x,y,'H',mid-r,'Q',mid,y,mid,y+sign*r,'V',v-sign*r,'Q',mid,v,mid+r,v,'H',u].join(' ') };
    }
    const bounds = id => {
      const f = folded.get(id), node = V.nodes.get(id);
      if (f) return [f.y, f.y + BOX_H];
      if (!node?.n.pos) return null;
      return [node.n.pos[1], node.n.pos[1] + node.h];
    };
    const first = bounds(w.from), last = bounds(w.to);
    if (!first || !last) return null;
    const top = Math.min(first[0], last[0]) - 20, bottom = Math.max(first[1], last[1]) + 20;
    let lane = y + v < top + bottom ? top : bottom;
    if (last[0] - first[1] >= 32) lane = (first[1] + last[0]) / 2;
    if (first[0] - last[1] >= 32) lane = (last[1] + first[0]) / 2;
    const right = x + 26, left = u - 26, s = Math.sign(lane-y)*8, t = Math.sign(lane-v)*8;
    const d = ['M',x,y,'H',right-8,'Q',right,y,right,y+s,'V',lane-s,'Q',right,lane,right-8,lane,
      'H',left+8,'Q',left,lane,left,lane-t,'V',v+t,'Q',left,v,left+8,v,'H',u].join(' ');
    return { d, lane };
  }
  const outAt = (id, port) => { const f = folded.get(id); if (f) return [f.x + f.w, f.y + BOX_H / 2]; const v = V.nodes.get(id); return v && v.n.pos && [v.n.pos[0] + v.w, v.n.pos[1] + (v.outs[port] || 14)]; };
  const inAt = (id, port) => { const f = folded.get(id); if (f) return [f.x, f.y + BOX_H / 2]; const v = V.nodes.get(id); return v && v.n.pos && [v.n.pos[0], v.n.pos[1] + (v.ins[port] || 14)]; };
  V.outAt = outAt;
  V.inAt = inAt;
  // The wires to draw. Wires inside a closed group are left out; those between the same two ends become one, with `all` of them in it.
  function drawn() {
    const now = new Map(), number = new Map(frames.map((f, i) => [f, i]));
    for (const w of M.wires()) {
      const a = folded.get(w.from), b = folded.get(w.to);
      if (!a && !b) { now.set(w.key, w); continue; }
      if (w.lost || a === b) continue;
      const key = `${a ? 'group ' + number.get(a) : `${w.from}.${w.out}`}>${b ? 'group ' + number.get(b) : `${w.to}.${w.in}`}`, have = now.get(key);
      if (have) have.all.push(w); else now.set(key, Object.assign({}, w, { key, all: [w] }));
    }
    return now;
  }
  const each = (w) => w.all || [w];
  // A single visible wire can represent several connections inside folded groups.
  let byNode;
  function related(ids) {
    if (!byNode) {
      byNode = new Map();
      for (const x of V.wires.values()) for (const w of each(x.w)) {
        for (const id of [w.from, w.to]) {
          if (!byNode.has(id)) byNode.set(id, new Set());
          byNode.get(id).add(x);
        }
      }
    }
    const links = new Set();
    for (const id of ids) for (const x of byNode.get(id) || []) links.add(x);
    return links;
  }
  function syncWires() {
    byNode = null;
    const now = drawn();
    for (const [k, x] of V.wires) if (!now.has(k)) { x.g.remove(); V.wires.delete(k); }
    for (const [k, w] of now) {
      let x = V.wires.get(k);
      if (!x) {
        const hit = svg('path', { class: 'hit' }), a = svg('path', { class: 'a' }), b = svg('path', { class: 'b' });
        x = { g: svg('g', { data: { wire: k } }, a, b, hit), paths: [hit, a, b], cls: '' };
        wireLayer.append(x.g);
        V.wires.set(k, x);
      }
      x.w = w;
    }
    wireStyles();
    drawWires();
  }
  function wireStyles() {
    const names = new Map(); // what comes in where a wire is not drawn
    for (const [k, x] of V.wires) {
      const w = x.w, all = each(w), near = all.some((o) => S.sel.has(o.from) || S.sel.has(o.to));
      const dead = all.every((o) => { const from = M.state(o.from).kind; return from === 'err' || from === 'wait'; });
      const quiet = all.every((o) => { const n = S.nodes.get(o.from); return n && n.quiet; });
      const cls = `wire t-${M.flow(w.from, w.out)} d${M.depth(w.from, w.out)}${S.selWire === k ? ' picked' : ''}${near ? ' near' : ''}${dead ? ' dead' : ''}${quiet ? ' quiet' : ''}${w.all ? ' many' : ''}`;
      for (const o of all) {
        const source = S.nodes.get(o.from), at = `${o.to} ${o.in}`;
        if (source && source.quiet && V.nodes.get(o.to) && !folded.has(o.to)) names.set(at, (names.has(at) ? names.get(at) + ', ' : '') + M.title(source));
      }
      if (x.cls !== cls) { x.cls = cls; x.g.setAttribute('class', cls + (x.hot ? ' hot' : '') + (x.out ? ' out' : '')); }
    }
    for (const row of V.stage.querySelectorAll('.port[data-from]')) if (!names.has(`${row.closest('.node').dataset.id} ${row.dataset.port}`)) delete row.dataset.from;
    for (const [at, text] of names) { const [id, port] = at.split(' '), row = V.nodes.get(id).el.querySelector(`.port.in[data-port="${port}"]`); if (row) row.dataset.from = text; }
  }
  function drawWires(ids) {
    const links = ids && related(ids);
    for (const x of links || V.wires.values()) {
      const w = x.w;
      const b = inAt(w.to, w.in);
      const a = w.lost ? b && [b[0] - 46, b[1]] : outAt(w.from, w.out);
      if (!a || !b) continue;
      const route = !w.lost && CK.canvasTools?.elbows() && elbow(a, b, w);
      const d = route ? route.d : curve(a[0], a[1], b[0], b[1]);
      x.ends = route && route.lane != null
        ? [a[0], Math.min(a[1], b[1], route.lane), b[0], Math.max(a[1], b[1], route.lane)]
        : [a[0], a[1], b[0], b[1]];
      if (x.d !== d) { x.d = d; x.paths.forEach((p) => p.setAttribute('d', d)); }
      x.g.classList.toggle('lost', !!w.lost);
    }
    cull(true, ids, links);
  }
  V.redrawWires = () => drawWires();
  let highlighted = new Set();
  function heat(keys) {
    for (const k of new Set([...highlighted, ...keys])) {
      const x = V.wires.get(k), on = keys.has(k);
      if (x && x.hot !== on) { x.hot = on; x.g.classList.toggle('hot', on); }
    }
    highlighted = keys;
  }

  // ---- groups ----------------------------------------------------------------------------------
  // A closed group is one small box. Its nodes keep their places in the recipe, so opening it brings back the same picture.
  // When every node is in a closed group the boxes get places of their own (`at` in the recipe), close together.
  const BOX_H = 52;
  let frames = [], folded = new Map(), overview = false, allOpen = false, folding = false;
  V.folded = (id) => folded.has(id);
  V.overview = () => overview;
  let loose = new Set(); // nodes added while the overview was shown: they stay with it
  V.forgetOverview = () => { overview = false; folded = new Map(); loose = new Set(); };
  function findFolded() {
    const was = overview, hid = folded;
    folded = new Map();
    overview = false;
    frames = S.groups.map((g) => ({ g, x: 0, y: 0, w: clamp(Math.ceil((CK.textW(g.title || 'Group', TITLE) + 74) / 8) * 8, 160, 320), own: false }));
    if (allOpen) return;
    // A node in two closed groups is in the larger one.
    for (const f of frames.filter((q) => q.g.collapsed).sort((a, b) => b.g.nodes.length - a.g.nodes.length)) for (const id of f.g.nodes) if (S.nodes.has(id) && !folded.has(id)) { folded.set(id, f); f.own = true; }
    // The nodes a group stands for: what is in two groups goes along with one of them only. An open group takes a closed one along when that is in it as a whole.
    for (const f of frames) {
      const mine = new Set(f.g.nodes);
      f.mine = f.g.nodes.filter((id) => { const o = folded.get(id); return f.own ? o === f : !o || o.g.nodes.every((k) => mine.has(k)); });
    }
    const boxes = frames.filter((f) => f.own), free = [...S.nodes.keys()].filter((id) => !folded.has(id));
    if (was) loose = new Set(free.filter((id) => loose.has(id) || !hid.has(id)));
    overview = boxes.length > 1 && (!free.length || (was && frames.every((f) => f.g.collapsed) && free.every((id) => loose.has(id))));
    if (!overview) loose = new Set();
    if (overview && boxes.every((f) => !f.g.at)) placeBoxes(boxes);
    else if (overview) placeNew(boxes);
    for (const f of boxes) {
      if (overview) { [f.x, f.y] = f.g.at; continue; }
      let x = Infinity, y = Infinity;
      for (const id of f.mine) { const n = S.nodes.get(id); if (n && n.pos) { x = Math.min(x, n.pos[0]); y = Math.min(y, n.pos[1]); } }
      if (x < Infinity) { f.x = x - 14; f.y = y - 34; }
    }
  }
  function placeBoxes(boxes) {
    const id = (f) => 'b' + frames.indexOf(f), seen = new Set(), wires = [];
    for (const w of M.wires()) {
      const a = folded.get(w.from), b = folded.get(w.to);
      if (w.lost || a === b || seen.has(id(a) + id(b))) continue;
      seen.add(id(a) + id(b));
      wires.push({ from: id(a), out: 'p', to: id(b), in: 'p' });
    }
    const pos = CK.layout(boxes.map((f) => ({ id: id(f), w: f.w, h: BOX_H, ins: { p: BOX_H / 2 }, outs: { p: BOX_H / 2 } })), wires);
    boxes.forEach((f) => { f.g.at = pos.get(id(f)).map(Math.round); });
  }
  // Boxes that came later, such as a pasted group, go in a row below the others.
  function placeNew(boxes) {
    const there = boxes.filter((f) => f.g.at), rest = boxes.filter((f) => !f.g.at);
    if (!rest.length) return;
    let x = Math.min(...there.map((f) => f.g.at[0]));
    const y = Math.max(...there.map((f) => f.g.at[1])) + BOX_H + 40;
    for (const f of rest) { f.g.at = [x, y]; x += f.w + 40; }
  }
  // A hidden node is off the page. One that was never shown is not even built, which keeps large recipes quick.
  function putAway(n) {
    const v = V.nodes.get(n.id);
    if (!v) { V.nodes.set(n.id, { el: el('div', { data: { id: n.id } }), n, away: true, sig: null, w: 160, h: 60, live: {}, ins: {}, outs: {}, badges: {}, refresh() {} }); return; }
    v.n = n;
    if (v.out) { v.out = false; v.el.classList.remove('out'); } // it can come back when nothing is left out any more
    if (!v.away) { v.away = true; sizes.unobserve(v.el); v.el.remove(); }
  }
  // Opens the closed groups that hide any of these nodes. Returns true when there were some.
  V.openGroups = (ids) => {
    const hid = ids.filter(V.folded), gone = new Set(S.groups.filter((g) => g.collapsed && hid.some((id) => g.nodes.includes(id))));
    if (!gone.size) return false;
    V.fold([...gone], false);
    return true;
  };
  V.fold = (groups, shut) => {
    const was = overview, one = groups.length === 1 && frames.find((f) => f.g === groups[0]), from = one && one.own;
    groups.forEach((g) => { if (shut) g.collapsed = true; else delete g.collapsed; });
    folding = true;
    V.sync();
    folding = false;
    M.commit();
    if (overview && !was) V.fit();
    else if (was && !overview) {
      const b = from && V.bounds(groups[0].nodes);
      if (b) { const z = clamp(V.z, 0.5, 1); V.glideTo(40 - (b[0] - 14) * z, 40 - (b[1] - 34) * z, z, true); } else V.first(); // the group begins at the top left of the window
    }
    CK.C.selected();
  };
  function syncGroups() {
    groupLayer.replaceChildren();
    frames.forEach((f, i) => {
      const g = f.g, shut = !!g.collapsed && f.own;
      f.title = el('span', { class: 'gtitle', text: g.title || 'Group' });
      f.count = shut && el('small', {});
      const label = shut ? 'Open the group' : 'Collapse the group';
      const fold = el('button', { type: 'button', class: 'btn tiny fold', tabindex: -1, 'aria-label': label, 'aria-expanded': String(!shut), 'data-tip': label, onclick: () => V.fold([g], !shut) }, CK.icon(shut ? 'right' : 'down', 13));
      const more = el('button', { type: 'button', class: 'btn tiny', tabindex: -1, 'aria-label': 'Group options', onclick: (e) => CK.C.groupMenu(g, e.currentTarget) }, CK.icon('more', 13));
      f.box = el('section', { class: 'group' + (shut ? ' shut' : ''), data: { group: i }, 'aria-label': `Group ${g.title}`, style: { '--g': W.hex(g.color) || M.COLORS[0] } },
        el('header', {}, fold, shut ? el('div', { class: 'gtext' }, f.title, f.count) : f.title, more));
      groupLayer.append(f.box);
    });
    drawGroups(true);
  }
  // states: also look again at how the hidden nodes are doing.
  function drawGroups(states) {
    for (const f of frames) {
      if (!f.box) continue;
      const ids = f.own ? f.mine : f.g.nodes;
      f.box.classList.toggle('picked', S.selGroup === f.g || (f.own && ids.some((id) => S.sel.has(id))));
      if (f.own) {
        f.box.style.transform = `translate(${f.x}px,${f.y}px)`;
        f.box.style.width = f.w + 'px';
        f.box.style.height = BOX_H + 'px';
        if (states) {
          let err = 0, warn = 0;
          for (const id of ids) { const n = S.nodes.get(id), k = n && (S.specs.has(n.type) ? M.state(id).kind : 'err'); if (k === 'err') err++; else if (k === 'warn') warn++; }
          f.box.classList.toggle('err', err > 0);
          f.box.classList.toggle('warn', !err && warn > 0);
          const t = `${CK.big(ids.length)} ${ids.length === 1 ? 'node' : 'nodes'}`;
          f.count.textContent = err ? `${t}, ${err} with an error` : warn ? `${t}, ${warn} to check` : t;
        }
        continue;
      }
      const b = ids.every((id) => folded.has(id)) ? null : V.bounds(ids);
      f.box.hidden = !b;
      if (!b) continue;
      f.box.style.transform = `translate(${b[0] - 14}px,${b[1] - 34}px)`;
      f.box.style.width = b[2] - b[0] + 28 + 'px';
      f.box.style.height = b[3] - b[1] + 48 + 'px';
    }
  }
  V.renameGroup = (g) => { const f = frames.find((x) => x.g === g); if (f) rename(f.title, g.title, (t) => { g.title = t || 'Group'; M.commit(); V.sync(); }); };
  V.renameNode = (id) => {
    if (S.nodes.get(id) && S.nodes.get(id).type === 'note') { V.editNote(id); return; }
    V.openGroups([id]); // the title of a hidden node is not on the page
    const v = V.nodes.get(id), n = S.nodes.get(id);
    if (v) rename(v.el.querySelector('.title'), n.label || '', (t) => { if (t && t !== (M.spec(n) || {}).name) n.label = t; else delete n.label; M.commit(); V.sync(); if (CK.I) CK.I.render(); }, M.spec(n) && M.spec(n).name);
  };
  function rename(span, text, done, placeholder) {
    const back = document.activeElement;
    const f = el('input', { class: 'rename', type: 'text', 'aria-label': 'New name', placeholder: placeholder || '', spellcheck: 'false' });
    f.value = text;
    let over = false;
    const end = (ok) => { if (over) return; over = true; const t = f.value.trim(); f.replaceWith(span); if (ok && t !== text) done(t); if (back && document.contains(back)) back.focus({ preventScroll: true }); else stage.focus({ preventScroll: true }); };
    f.addEventListener('keydown', (e) => { e.stopPropagation(); if (e.key === 'Enter') end(true); if (e.key === 'Escape') end(false); });
    f.addEventListener('blur', () => end(true));
    span.replaceWith(f);
    f.focus({ preventScroll: true });
    f.select();
  }

  // ---- selecting ----------------------------------------------------------------------------------
  V.select = (ids, add) => {
    // When only node selection changes, untouched nodes and wires keep their styles.
    const changed = V.nodes.size > MANY && !S.selWire && !S.selGroup ? new Set(S.sel) : null;
    if (!add) S.sel.clear();
    ids.forEach((id) => S.sel.add(id));
    S.selWire = null;
    S.selGroup = null;
    if (!changed) V.selection();
    else {
      for (const id of S.sel) if (!changed.delete(id)) changed.add(id);
      for (const id of changed) refreshState(id);
      const links = related(changed);
      for (const x of links) {
        const near = each(x.w).some(w => S.sel.has(w.from) || S.sel.has(w.to));
        x.g.classList.toggle('near', near);
        x.cls = ''; // Recompute the full style at the next results update.
      }
      drawGroups();
      cull(true, changed, links);
    }
    CK.C.selected();
  };

  // ---- pointer ---------------------------------------------------------------------------------------
  const begin = (a, e) => { act = a; stopGlide(); stage.setPointerCapture(e.pointerId); stage.classList.add('do-' + a.name); };
  const finish = () => { if (!act) return; stage.classList.remove('do-' + act.name); act = null; hint.hidden = true; };
  let frame = 0, lastMove = null;
  const later = () => { if (!frame) frame = requestAnimationFrame(() => { frame = 0; if (act && act.move && lastMove) act.move(lastMove); }); };

  function panFrom(e) {
    const x = V.x - e.clientX, y = V.y - e.clientY;
    return { name: 'pan', button: e.button, far: false, x0: e.clientX, y0: e.clientY, move(p) { if (Math.hypot(p.clientX - this.x0, p.clientY - this.y0) > 3) this.far = true; if (this.far) { V.x = x + p.clientX; V.y = y + p.clientY; scheduleView(); } } };
  }

  function edgePan() { // scroll when a drag reaches the border
    if (!act || !act.edge || !lastMove) return;
    const m = 28, p = lastMove, push = (v, a, b) => (v < a + m ? Math.min(1, (a + m - v) / m) : v > b - m ? -Math.min(1, (v - b + m) / m) : 0);
    const dx = push(p.clientX, rect.left, rect.right), dy = push(p.clientY, rect.top, rect.bottom);
    if ((dx || dy) && act.far) { V.x += dx * 9; V.y += dy * 9; applyView(); act.move(p); }
    requestAnimationFrame(edgePan);
  }

  function dragNodes(e, id) {
    const toggle = e.shiftKey || e.ctrlKey || e.metaKey, had = S.sel.has(id);
    if (!had) V.select([id], toggle);
    let ids = null, start = null, from = null, still = null, boxes = [], lead = null;
    return {
      name: 'move', edge: true, far: false, x0: e.clientX, y0: e.clientY,
      move(p) {
        if (!this.far) {
          if (Math.hypot(p.clientX - this.x0, p.clientY - this.y0) < 4) return;
          this.far = true;
          if (e.altKey) { const r = M.paste(M.copy([...S.sel]), null, [0, 0]); V.select(r.ids); V.sync(); id = r.ids[0]; }
          ids = new Set(S.sel);
          from = V.toWorld(this.x0, this.y0);
          boxes = frames.filter((f) => f.own && f.mine.some((k) => ids.has(k))).map((f) => ({ f, at: [f.x, f.y] }));
          for (const b of boxes) b.f.mine.forEach((k) => ids.add(k)); // a closed group moves as a whole
          start = new Map([...ids].filter((k) => !overview || !folded.has(k)).map((k) => [k, S.nodes.get(k).pos.slice()]));
          const held = folded.get(id);
          lead = held ? { at: [held.x, held.y], w: held.w, h: BOX_H } : { at: S.nodes.get(id).pos.slice(), w: V.nodes.get(id).w, h: V.nodes.get(id).h };
          still = snapLines(ids);
        }
        const q = V.toWorld(p.clientX, p.clientY);
        let dx = q[0] - from[0], dy = q[1] - from[1];
        const s = p.ctrlKey ? { dx, dy, lines: [] } : snap(still, lead, dx, dy);
        for (const [k, a] of start) { const n = S.nodes.get(k); n.pos = [Math.round(a[0] + s.dx), Math.round(a[1] + s.dy)]; if (!folded.has(k)) move(V.nodes.get(k), n); }
        for (const { f, at } of boxes) { f.x = Math.round(at[0] + s.dx); f.y = Math.round(at[1] + s.dy); if (overview) f.g.at = [f.x, f.y]; }
        guides(s.lines);
        drawWires(ids);
        drawGroups();
      },
      up() {
        guides([]);
        if (this.far) M.commit();
        else if (toggle && had) { S.sel.delete(id); V.selection(); CK.C.selected(); } else if (!toggle) {
          if (S.sel.size > 1) V.select([id]);
          const row = e.target.closest && e.target.closest('.pname') && e.target.closest('.port.in:not(.fixed):not(.lost)');
          if (row && row.closest('.ports')) V.suggest(id, row.dataset.port);
        }
      },
      cancel() { guides([]); if (start) { M.revert(); V.sync(); } }
    };
  }

  // Edges of the nodes that stay put, and port heights at the other end of connected wires.
  function snapLines(ids) {
    const xs = [], ys = [];
    const [x0, y0] = V.toWorld(rect.left, rect.top), [x1, y1] = V.toWorld(rect.right, rect.bottom);
    const things = [...V.nodes].filter(([k]) => !folded.has(k)).map(([k, v]) => [k, v, v.n.pos]);
    frames.forEach((f) => { if (f.own) things.push([f.mine[0], { w: f.w, h: BOX_H }, [f.x, f.y]]); });
    for (const [k, v, p] of things) {
      if (ids.has(k) || p[0] > x1 || p[1] > y1 || p[0] + v.w < x0 || p[1] + v.h < y0) continue;
      xs.push([p[0], p[1], v.h], [p[0] + v.w, p[1], v.h]);
      ys.push([p[1], p[0], v.w]);
    }
    const level = [];
    for (const x of related(ids)) {
      const w = x.w;
      if (w.lost || ids.has(w.from) === ids.has(w.to)) continue;
      const a = outAt(w.from, w.out), b = inAt(w.to, w.in);
      level.push(ids.has(w.from) ? b[1] - a[1] : a[1] - b[1]);
    }
    return { xs, ys, level };
  }
  function snap(still, v, dx, dy) {
    const tol = 5 / V.z, a = v.at, lines = [];
    const x = a[0] + dx, y = a[1] + dy;
    let bx = tol, by = tol, gx = null, gy = null;
    for (const q of still.xs) for (const w of [0, v.w]) { const d = q[0] - (x + w); if (Math.abs(d) < bx - 0.01) { bx = Math.abs(d); gx = [d, q]; } }
    for (const d of still.level) if (Math.abs(d - dy) < by) { by = Math.abs(d - dy); gy = [d - dy, null]; }
    if (!gy) for (const q of still.ys) { const d = q[0] - y; if (Math.abs(d) < by) { by = Math.abs(d); gy = [d, q]; } }
    if (gx) { const q = gx[1]; dx += gx[0]; lines.push([q[0], Math.min(q[1], y), q[0], Math.max(q[1] + q[2], y + v.h)]); }
    if (gy) { dy += gy[0]; if (gy[1]) { const q = gy[1]; lines.push([Math.min(q[1], x), q[0], Math.max(q[1] + q[2], x + v.w), q[0]]); } }
    return { dx, dy, lines };
  }
  function guides(lines) { over.querySelectorAll('.guide').forEach((g) => g.remove()); lines.forEach((l) => over.append(svg('path', { class: 'guide', d: `M${l[0]} ${l[1]}L${l[2]} ${l[3]}` }))); }

  function dragBox(e) {
    const base = new Set(S.sel), a = V.toWorld(e.clientX, e.clientY);
    return {
      name: 'box', edge: true, far: true,
      move(p) {
        const b = V.toWorld(p.clientX, p.clientY), r = [Math.min(a[0], b[0]), Math.min(a[1], b[1]), Math.max(a[0], b[0]), Math.max(a[1], b[1])];
        marquee.hidden = false;
        marquee.style.transform = `translate(${r[0] * V.z + V.x}px,${r[1] * V.z + V.y}px)`;
        marquee.style.width = (r[2] - r[0]) * V.z + 'px';
        marquee.style.height = (r[3] - r[1]) * V.z + 'px';
        const now = new Set(base);
        for (const f of frames) if (f.own && f.x < r[2] && f.x + f.w > r[0] && f.y < r[3] && f.y + BOX_H > r[1]) f.mine.forEach((k) => now.add(k));
        for (const [k, v] of V.nodes) { if (folded.has(k)) continue; const q = v.n.pos; if (q[0] < r[2] && q[0] + v.w > r[0] && q[1] < r[3] && q[1] + v.h > r[1]) now.add(k); }
        if (now.size !== S.sel.size || [...now].some((k) => !S.sel.has(k))) { S.sel = now; V.selection(); }
      },
      up() { marquee.hidden = true; CK.C.selected(); },
      cancel() { marquee.hidden = true; S.sel = base; V.selection(); }
    };
  }

  // A click on an input or output: what could be connected here?
  V.suggest = (id, port, anchor, side = 'in') => {
    const v = V.nodes.get(id), at = side === 'in' ? inAt(id, port) : outAt(id, port);
    const row = [...v.el.querySelectorAll('.port')].find((r) => r.dataset.port === port && r.dataset.side === side);
    const r = (anchor || (row && row.querySelector('.dot')) || v.el).getBoundingClientRect();
    const gap = side === 'in' ? -60 : 60;
    CK.palette({ x: r.left + 12, y: r.bottom + 18, at: at ? [at[0] + gap, at[1]] : [v.n.pos[0] + gap, v.n.pos[1]], wire: { side, id, port, near: true } });
  };

  // Pulls a wire. side is the fixed end: 'out' looks for an input, 'in' looks for an output.
  // was: the wire being moved, if any.
  function dragWire(e, side, id, port, was) {
    const path = svg('path', { class: `draw t-${side === 'out' ? M.flow(id, port) : M.inPort(S.nodes.get(id), port).type}` });
    over.append(path);
    if (was) { M.disconnect(was); syncWires(); }
    const fixed = side === 'out' ? outAt(id, port) : inAt(id, port);
    let target = null;
    // Mark every port once, so the choices are plain at a glance.
    const loops = M.along(id, side === 'out');
    const here = side === 'out' ? M.outPort(S.nodes.get(id), port) : M.inPort(S.nodes.get(id), port);
    const mark = () => V.nodes.forEach((v, k) => v.el.querySelectorAll('.port').forEach((r) => {
      if (r.dataset.side === side) { r.classList.toggle('no', !(k === id && r.dataset.port === port)); return; }
      const p = side === 'out' ? M.inPort(v.n, r.dataset.port) : M.outPort(v.n, r.dataset.port);
      const ok = !loops.has(k) && !p.broken && (side === 'out' ? M.fits(here, p) : M.fits(p, here));
      r.classList.toggle('ok', !!ok);
      r.classList.toggle('no', !ok);
    }));
    mark();
    const find = (x, y) => {
      const t = document.elementFromPoint(x, y), row = t && t.closest('.port'), box = t && t.closest('.node'), want = side === 'out' ? 'in' : 'out';
      if (row && row.dataset.side === want) return { id: row.closest('.node').dataset.id, port: row.dataset.port };
      const [wx, wy] = V.toWorld(x, y);
      let best = 26 / V.z, got = null;
      for (const [k, v] of V.nodes) {
        if (folded.has(k)) continue;
        const px = v.n.pos[0] + (want === 'out' ? v.w : 0);
        if (Math.abs(px - wx) > best) continue;
        const list = want === 'in' ? v.ins : v.outs;
        for (const p in list) { const d = Math.hypot(px - wx, v.n.pos[1] + list[p] - wy); if (d < best && (want === 'out' || M.inPort(v.n, p).wire !== false)) { best = d; got = { id: k, port: p }; } }
      }
      if (got) return got;
      if (!box || box.dataset.id === id) return null;
      // Anywhere on a node: the first free port that fits.
      const n = S.nodes.get(box.dataset.id), ps = M.ports(n), list = (want === 'in' ? ps.ins : ps.outs).filter((p) => p.wire !== false);
      const score = (p) => (want === 'in' ? M.fits(here, p) - (M.isWire(n.inputs[p.name]) ? 4 : 0) : M.fits(p, here));
      const top = list.slice().sort((a, b) => score(b) - score(a))[0];
      return top ? { id: n.id, port: top.name } : null;
    };
    const refusal = (t) => (side === 'out' ? M.refusal(id, port, t.id, t.port, new Set(loops.has(t.id) ? [id] : [])) : M.refusal(t.id, t.port, id, port, loops));
    const clean = () => { path.remove(); hint.hidden = true; V.nodes.forEach((v) => v.el.querySelectorAll('.port').forEach((r) => r.classList.remove('ok', 'no', 'aim'))); };
    let slow = 0, slowId = null;
    return {
      name: 'wire', edge: true, far: true,
      move(p) {
        const t = find(p.clientX, p.clientY), why = t && refusal(t);
        target = t && { id: t.id, port: t.port, why };
        const free = V.toWorld(p.clientX, p.clientY);
        const end = t && !why ? (side === 'out' ? inAt(t.id, t.port) : outAt(t.id, t.port)) : free;
        path.setAttribute('d', side === 'out' ? curve(fixed[0], fixed[1], end[0], end[1]) : curve(end[0], end[1], fixed[0], fixed[1]));
        path.classList.toggle('refused', !!why);
        V.nodes.forEach((v, k) => v.el.querySelectorAll('.port.aim').forEach((r) => { if (!t || k !== t.id || r.dataset.port !== t.port) r.classList.remove('aim'); }));
        if (t && !why) { const r = [...V.nodes.get(t.id).el.querySelectorAll('.port')].find((x) => x.dataset.port === t.port && x.dataset.side !== side); if (r) r.classList.add('aim'); }
        // Folded inputs open when a wire rests on the node.
        if ((t && t.id) !== slowId) { clearTimeout(slow); slowId = t && t.id; if (side === 'out' && slowId && !S.expanded.has(slowId)) slow = setTimeout(() => { S.expanded.add(slowId); V.sync(); mark(); }, 500); }
        const sink = side === 'out' ? t : { id, port }, more = sink && M.from(S.nodes.get(sink.id), sink.port).length;
        const text = why || (t && more ? (p.shiftKey ? 'Add to the wires here' : 'Replaces the wire here. Hold Shift to add') : '');
        hint.hidden = !text;
        if (text) { hint.textContent = text; hint.className = why ? 'no' : ''; hint.style.transform = `translate(${p.clientX - rect.left + 16}px,${p.clientY - rect.top + 18}px)`; }
      },
      up(p) {
        if (this.press && Math.hypot(p.clientX - e.clientX, p.clientY - e.clientY) < 4) { this.cancel(); V.suggest(this.pressId, this.press, null, this.pressSide); return; }
        this.move(p);
        clearTimeout(slow);
        clean();
        if (target && target.why) { if (was) restore(); CK.toast(target.why); return; }
        if (target) {
          if (side === 'out') M.connect(id, port, target.id, target.port, p.shiftKey);
          else M.connect(target.id, target.port, id, port, p.shiftKey || (was && M.from(S.nodes.get(id), port).length));
          M.commit();
          V.sync();
          return;
        }
        if (was) { M.commit(); V.sync(); return; }
        CK.palette({ x: p.clientX, y: p.clientY, wire: { side, id, port } });
      },
      cancel() { clearTimeout(slow); clean(); if (was) restore(); }
    };
    function restore() { M.revert(); V.sync(); }
  }

  function onDown(e) {
    if (act) return;
    mouse = { x: e.clientX, y: e.clientY };
    lastMove = e;
    const t = e.target;
    if (e.button === 1 || e.button === 2 || (space && e.button === 0)) { e.preventDefault(); begin(panFrom(e), e); return; }
    if (e.button) return;
    const node = t.closest('.node'), port = t.closest('.dot') && t.closest('.port'), wire = t.closest('.wire'), inField = t.closest('button, input, select, textarea, .slider, .curve, .lines');
    if (inField && node) { if (!S.sel.has(node.dataset.id)) V.select([node.dataset.id], e.shiftKey); return; }
    if (inField) return;
    if (document.activeElement && CK.isField(document.activeElement)) document.activeElement.blur();
    stage.focus({ preventScroll: true });
    getSelection().removeAllRanges();
    e.preventDefault();
    if (port) {
      const id = node.dataset.id, name = port.dataset.port, n = S.nodes.get(id);
      const press = (d) => Object.assign(d, { press: name, pressSide: port.dataset.side, pressId: id });
      if (port.dataset.side === 'out') { begin(press(dragWire(e, 'out', id, name)), e); requestAnimationFrame(edgePan); return; }
      const have = M.wires().filter((w) => w.to === id && w.in === name && !w.lost);
      const old = have[have.length - 1];
      if (!e.shiftKey && have.some((w) => folded.has(w.from))) { CK.toast('This input is fed from a collapsed group. Open that group to change it, or hold Shift to add a wire'); return; }
      if (e.altKey && old) { M.from(n, name); have.forEach(M.disconnect); M.commit(); V.sync(); return; }
      if (old && !e.shiftKey) begin(press(dragWire(e, 'out', old.from, old.out, old)), e); else begin(press(dragWire(e, 'in', id, name)), e);
      requestAnimationFrame(edgePan);
      return;
    }
    if (wire) {
      const w = V.wires.get(wire.dataset.wire).w;
      if (w.all) { const q = panFrom(e); q.up = function () { if (this.far) return; S.sel.clear(); S.selGroup = null; S.selWire = w.key; V.selection(); CK.C.selected(); }; begin(q, e); return; } // stands for several: open the group to change them
      if (e.altKey) { M.disconnect(w); M.commit(); V.sync(); return; }
      S.sel.clear(); S.selGroup = null; S.selWire = w.key; V.selection(); CK.C.selected();
      const [px, py] = V.toWorld(e.clientX, e.clientY), a = outAt(w.from, w.out), b = inAt(w.to, w.in), x0 = e.clientX, y0 = e.clientY;
      begin({ name: 'grab', move(p) {
        if (w.lost || Math.hypot(p.clientX - x0, p.clientY - y0) < 5) return;
        const nearEnd = !a || Math.hypot(b[0] - px, b[1] - py) <= Math.hypot(a[0] - px, a[1] - py);
        finish();
        begin(nearEnd ? dragWire(p, 'out', w.from, w.out, w) : dragWire(p, 'in', w.to, w.in, w), e);
        requestAnimationFrame(edgePan);
        act.move(p);
      } }, e);
      return;
    }
    if (node) { begin(dragNodes(e, node.dataset.id), e); requestAnimationFrame(edgePan); return; }
    const head = t.closest('.group > header');
    if (head) {
      const g = S.groups[+head.parentNode.dataset.group], own = frames[+head.parentNode.dataset.group].mine;
      V.select(own, e.shiftKey);
      S.selGroup = g;
      drawGroups();
      const d = dragNodes(e, own[0]);
      begin(Object.assign(d, { up() { guides([]); if (this.far) M.commit(); } }), e);
      requestAnimationFrame(edgePan);
      return;
    }
    if (e.shiftKey) { begin(dragBox(e), e); requestAnimationFrame(edgePan); return; }
    const p = panFrom(e);
    p.up = function () { if (!this.far && (S.sel.size || S.selWire || S.selGroup)) V.select([]); };
    begin(p, e);
  }
  function onMove(e) { mouse = { x: e.clientX, y: e.clientY }; if (act) { lastMove = e; later(); } }
  function onUp(e) {
    if (!act) return;
    const a = act;
    if (frame) { cancelAnimationFrame(frame); frame = 0; }
    if (a.move) a.move(e);
    if (act !== a) { const b = act; finish(); if (b.up) b.up(e); return; }
    finish();
    if (a.up) a.up(e);
    if (a.name === 'pan' && a.button === 2 && !a.far) CK.C.context(e);
  }
  V.cancel = () => { if (!act) return false; const a = act; finish(); if (a.cancel) a.cancel(); return true; };
  V.busy = () => !!act;
  V.space = (on) => { space = on; stage.classList.toggle('grab', on); };

  function onWheel(e) {
    if (e.target.closest('textarea')) return;
    const lines = e.target.closest('.lines');
    if (lines && lines.scrollHeight > lines.clientHeight && !e.ctrlKey) return;
    e.preventDefault();
    stopGlide();
    CK.tipHide();
    const unit = e.deltaMode === 1 ? 32 : e.deltaMode === 2 ? 400 : 1;
    if (e.deltaX && Math.abs(e.deltaX) > Math.abs(e.deltaY)) { V.x -= e.deltaX * unit; scheduleView(); return; }
    V.zoomAt(e.clientX, e.clientY, V.z * Math.exp(-clamp(e.deltaY * unit, -240, 240) * (e.ctrlKey ? 0.008 : 0.0016)), true);
  }

  function onOver(e) {
    if (act) return;
    const wire = e.target.closest('.wire'), port = e.target.closest('.port'), node = e.target.closest('.node');
    const keys = new Set();
    if (wire) keys.add(wire.dataset.wire);
    if (port && node && e.target.closest('.dot, .pname, .badge')) for (const x of related([node.dataset.id])) if (each(x.w).some((w) => (port.dataset.side === 'in' ? w.to === node.dataset.id && w.in === port.dataset.port : w.from === node.dataset.id && w.out === port.dataset.port))) keys.add(x.w.key);
    heat(keys);
    if (e.target.closest('[data-tip]')) return;
    if (port && node && e.target.closest('.dot, .pname, .badge')) CK.tipShow(port, () => portTip(node.dataset.id, port.dataset.port, port.dataset.side), 160);
    else if (wire) CK.tipShow(wire, () => { const x = V.wires.get(wire.dataset.wire); return x && x.w.all && x.w.all.length > 1 ? manyTip(x.w.all) : x && !x.w.lost ? portTip(x.w.from, x.w.out, 'out', x.w) : null; }, 500);
    else if (node && e.target.closest('.head') && !e.target.closest('input, button')) CK.tipShow(node, () => nodeTip(M.spec(S.nodes.get(node.dataset.id))), 900);
    else CK.tipHide();
  }
  const nodeTip = (spec) => spec && el('div', {}, el('b', { text: spec.name }), el('p', { text: spec.doc || '' }));
  function manyTip(all) {
    const names = [...new Set(all.map((w) => `${M.title(S.nodes.get(w.from))}: ${M.outPort(S.nodes.get(w.from), w.out).label}`))];
    return el('div', {}, el('b', { text: `${CK.big(all.length)} wires` }), el('ul', { class: 'sample' }, names.slice(0, 6).map((t) => el('li', { text: t }))), names.length > 6 && el('p', { class: 'dim', text: `and ${CK.big(names.length - 6)} more` }));
  }
  function portTip(id, port, side, w) {
    const n = S.nodes.get(id);
    if (!n) return null;
    const p = side === 'in' ? M.inPort(n, port) : M.outPort(n, port);
    const box = el('div', {}, el('b', {}, el('i', { class: `dot t-${p.type} a-${p.access || 'item'}` }), w ? `${M.title(n)}: ${p.label}` : p.label, el('small', { text: M.kind(p) })));
    if (p.doc) box.append(el('p', { text: p.doc }));
    if (side === 'out') {
      const o = M.output(id, port);
      if (o) {
        box.append(el('p', { class: 'strong', text: M.describe(o) }));
        if (o.sample && o.sample.length) box.append(el('ol', { class: 'sample', start: 0 }, o.sample.map((s) => el('li', { text: s }))), o.count > o.sample.length && el('p', { class: 'dim', text: `and ${CK.big(o.count - o.sample.length)} more` }));
      } else box.append(el('p', { class: 'dim', text: M.state(id).text || 'No result yet' }));
    } else {
      const from = M.from(n, port);
      if (from.length) box.append(el('p', { class: 'dim', text: 'From ' + from.map((r) => { const [a, b] = M.split(r), q = S.nodes.get(a); return q ? `${M.title(q)}: ${M.outPort(q, b).label}` : `${r}, which is missing`; }).join(', ') }));
      else if (p.default != null) box.append(el('p', { class: 'dim', text: `Default: ${W.showData(p.default) || 'empty'}` }));
      if (p.min != null || p.max != null) box.append(el('p', { class: 'dim', text: p.max == null ? `At least ${CK.num(p.min)}` : p.min == null ? `At most ${CK.num(p.max)}` : `From ${CK.num(p.min)} to ${CK.num(p.max)}` }));
    }
    return box;
  }
  V.nodeTip = nodeTip;

  function onDouble(e) {
    const t = document.elementFromPoint(e.clientX, e.clientY); // the stage holds the pointer, so e.target is always the stage
    if (!t || !stage.contains(t) || t.closest('button, input, select, textarea, .slider, .curve, .wire')) return;
    const node = t.closest('.node'), head = t.closest('.group > header');
    if (node) { if (t.closest('.title, .big, .note-text')) V.renameNode(node.dataset.id); return; }
    if (head && head.closest('.shut') && !t.closest('.gtitle')) { V.fold([S.groups[+head.parentNode.dataset.group]], false); return; }
    if (head) { V.renameGroup(S.groups[+head.parentNode.dataset.group]); return; }
    CK.palette({ x: e.clientX, y: e.clientY });
  }

  V.init = () => {
    stage = CK.$('#stage');
    world = CK.$('#world');
    groupLayer = CK.$('#groups');
    nodeLayer = CK.$('#nodes');
    wireLayer = CK.$('#wires');
    over = CK.$('#over');
    marquee = CK.$('#marquee');
    hint = CK.$('#hint');
    V.stage = stage;
    V.measure();
    new ResizeObserver(() => { const o = rect; V.measure(); if (o && o.left !== rect.left) { V.x += o.left - rect.left; applyView(); } else cull(); }).observe(stage);
    stage.addEventListener('pointerdown', onDown);
    const files = (e) => S.open && e.dataTransfer && [...e.dataTransfer.types].includes('Files');
    stage.addEventListener('dragover', (e) => { if (files(e)) { e.preventDefault(); e.dataTransfer.dropEffect = 'copy'; } });
    stage.addEventListener('drop', (e) => { if (files(e)) { e.preventDefault(); if (e.dataTransfer.files[0]) CK.C.dropFile(e.dataTransfer.files[0], V.toWorld(e.clientX, e.clientY)); } });
    stage.addEventListener('pointermove', onMove);
    stage.addEventListener('pointerup', onUp);
    stage.addEventListener('pointercancel', () => V.cancel());
    stage.addEventListener('wheel', onWheel, { passive: false });
    stage.addEventListener('pointerover', onOver);
    stage.addEventListener('pointerleave', () => { if (!act) { heat(new Set()); CK.tipHide(); } });
    stage.addEventListener('dblclick', onDouble);
    stage.addEventListener('contextmenu', (e) => e.preventDefault());
    // Cricket's menu opens as the button comes up, under the mouse, so the browser's own menu would be asked for on top of it.
    window.addEventListener('contextmenu', (e) => { if (!e.target.closest?.('input, textarea, [contenteditable]')) e.preventDefault(); }, true);
    stage.addEventListener('scroll', () => { stage.scrollLeft = stage.scrollTop = 0; });
    applyView();
  };
})();
