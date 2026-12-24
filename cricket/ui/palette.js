/* The search palette: names, keywords, numbers, ranges, formulas and text. */
(function () {
  'use strict';
  const CK = window.CK;
  const { el, S, M } = CK;

  // Every word must match somewhere; better places score higher.
  CK.match = (spec, query) => {
    const name = spec.name.toLowerCase(), keys = (spec.keywords || []).map((k) => String(k).toLowerCase()), cat = spec.category.toLowerCase(), doc = (spec.doc || '').toLowerCase();
    let total = 0;
    for (const w of query.toLowerCase().split(/\s+/).filter(Boolean)) {
      let s = 0;
      if (name === w) s = 120;
      else if (name.startsWith(w)) s = 100;
      else if (name.split(/[^a-z0-9]+/).some((x) => x.startsWith(w))) s = 80;
      else if (keys.includes(w)) s = 74;
      else if (name.includes(w)) s = 60;
      else if (keys.some((k) => k.startsWith(w))) s = 56;
      else if (spec.id.includes(w)) s = 50;
      else if (cat.startsWith(w)) s = 34;
      else if (w.length > 2 && doc.split(/[^a-z0-9]+/).some((x) => x.startsWith(w))) s = 24;
      else if (w.length > 1 && within(w, name)) s = 14;
      else return 0;
      total += s;
    }
    return total - name.length * 0.2;
  };
  const within = (w, name) => { let i = 0; for (const c of name) if (c === w[i]) i++; return i === w.length; };

  const nice = (a) => { const p = 10 ** Math.floor(Math.log10(a)); return +([1, 2, 5, 10, 20].map((k) => k * p).find((x) => x >= a * 1.5) || 20 * p).toPrecision(3); };
  CK.sliderFor = (v, port) => {
    const whole = Number.isInteger(v), a = Math.abs(v), top = a ? nice(a) : port && port.type === 'int' ? 10 : 100;
    const o = { value: v, min: v < 0 ? -top : 0, max: top, step: whole ? (a >= 1000 && v % 10 === 0 ? 10 : 1) : +(10 ** -CK.decimals(v)).toFixed(8) };
    if (port && port.type !== 'int' && whole && a && a <= 2) o.step = 0.1;
    if (port && port.min != null) o.min = Math.max(o.min, port.min);
    if (port && port.max != null) o.max = Math.min(Math.max(o.max, port.min || 0), port.max);
    if (port && port.type === 'int') o.step = 1;
    return o;
  };
  const formulaSpec = () => [...S.specs.values()].find((s) => ['formula', 'expression'].includes(s.id)) || [...S.specs.values()].find((s) => s.inputs.some((p) => /^(formula|expression)$/.test(p.name)));

  // Things made from what was typed: {type, name, doc, inputs, label}
  function special(text, port) {
    const t = text.trim(), out = [];
    const has = (id) => S.specs.has(id);
    const num = '(-?(?:\\d+\\.?\\d*|\\.\\d+))';
    let m;
    if (has('slider')) {
      if ((m = new RegExp(`^${num}\\s*(?:\\.\\.|<)\\s*${num}(?:\\s*(?:\\.\\.|<)\\s*${num})?$`).exec(t))) {
        const v = m.slice(1).filter((x) => x != null).map(Number), lo = v[0], hi = v[v.length - 1], mid = v.length === 3 ? v[1] : null;
        const step = Math.max(...v.map(CK.decimals)) ? 10 ** -Math.max(...v.map(CK.decimals)) : hi - lo <= 1 ? 0.01 : 1;
        if (hi > lo) out.push({ type: 'slider', name: `Slider from ${CK.num(lo)} to ${CK.num(hi)}`, doc: 'Lowest .. highest, or lowest .. value .. highest', inputs: { value: mid == null ? CK.round((lo + hi) / 2, step) : Math.min(hi, Math.max(lo, mid)), min: lo, max: hi, step } });
      } else if ((m = new RegExp(`^([A-Za-z][\\w ]*?)\\s*=\\s*${num}\\s*(mm)?$`).exec(t))) {
        const o = CK.sliderFor(+m[2], port);
        out.push({ type: 'slider', label: m[1][0].toUpperCase() + m[1].slice(1), name: `Slider "${m[1]}" at ${CK.num(o.value)}`, doc: `From ${CK.num(o.min)} to ${CK.num(o.max)}`, inputs: Object.assign(o, m[3] ? { unit: 'mm' } : {}) });
      } else if ((m = new RegExp(`^${num}\\s*(mm|deg|°)?$`).exec(t))) {
        const o = CK.sliderFor(+m[1], port);
        out.push({ type: 'slider', name: `Slider at ${CK.num(o.value)}`, doc: `From ${CK.num(o.min)} to ${CK.num(o.max)}, in steps of ${CK.num(o.step)}`, inputs: Object.assign(o, m[2] ? { unit: m[2] === 'mm' ? 'mm' : 'deg' } : {}) });
      }
    }
    if (has('text') && /^["']/.test(t)) out.push({ type: 'text', name: `Text "${t.replace(/^["']|["']$/g, '')}"`, doc: 'A piece of text', inputs: { value: t.replace(/^["']|["']$/g, '') } });
    if (has('note') && /^\/\//.test(t)) out.push({ type: 'note', name: `Note "${t.slice(2).trim()}"`, doc: 'Text on the canvas', inputs: { text: t.slice(2).trim() } });
    const f = formulaSpec();
    if (f && !out.length && t.length > 1 && /[-+*/^%<>(]/.test(t) && !/^[-+*/^%<>]/.test(t.replace(/^-/, '')) && /^[\w\s.+\-*/^%()<>=!,&|]+$/.test(t)) {
      const p = f.inputs.find((x) => /^(formula|expression)$/.test(x.name)) || f.inputs.find((x) => x.type === 'text');
      if (p) out.push({ type: f.id, name: `Formula: ${t}`, doc: f.doc, inputs: { [p.name]: t } });
    }
    return out;
  }

  // The control that suits an input, set to what the input holds now.
  function controlFor(n, port) {
    const raw = n.inputs[port.name], v = raw === undefined || M.isWire(raw) ? port.default : raw;
    const make = (type, inputs, name) => (S.specs.has(type) ? [{ type, inputs, label: port.label, name, doc: `Named "${port.label}" and connected to it`, port: S.specs.get(type).outputs[0].name }] : []);
    if (port.options) return make('choice', { options: port.options.map(String), value: String(v == null ? port.options[0] : v) }, 'Choice with these options');
    if (port.type === 'number' || port.type === 'int') { const o = CK.sliderFor(typeof v === 'number' ? v : 10, port); return make('slider', o, `Slider at ${CK.num(o.value)}`); }
    if (port.type === 'bool') return make('toggle', { value: !!v }, 'On / off switch');
    if (port.type === 'color') return make('colour', { value: v || '#c8a26a' }, 'Colour');
    if (port.type === 'text') return make('text', { value: v == null ? '' : String(v) }, 'Text');
    return [];
  }

  const LIKELY = ['slider', 'output', 'move', 'circle', 'extrude', 'loft', 'series', 'range', 'line', 'box'];
  let recent = CK.store.get('recent', []);

  // o: {x, y (client), at (world), text, wire: {side, id, port, near}}. near: a click on a port, so
  // nodes that are already in the recipe are offered too.
  CK.palette = (o) => {
    if (!S.open) return;
    const at = o.at || CK.V.toWorld(o.x, o.y), n = o.wire && S.nodes.get(o.wire.id);
    const here = n && (o.wire.side === 'out' ? M.outPort(n, o.wire.port) : M.inPort(n, o.wire.port));
    const partner = (spec) => { // the port of a new node that the wire will join
      if (!here) return null;
      const list = o.wire.side === 'out' ? spec.inputs : spec.outputs;
      let best = null, top = 0;
      list.forEach((p, i) => { const f = o.wire.side === 'out' ? M.fits(here, p) : M.fits(p, here); const s = f ? f * 10 + (p.required ? 4 : 0) - i * 0.1 : 0; if (s > top) { top = s; best = p; } });
      return best && { port: best, score: top };
    };
    const input = el('input', { class: 'find', type: 'text', role: 'combobox', 'aria-expanded': 'true', 'aria-controls': 'found', 'aria-label': 'Find a node', autocomplete: 'off', spellcheck: 'false', placeholder: here ? `Nodes that fit ${here.label.toLowerCase()} (${M.word(here.type)})` : 'Name, number, 0..10, or a formula' });
    const list = el('div', { class: 'found', id: 'found', role: 'listbox' });
    let items = [], rows = [], sel = 0;

    // Results or inputs of other nodes in this recipe that fit, the nearest first.
    function present(q) {
      if (!here || !o.wire.near) return [];
      const out = o.wire.side === 'out', mine = out ? [] : M.from(n, o.wire.port), found = [];
      for (const a of S.nodes.values()) {
        if (a === n || !M.spec(a) || (out ? M.reaches(a.id, n.id) : M.reaches(n.id, a.id))) continue;
        for (const p of out ? M.spec(a).inputs : M.spec(a).outputs) {
          const f = out ? M.fits(here, p) : M.fits(p, here), name = `${M.title(a)}: ${p.label.toLowerCase()}`;
          if (f < 2 || (out ? M.isWire(a.inputs[p.name]) : mine.includes(`${a.id}.${p.name}`)) || (out && !p.required) || (q && !name.toLowerCase().includes(q.toLowerCase()))) continue;
          found.push({ present: a.id, port: p.name, type: a.type, name, doc: '', far: Math.hypot(a.pos[0] - n.pos[0], a.pos[1] - n.pos[1]) - f * 100 });
        }
      }
      return found.sort((a, b) => a.far - b.far).slice(0, q ? 12 : 6);
    }

    function search() {
      const q = input.value.trim();
      items = special(q, o.wire && o.wire.side === 'in' ? here : null).filter((x) => !here || partner(S.specs.get(x.type)));
      if (here && o.wire.side === 'in' && !q) items.push(...controlFor(n, here));
      const nodes = [];
      for (const spec of S.specs.values()) {
        const p = partner(spec);
        if (here && !p) continue;
        const s = q ? CK.match(spec, q) : 1;
        if (s <= 0) continue;
        const again = recent.indexOf(spec.id), like = LIKELY.indexOf(spec.id);
        nodes.push({ type: spec.id, spec, name: spec.name, doc: spec.doc, port: p && p.port.name, to: p && p.port.label,
          score: s + (p ? p.score : 0) + (again >= 0 ? (q ? 6 : 40) - again * 0.5 : 0) + (!q && like >= 0 ? 12 - like : 0) });
      }
      nodes.sort((a, b) => b.score - a.score || S.categories.indexOf(a.spec.category) - S.categories.indexOf(b.spec.category));
      const own = present(q), first = items.length;
      items = items.concat(own, nodes.slice(0, 60));
      sel = 0;
      rows = items.map((it, i) => {
        const spec = S.specs.get(it.type);
        return el('div', { class: 'hit', role: 'option', id: 'hit' + i, 'aria-selected': String(!i), onclick: () => choose(i), onpointermove: () => mark(i) },
          CK.nodeIcon(spec.id, spec.category, 22), el('div', { class: 'grow' }, el('b', { text: it.name }), el('small', { text: it.doc || '' })), el('span', { class: 'cat', text: it.present ? '' : it.to ? (o.wire.side === 'out' ? 'to ' : 'from ') + it.to.toLowerCase() : spec.category }));
      });
      const shown = rows.slice(), title = (t) => el('p', { class: 'dim part', role: 'presentation', text: t });
      if (own.length) { if (nodes.length) shown.splice(first + own.length, 0, title('New node')); shown.splice(first, 0, title('Already in this recipe')); }
      list.replaceChildren(...shown);
      if (!items.length) list.append(el('p', { class: 'dim none', text: here ? 'No node with this name fits the wire' : 'Nothing found. Try a simpler word' }));
      list.scrollTop = 0;
    }
    function mark(i) {
      if (i === sel || !items.length) return;
      rows[sel].setAttribute('aria-selected', 'false');
      sel = (i + items.length) % items.length;
      rows[sel].setAttribute('aria-selected', 'true');
      input.setAttribute('aria-activedescendant', 'hit' + sel);
      rows[sel].scrollIntoView({ block: 'nearest' });
    }
    function choose(i) {
      const it = items[i];
      if (!it) return;
      CK.closePop();
      const more = o.wire && o.wire.side === 'in' && here.access && here.access !== 'item' && M.isWire(n.inputs[o.wire.port]);
      if (it.present) {
        if (o.wire.side === 'out') M.connect(n.id, o.wire.port, it.present, it.port); else M.connect(it.present, it.port, n.id, o.wire.port, more);
        M.commit(); CK.V.sync(); CK.V.select([n.id]); CK.V.stage.focus({ preventScroll: true });
        return;
      }
      const spec = S.specs.get(it.type), join = here && partner(spec);
      const port = join && (it.port || join.port.name);
      const made = CK.C.place(it.type, at, it.inputs, it.label, o.wire && { side: o.wire.side, port, near: o.wire.near });
      if (o.wire) {
        if (o.wire.side === 'out') M.connect(o.wire.id, o.wire.port, made.id, port);
        else M.connect(made.id, port, o.wire.id, o.wire.port, more);
      }
      CK.C.placed(made);
    }
    input.addEventListener('input', search);
    input.addEventListener('keydown', (e) => {
      if (e.key === 'ArrowDown') mark(sel + 1);
      else if (e.key === 'ArrowUp') mark(sel - 1);
      else if (e.key === 'Enter' || e.key === 'Tab') choose(sel);
      else return;
      e.preventDefault();
      e.stopPropagation();
    });
    CK.pop(el('div', { class: 'palette', role: 'dialog', 'aria-label': 'Add a node' }, el('div', { class: 'findbox' }, CK.icon('search'), input), list), { x: o.x - 12, y: o.y - 12 });
    input.value = o.text || '';
    search();
    // Results change the height, so place it again once filled.
    CK.place(input.closest('.pop'), o.x - 12, o.y - 12);
    input.focus();
  };
  CK.used = (type) => { recent = [type, ...recent.filter((x) => x !== type)].slice(0, 12); CK.store.set('recent', recent); };
})();
