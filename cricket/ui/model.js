/* The recipe being edited: nodes, wires, groups, history, and what fits what. */
(function () {
  'use strict';
  const CK = window.CK;

  const S = (CK.S = {
    specs: new Map(), library: {}, categories: [], examples: [], components: [], version: '', host: '',
    open: false, ref: null, name: 'Untitled', doc: '', extra: {},
    nodes: new Map(), groups: [],
    sel: new Set(), selWire: null, selGroup: null,
    result: null, expanded: new Set(),
    shown: new Set(), show: { all: false, follow: false, numbers: false } // what is highlighted in SketchUp
  });
  const M = (CK.M = {});
  const listeners = [];
  M.on = (fn) => listeners.push(fn);
  const emit = (what, info) => listeners.forEach((f) => f(what, info || {}));

  // ---- reading and writing recipes -----------------------------------------
  const isWire = (v) => !!v && typeof v === 'object' && !Array.isArray(v) && 'from' in v;
  M.isWire = isWire;
  M.split = (ref) => { const s = String(ref).replace(/^@/, ''); const i = s.indexOf('.'); return i < 0 ? [s, null] : [s.slice(0, i), s.slice(i + 1)]; };
  const SHORT = /^@[A-Za-z][A-Za-z0-9_]*(\.[a-z0-9_]+)?$/;

  function tidyValue(v) {
    if (typeof v === 'string' && SHORT.test(v)) return { from: v.slice(1) };
    if (Array.isArray(v) && v.length && v.every((x) => typeof x === 'string' && x[0] === '@')) return { from: v.map((x) => x.slice(1)) };
    return v;
  }
  function readNode(raw) {
    const n = Object.assign({}, raw, { id: String(raw.id), type: String(raw.type), inputs: {} });
    for (const k in raw.inputs || {}) if (raw.inputs[k] != null) n.inputs[k] = tidyValue(raw.inputs[k]);
    n.pos = Array.isArray(raw.pos) && raw.pos.length >= 2 && raw.pos.every((x) => isFinite(x)) ? [+raw.pos[0], +raw.pos[1]] : null;
    return n;
  }
  // Every wire names its port, so nothing else has to care about "the first output".
  function namePorts() {
    const full = (r) => {
      const [id, port] = M.split(r);
      if (port) return id + '.' + port;
      const n = S.nodes.get(id), spec = n && S.specs.get(n.type);
      return spec && spec.outputs[0] ? id + '.' + spec.outputs[0].name : id;
    };
    for (const n of S.nodes.values()) for (const k in n.inputs) {
      const v = n.inputs[k];
      if (isWire(v)) n.inputs[k] = { from: Array.isArray(v.from) ? v.from.map(full) : full(v.from) };
    }
  }
  // ---- nodes made of other nodes (core/blocks.rb): their definitions are in the recipe, S.library has the person's own ----------
  const MINE = 'my:';
  M.mine = (n) => n.type.startsWith(MINE);
  const blockSpec = (id, b) => ({ id, name: b.name, category: S.library[id] ? 'My nodes' : 'In this recipe', doc: b.doc || '', keywords: [], control: false, inputs: b.inputs.map((p) => Object.assign({ label: p.name }, p)), outputs: b.outputs.map((p) => Object.assign({ label: p.name }, p)) });
  M.blockSpecs = () => {
    for (const id of [...S.specs.keys()]) if (id.startsWith(MINE)) S.specs.delete(id);
    for (const id in S.library) S.specs.set(id, blockSpec(id, S.library[id][id]));
    for (const id in S.extra.blocks || {}) S.specs.set(id, blockSpec(id, S.extra.blocks[id]));
  };
  // The own node that a 'Repeat a node' runs (core/rounds.rb).
  M.repeats = (n) => {
    if (n.type !== 'loop') return null;
    const all = S.extra.blocks || {}, want = String((n.inputs || {}).node || '').trim();
    return all[want] ? want : Object.keys(all).find((id) => String(all[id].name).toLowerCase() === want.toLowerCase()) || null;
  };
  // The definition of a node written in Ruby (core/script.rb), or null.
  M.script = (n) => { const b = (S.extra.blocks || {})[n.type]; return b && b.code != null ? b : null; };
  M.ownNames = () => Object.values(S.extra.blocks || {}).map((b) => b.name);
  const usedBlocks = (nodes) => {
    const all = S.extra.blocks || {}, out = {}, kinds = (n) => [n.type, M.repeats(n)].filter(Boolean), todo = [...(nodes || S.nodes.values())].flatMap(kinds);
    while (todo.length) { const id = todo.pop(); if (id.startsWith(MINE) && all[id] && !out[id]) { out[id] = all[id]; todo.push(...(all[id].nodes || []).flatMap(kinds)); } }
    return out;
  };
  M.fetchBlock = (id, from) => { const src = from || S.library[id]; if (src && id.startsWith(MINE) && !(S.extra.blocks || {})[id]) S.extra.blocks = Object.assign({}, src, S.extra.blocks); };
  M.inLibrary = (id) => { const a = S.library[id]; return !a ? 'no' : same(a[id], (S.extra.blocks || {})[id]) ? 'same' : 'other'; };
  // What a port does to its list: core/port_lists.rb.
  M.LISTS = [['reverse', 'Reverse', 'R'], ['simplify', 'Simplify', 'S'], ['flatten', 'Flatten', 'F'], ['graft', 'Graft', 'G']];
  M.listWays = (n, side, port) => (n.lists && n.lists[side + '.' + port]) || [];
  M.draft = () => S.extra.draft || null;
  M.leftOut = (n) => !!M.draft() && n.type === 'output' && n.draft !== 'keep' && (n.draft === 'skip' || (M.draft().skip || []).includes(n.id)) && !(S.result && S.result.nodes && S.result.nodes[n.id] && S.result.nodes[n.id].outputs);

  const spot = (at) => Array.isArray(at) && at.length === 2 && at.every(Number.isFinite);
  function fill(g) {
    S.name = g.name || 'Untitled';
    S.doc = g.doc || '';
    S.extra = {};
    for (const k in g) if (!['cricket', 'name', 'doc', 'nodes', 'groups'].includes(k)) S.extra[k] = g[k];
    M.blockSpecs();
    S.nodes = new Map();
    for (const raw of g.nodes || []) if (raw && raw.id != null) { const n = readNode(raw); S.nodes.set(n.id, n); }
    S.groups = (g.groups || []).map((x) => Object.assign({}, x, { title: x.title || x.name || '', nodes: (x.nodes || []).filter((id) => S.nodes.has(id)) })).filter((x) => x.nodes.length);
    S.groups.forEach((x) => { if (x.at && !spot(x.at)) delete x.at; });
    S.selGroup = null; // the groups are new objects
    namePorts();
    for (const id of [...S.sel]) if (!S.nodes.has(id)) S.sel.delete(id);
    S.selWire = null;
    for (const id of [...S.shown]) if (!S.nodes.has(id)) S.shown.delete(id);
  }
  function nodeOut(n) {
    const o = Object.assign({}, n);
    if (!o.label) delete o.label;
    if (!o.publish) delete o.publish;
    if (!o.show_when) delete o.show_when;
    if (!o.number_box) delete o.number_box;
    if (!o.handle) delete o.handle;
    if (!o.off) delete o.off;
    if (!o.draft) delete o.draft;
    if (!o.quiet) delete o.quiet;
    if (!o.lists || !Object.keys(o.lists).length) delete o.lists;
    if (!o.note) delete o.note;
    if (!o.pos) delete o.pos; else o.pos = o.pos.map((x) => Math.round(x));
    if (!Object.keys(o.inputs).length) delete o.inputs;
    return o;
  }
  M.data = () => {
    const g = Object.assign({ cricket: 1, name: S.name }, S.extra);
    if (S.doc) g.doc = S.doc;
    g.nodes = [...S.nodes.values()].map(nodeOut);
    if (S.groups.length) g.groups = S.groups;
    if (g.blocks) { g.blocks = usedBlocks(); if (!Object.keys(g.blocks).length) delete g.blocks; }
    if (!g.draft) delete g.draft;
    return g;
  };

  // ---- history ----------------------------------------------------------------
  // A step is the text of every node, of which unchanged ones are shared between steps, and of the rest of the recipe.
  let undo = [], redo = [], last = null, lastKey = null, lastTime = 0;
  const snap = () => {
    const g = M.data(), was = last && last.nodes, nodes = new Map();
    let same = !!was && was.size === g.nodes.length;
    const order = same ? was.keys() : null;
    for (const n of g.nodes) {
      const text = JSON.stringify(n), old = was && was.get(n.id);
      if (old !== text || (same && order.next().value !== n.id)) same = false;
      nodes.set(n.id, old === text ? old : text);
    }
    g.nodes = [];
    const rest = JSON.stringify(g);
    return same && last.rest === rest ? last : { nodes, rest: last && last.rest === rest ? last.rest : rest };
  };
  const read = (s) => { const g = JSON.parse(s.rest); g.nodes = [...s.nodes.values()].map((t) => JSON.parse(t)); return g; };
  // What the engine cares about: no positions, titles or notes.
  const engineView = (g) => JSON.stringify([g.nodes.filter((n) => n.type !== 'note').map((n) => [n.id, n.type, n.inputs, n.publish, n.label, n.off, n.draft, n.lists]), g.draft, g.blocks]);

  // Is there nothing in this change that the engine has to know? Only nodes that differ are looked at.
  const cosmetic = (a, b) => {
    const cut = (s) => { const g = JSON.parse(s.rest), nodes = []; for (const [id, t] of s.nodes) if ((s === a ? b : a).nodes.get(id) !== t) nodes.push(JSON.parse(t)); g.nodes = nodes; return engineView(g); };
    if (cut(a) !== cut(b)) return false;
    const both = (s, o) => [...s.nodes.keys()].filter((id) => o.nodes.has(id) && !/"type":"note"/.test(o.nodes.get(id)));
    return both(a, b).join() === both(b, a).join(); // the same order
  };

  M.canUndo = () => undo.length > 0;
  M.canRedo = () => redo.length > 0;

  M.load = (g, opts) => {
    const o = opts || {};
    const was = S.nodes;
    fill(g);
    if (o.keep) for (const n of S.nodes.values()) if (!n.pos && was.get(n.id)) n.pos = was.get(n.id).pos;
    S.open = true;
    if (!o.keep) { undo = []; redo = []; S.sel.clear(); S.expanded.clear(); S.shown.clear(); S.result = null; }
    else if (last) { undo.push(last); redo = []; }
    M.rebase();
  };
  // Call after layout has filled in positions: that is not a step to undo.
  M.rebase = () => { last = snap(); lastKey = null; emit('history'); };
  M.close = () => { S.open = false; S.nodes = new Map(); S.groups = []; S.sel.clear(); S.selWire = null; S.result = null; S.ref = null; undo = []; redo = []; last = null; };

  // Call after every finished change. Changes with the same key close together are one step.
  M.commit = (key, quiet) => {
    const now = snap();
    if (now === last) return false;
    const same = key && key === lastKey && performance.now() - lastTime < 700;
    if (!same) { undo.push(last); if (undo.length > 200) undo.shift(); }
    redo = [];
    const before = last || { nodes: new Map(), rest: '{}' };
    last = now;
    lastKey = key || null;
    lastTime = performance.now();
    emit('history');
    if (!quiet) emit('change', { cosmetic: cosmetic(before, now) });
    return true;
  };
  function travel(from, to) {
    if (!from.length) return false;
    to.push(last);
    const before = last;
    last = from.pop();
    lastKey = null;
    fill(read(last));
    emit('history');
    emit('change', { cosmetic: cosmetic(before, last) });
    return true;
  }
  // Drops changes that were not committed (a cancelled drag).
  M.revert = () => { const sel = new Set(S.sel); fill(read(last)); S.sel = new Set([...sel].filter((id) => S.nodes.has(id))); };
  M.undo = () => travel(undo, redo);
  M.redo = () => travel(redo, undo);

  // ---- saved settings: named sets of control values, kept in the recipe (core/states.rb) ----------
  const saveKeys = (n) => { const s = M.spec(n); return [s.inputs.some((p) => p.name === 'value') ? 'value' : 'points'].concat(s.inputs.some((p) => p.name === 'smooth') ? ['smooth'] : []); };
  const controlNow = (n) => { const o = {}; saveKeys(n).forEach((k) => { const v = n.inputs[k]; o[k] = v != null ? v : M.spec(n).inputs.find((p) => p.name === k).default; }); return o; };
  const shownControls = () => [...S.nodes.values()].filter((n) => n.publish && M.spec(n));
  const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
  M.states = () => S.extra.states || [];
  M.canSave = () => shownControls().length > 0;
  M.activeState = () => { const now = shownControls(); return now.length ? M.states().find((s) => now.every((n) => { const v = s.values[n.id], c = controlNow(n); return v && Object.keys(c).every((k) => same(v[k], c[k])); })) || null : null; };
  M.saveState = (name) => {
    const s = { name: name.trim().slice(0, 60), values: {} };
    if (!s.name || !M.canSave()) return false;
    shownControls().forEach((n) => { s.values[n.id] = JSON.parse(JSON.stringify(controlNow(n))); });
    const list = M.states().slice(), at = list.findIndex((x) => x.name.toLowerCase() === s.name.toLowerCase());
    if (at < 0) list.push(s); else list[at] = s;
    S.extra.states = list;
    return true;
  };
  M.removeState = (s) => { S.extra.states = M.states().filter((x) => x !== s); if (!S.extra.states.length) delete S.extra.states; };
  M.renameState = (s, name) => {
    const to = name.trim().slice(0, 60);
    if (!to || M.states().some((x) => x !== s && x.name.toLowerCase() === to.toLowerCase())) return false;
    S.extra.states = M.states().map((x) => (x === s ? Object.assign({}, x, { name: to }) : x));
    return true;
  };
  // A control that was removed or changed its type since is left as it is.
  M.loadState = (s) => {
    for (const id in s.values) {
      const n = S.nodes.get(id);
      if (!n || !M.spec(n) || !M.spec(n).control) continue;
      const now = controlNow(n), v = s.values[id], options = n.type === 'choice' && (n.inputs.options || ['A', 'B']);
      for (const k in now) if (k in v && typeof v[k] === typeof now[k] && Array.isArray(v[k]) === Array.isArray(now[k]) && (!options || options.map(String).includes(String(v[k])))) n.inputs[k] = JSON.parse(JSON.stringify(v[k]));
    }
  };

  // A slider that Entity Info shows as a box to type in; core/slider_info.rb decides the same. SketchUp's box has two decimals.
  M.tooFine = (n) => ['min', 'max', 'step'].some((k) => CK.decimals(+M.held(n, k)) > 2);
  // A length typed in Entity Info may go past Max, and Max goes along: SliderInfo.widen.
  M.widen = (n, v) => {
    if (n.type !== 'slider' || !n.number_box || typeof v !== 'number' || M.held(n, 'unit') !== 'mm' || M.tooFine(n)) return;
    const lo = +M.held(n, 'min'), hi = +M.held(n, 'max');
    if (v > Math.max(lo, hi)) M.set(n, lo > hi ? 'min' : 'max', Math.ceil(v));
  };
  // Whether somebody chose the place of the handle in the model, or Cricket finds it (core/handles.rb).
  M.handlePlaced = (n) => !!n.handle && typeof n.handle === 'object';
  CK.TOO_FINE = "SketchUp's box has two decimals. These steps are finer, so this stays a slider";

  // ---- when Entity Info shows a control or button (core/conditions.rb decides the same in SketchUp) ----------
  const WAYS = ['is', 'is_not', 'above', 'below'], LEADS = ['toggle', 'choice', 'slider'], BUTTONS = ['picture', 'table_file', 'cut_file', 'drawing_set', 'export'];
  M.inInfo = (n) => !!n && !!M.spec(n) && (M.spec(n).control ? !!n.publish : BUTTONS.includes(n.type));
  M.held = (n, key) => { const v = n.inputs[key]; return v != null ? v : M.spec(n).inputs.find((p) => p.name === key).default; };
  const listed = (v) => (Array.isArray(v) ? v : [v]);
  const leadsBack = (n, first) => { const seen = [n.id]; for (let id = first; id; id = ((S.nodes.get(id) || {}).show_when || {}).node) { if (seen.includes(id)) return true; seen.push(id); } return false; };
  // The controls that a condition of this node can look at: those in Entity Info first.
  M.leads = (n) => [...S.nodes.values()].filter((x) => x !== n && LEADS.includes(x.type) && M.spec(x) && !leadsBack(n, x.id)).sort((a, b) => !!b.publish - !!a.publish);
  // The condition of a node taken apart, or null when it has none or it cannot be right: then the node is always shown.
  M.rule = (n) => {
    const w = n.show_when;
    if (!w || typeof w !== 'object' || !M.spec(n) || !(M.spec(n).control || BUTTONS.includes(n.type))) return null;
    const ways = WAYS.filter((k) => k in w), way = ways[0], lead = S.nodes.get(w.node);
    if (ways.length !== 1 || Object.keys(w).length !== 2 || !lead || !LEADS.includes(lead.type) || leadsBack(n, w.node)) return null;
    const list = listed(w[way]), side = way === 'above' || way === 'below', number = (v) => typeof v === 'number';
    if (!list.length || (side && (lead.type !== 'slider' || !number(w[way])))) return null;
    if (lead.type === 'toggle' ? !list.every((v) => typeof v === 'boolean') : lead.type === 'slider' ? !list.every(number) : !list.every((v) => listed(M.held(lead, 'options')).map(String).includes(String(v)))) return null;
    return { lead, way, list };
  };
  M.hidden = (n) => {
    const r = M.rule(n);
    if (!r) return false;
    const v = M.held(r.lead, 'value');
    if (r.lead.type === 'slider' && typeof v !== 'number') return M.hidden(r.lead);
    const hit = r.lead.type === 'choice' ? r.list.map(String).includes(String(v)) : r.list.includes(v);
    const met = r.way === 'above' ? v > r.list[0] : r.way === 'below' ? v < r.list[0] : hit === (r.way === 'is');
    return !met || M.hidden(r.lead);
  };
  M.ruleText = (n) => {
    const r = M.rule(n);
    if (!r) return '';
    if (r.lead.type === 'toggle') return `${M.title(r.lead)} is ${r.list.includes(r.way === 'is') ? 'on' : 'off'}`;
    return `${M.title(r.lead)} is ${{ is: '', is_not: 'not ', above: 'above ', below: 'below ' }[r.way]}${r.list.join(' or ')}`;
  };

  // ---- nodes --------------------------------------------------------------------
  M.spec = (n) => S.specs.get(n.type);
  M.picked = (n) => { const l = n.inputs.link; return l && l.ids ? l.ids.map((_, i) => (l.names && l.names[i]) || `Thing ${i + 1}`) : []; };
  M.showable = (n) => !!n && !!M.spec(n) && !M.spec(n).control && n.type !== 'note';
  const DRAWN = ['point', 'vector', 'plane', 'curve', 'surface', 'mesh', 'geometry'];
  // Is the result of this node highlighted in SketchUp?
  M.shows = (id) => {
    const n = S.nodes.get(id);
    if (!M.showable(n)) return false;
    return S.shown.has(id) || (S.show.follow && S.sel.has(id)) || (S.show.all && n.type !== 'output' && M.spec(n).outputs.some((p) => DRAWN.includes(p.type)));
  };
  M.title = (n) => n.label || (M.spec(n) ? M.spec(n).name : n.type);
  M.freeId = (type, taken) => {
    const plain = type.replace(MINE, ''), base = /^[A-Za-z][A-Za-z0-9_]*$/.test(plain) ? plain : 'node';
    for (let i = 1; ; i++) { const id = `${base}_${i}`; if (!S.nodes.has(id) && !(taken && taken.has(id))) return id; }
  };
  M.add = (type, pos, inputs, label) => {
    const n = { id: M.freeId(type), type, inputs: Object.assign({}, inputs), pos: pos.map(Math.round) };
    if (label) n.label = label;
    M.fetchBlock(type);
    S.nodes.set(n.id, n);
    return n;
  };
  M.remove = (ids) => {
    const gone = new Set(ids);
    for (const id of gone) { S.nodes.delete(id); S.sel.delete(id); S.expanded.delete(id); S.shown.delete(id); }
    for (const n of S.nodes.values()) for (const k in n.inputs) {
      if (isWire(n.inputs[k])) setFrom(n, k, M.from(n, k).filter((r) => !gone.has(M.split(r)[0])));
    }
    for (const n of S.nodes.values()) if (n.show_when && gone.has(n.show_when.node)) delete n.show_when;
    S.groups.forEach((g) => { g.nodes = g.nodes.filter((id) => !gone.has(id)); });
    S.groups = S.groups.filter((g) => g.nodes.length);
  };
  M.set = (n, port, value) => { if (value === undefined || value === null) delete n.inputs[port]; else n.inputs[port] = value; };

  // The chosen formula, curve and so on of a node with ready-made choices: {port, now}.
  M.choice = (n) => {
    const s = M.spec(n), port = s && s.inputs.find((p) => p.gallery);
    if (!port) return null;
    const v = n.inputs[port.name], name = v === undefined || isWire(v) ? port.default : v;
    return { port, now: port.gallery.find((g) => g.value === name) || null, asks: port.gallery.some((g) => g.asks) };
  };
  const LETTER = /^[a-d]$/;
  // Inputs a to d get the names and defaults of the chosen formula. Those it has no use for are left out.
  const asked = (n, spec) => {
    const c = M.choice(n);
    if (!c || !c.asks) return spec.inputs.slice();
    return spec.inputs.flatMap((p) => {
      if (!LETTER.test(p.name)) return [p];
      const a = c.now && c.now.asks && c.now.asks[p.name];
      if (a) return [Object.assign({}, p, { label: a.unit && a.unit !== 'mm' ? `${a.label} (${a.unit})` : a.label, default: a.default })];
      return isWire(n.inputs[p.name]) ? [Object.assign({}, p, { label: 'Not used' })] : [];
    });
  };
  // The inputs to change for another choice: numbers typed for the old one go, wires stay.
  M.choose = (n, value) => {
    const c = M.choice(n), out = { [c.port.name]: value };
    if (c.asks) for (const k in n.inputs) if (LETTER.test(k) && !isWire(n.inputs[k])) out[k] = undefined;
    return out;
  };

  // Ports, including ones the recipe uses but this version does not know.
  // used: M.usedOuts(), for who asks this of every node. Going through all wires for each of them takes minutes in a large recipe.
  M.usedOuts = () => { const used = new Map(); for (const w of M.wires()) (used.get(w.from) || used.set(w.from, []).get(w.from)).push(w.out); return used; };
  M.ports = (n, used = M.usedOuts()) => {
    const spec = M.spec(n);
    const ins = spec ? asked(n, spec) : [], outs = spec ? spec.outputs.slice() : [];
    for (const k in n.inputs) if (!ins.some((p) => p.name === k) && !(spec && LETTER.test(k) && M.choice(n))) ins.push({ name: k, type: 'any', label: k, broken: true });
    for (const out of used.get(n.id) || []) if (!outs.some((p) => p.name === out)) outs.push({ name: out, type: 'any', label: out || '?', broken: true });
    return { ins, outs };
  };
  M.inPort = (n, name) => { const s = M.spec(n); return (s && (asked(n, s).find((p) => p.name === name) || s.inputs.find((p) => p.name === name))) || { name, type: 'any', label: name, broken: true }; };
  M.outPort = (n, name) => { const s = M.spec(n); return (s && s.outputs.find((p) => p.name === name)) || { name, type: 'any', label: name || '?', broken: true }; };

  // ---- wires ----------------------------------------------------------------------
  M.from = (n, k) => { const v = n.inputs[k]; return isWire(v) ? [].concat(v.from) : []; };
  function setFrom(n, k, refs) {
    if (!refs.length) delete n.inputs[k];
    else n.inputs[k] = { from: refs.length === 1 ? refs[0] : refs };
  }
  M.wires = () => {
    const out = [];
    for (const n of S.nodes.values()) for (const k in n.inputs) if (isWire(n.inputs[k])) {
      const seen = {};
      M.from(n, k).forEach((r) => {
        const [id, port] = M.split(r);
        const base = `${r}>${n.id}.${k}`;
        const key = base + (seen[base] = (seen[base] || 0) + 1);
        out.push({ key, ref: r, from: id, out: port, to: n.id, in: k, lost: !S.nodes.has(id) });
      });
    }
    return out;
  };
  M.connect = (from, out, to, input, append) => {
    const n = S.nodes.get(to), ref = `${from}.${out}`, old = M.from(n, input);
    if (append && old.length) { if (!old.includes(ref)) setFrom(n, input, old.concat(ref)); } else setFrom(n, input, [ref]);
  };
  M.disconnect = (w) => {
    const n = S.nodes.get(w.to);
    if (!n) return;
    const refs = M.from(n, w.in), i = refs.indexOf(w.ref);
    if (i >= 0) refs.splice(i, 1);
    setFrom(n, w.in, refs);
  };
  // This node and every node after it, along the wires. back: before it. Ask once for all nodes, not for each of them.
  M.along = (id, back) => {
    const next = new Map(), seen = new Set(), todo = [id];
    for (const w of M.wires()) { const [a, b] = back ? [w.to, w.from] : [w.from, w.to]; (next.get(a) || next.set(a, []).get(a)).push(b); }
    while (todo.length) { const x = todo.pop(); if (seen.has(x)) continue; seen.add(x); for (const y of next.get(x) || []) todo.push(y); }
    return seen;
  };
  M.reaches = (a, b) => M.along(a).has(b); // is there a path of wires from node a to node b?

  // 0 = refused, 1 = converted, 2 = the same kind. Mirrors core/coerce.rb.
  const FITS = {
    number: ['int', 'bool', 'text', 'vector', 'point', 'curve'], int: ['number', 'bool', 'text'],
    bool: ['number', 'int', 'text'], text: ['number', 'int', 'bool', 'color', 'point', 'vector'], color: ['text'],
    point: ['vector', 'plane', 'text', 'geometry'], vector: ['point', 'plane', 'number', 'int', 'curve', 'text'],
    plane: ['point', 'vector', 'geometry'], curve: ['geometry'], surface: ['geometry'], mesh: ['surface', 'curve', 'geometry'],
    field: ['mesh', 'surface', 'curve', 'point', 'plane', 'geometry'],
    geometry: ['mesh', 'curve', 'surface', 'point', 'vector', 'plane'], transform: ['vector', 'point', 'plane', 'geometry']
  };
  const SAME = [['number', 'int'], ['point', 'vector'], ['geometry', 'mesh'], ['text', 'color']];
  M.fits = (out, input) => {
    if (input.wire === false) return 0;
    if (out.type === input.type) return 3;
    if (out.type === 'any' || input.type === 'any') return 1;
    if (!(FITS[input.type] || []).includes(out.type)) return 0;
    return SAME.some((s) => s.includes(out.type) && s.includes(input.type)) || input.type === 'geometry' ? 2 : 1;
  };
  const WORDS = { int: 'whole number', bool: 'yes / no', number: 'number', any: 'anything', geometry: 'geometry', color: 'colour', text: 'text' };
  M.word = (t) => WORDS[t] || t;
  M.kind = (p) => { const w = M.word(p.type), a = p.access; return a === 'list' ? `list, ${w}` : a === 'grid' ? `list of lists, ${w}` : a === 'tree' ? `${w}, any nesting` : w; };
  M.an = (t) => (/^[aeiou]/.test(M.word(t)) ? 'an ' : ['text', 'geometry', 'anything'].includes(M.word(t)) ? '' : 'a ') + M.word(t);

  // Why a wire cannot go here, or null when it can.
  // after: M.along(to), for who asks this again and again.
  M.refusal = (from, out, to, input, after) => {
    if (from === to) return 'A node cannot feed itself';
    const a = S.nodes.get(from), b = S.nodes.get(to);
    const po = M.outPort(a, out), pi = M.inPort(b, input);
    if (pi.wire === false) return `${pi.label} is a setting, not a connection`;
    if (pi.broken || po.broken) return 'This port no longer exists';
    if (!M.fits(po, pi)) return `${pi.label} needs ${M.an(pi.type)}, not ${M.an(po.type)}${pi.type === 'curve' && po.type === 'number' ? '. A Profile editor gives a curve you can shape' : ''}`;
    if ((after || M.along(to)).has(from)) return 'That would make a loop';
    return null;
  };

  // ---- results ----------------------------------------------------------------------
  // Worked out only when somebody asks. Also a node of your own with a Parts list inside.
  M.onClick = (n) => !!n && (n.type === 'parts_list' || ((S.extra.blocks || {})[n.type] ? Object.values(usedBlocks([n])).some((b) => (b.nodes || []).some((x) => x.type === 'parts_list')) : false));
  M.state = (id) => {
    const r = S.result && S.result.nodes && S.result.nodes[id];
    if (!r) return { kind: '', text: '' };
    if (r.later === 'click') return { kind: 'wait', text: M.onClick(S.nodes.get(id)) ? 'Not worked out yet. Press Work out the list' : "Waiting for 'the parts list'" };
    if (r.later === 'gate') return { kind: 'wait', text: S.nodes.get(id).type === 'data_gate' ? 'Off: what comes after it waits' : "Waiting for 'a Data gate that is off'" };
    if (r.later) return { kind: 'wait', text: 'Works this out when you stop changing things' };
    if (r.error) return /^Waiting for '/.test(r.error) ? { kind: 'wait', text: r.error } : { kind: 'err', text: r.error };
    if (r.warning) return { kind: 'warn', text: r.warning };
    return { kind: '', text: '' };
  };
  M.output = (id, port) => { const r = S.result && S.result.nodes && S.result.nodes[id]; return (r && r.outputs && r.outputs[port]) || null; };
  M.depth = (id, port) => {
    const o = M.output(id, port);
    if (o) return Math.min(2, o.depth || 0);
    const n = S.nodes.get(id), p = n && M.outPort(n, port);
    return p ? { list: 1, grid: 2 }[p.access] || 0 : 0;
  };
  const SHAPES = { point: 'point', plane: 'plane', curve: 'curve', surface: 'surface', mesh: 'mesh', field: 'field', transform: 'transform', 'placed copy': 'geometry', part: 'geometry', number: 'number', text: 'text' };
  // The colour a wire gets: what really flows when the port says "anything" or "geometry".
  M.flow = (id, port) => {
    const n = S.nodes.get(id);
    if (!n) return 'any';
    const p = M.outPort(n, port), o = M.output(id, port);
    if ((p.type === 'any' || p.type === 'geometry') && o && SHAPES[o.type]) return SHAPES[o.type];
    return p.type;
  };
  M.badge = (o) => {
    if (!o || !o.shape || !o.shape.length) return '';
    if (o.shape.length === 1) return CK.big(o.shape[0]);
    const even = o.shape.reduce((a, b) => a * b, 1) === o.count;
    if (o.shape.length > 2) return o.shape.map(CK.big).join('×');
    return even ? `${CK.big(o.shape[0])} × ${CK.big(o.shape[1])}` : `${CK.big(o.shape[0])} : ${CK.big(o.count)}`;
  };
  M.describe = (o) => {
    if (!o) return '';
    const t = (n) => { const k = o.type || 'value'; return k.includes(' + ') ? `${CK.big(n)} items (${k})` : `${CK.big(n)} ${n === 1 ? k : k.replace(/y$/, 'ie').replace(/mesh$/, 'meshe').replace(/text$/, 'text') + (k === 'text' ? '' : 's')}`; };
    if (!o.shape || !o.shape.length) return o.count ? `One ${o.type || 'value'}` : 'Nothing';
    if (!o.count) return 'An empty list';
    if (o.shape.length === 1) return `List of ${t(o.count)}`;
    const even = o.shape.reduce((a, b) => a * b, 1) === o.count;
    return even ? `${CK.big(o.shape[0])} lists of ${t(o.shape[1])}` : `${CK.big(o.shape[0])} lists, ${t(o.count)} in all`;
  };

  // ---- copy and paste -----------------------------------------------------------------
  let clip = null;
  M.copy = (ids) => {
    if (!ids.length) return null;
    const set = new Set(ids);
    const nodes = ids.map((id) => S.nodes.get(id)), blocks = usedBlocks(nodes); // only what these nodes need: people paste this elsewhere
    clip = JSON.stringify({ cricket: 1, nodes: nodes.map(nodeOut), groups: S.groups.filter((g) => g.nodes.every((id) => set.has(id))), blocks: Object.keys(blocks).length ? blocks : undefined });
    return clip;
  };
  M.clip = () => clip;
  // Adds copies of the nodes in `text` around `at` (or shifted a little). Wires to nodes
  // outside the copied set are kept when that node exists here. Returns the new ids.
  M.paste = (text, at, shift) => {
    let g;
    try { g = JSON.parse(text); } catch (e) { return null; }
    if (!g || !Array.isArray(g.nodes) || !g.nodes.length || !g.nodes[0].type) return null;
    const nodes = g.nodes.map((r, i) => readNode(Object.assign({ id: 'n' + i }, r)));
    if (g.blocks) { nodes.forEach((n) => M.fetchBlock(n.type, g.blocks)); M.blockSpecs(); }
    const map = new Map(), taken = new Set();
    for (const n of nodes) { const id = M.freeId(n.type, taken); taken.add(id); map.set(n.id, id); }
    const missing = nodes.some((n) => !n.pos);
    if (!missing) {
      const x0 = Math.min(...nodes.map((n) => n.pos[0])), y0 = Math.min(...nodes.map((n) => n.pos[1]));
      const dx = shift ? shift[0] : at[0] - x0, dy = shift ? shift[1] : at[1] - y0;
      nodes.forEach((n) => { n.pos = [n.pos[0] + dx, n.pos[1] + dy]; });
    }
    for (const n of nodes) {
      n.id = map.get(n.id);
      for (const k in n.inputs) if (isWire(n.inputs[k])) {
        setFrom(n, k, [].concat(n.inputs[k].from).map((r) => { const [id, p] = M.split(r); return map.has(id) ? [map.get(id), p].filter(Boolean).join('.') : S.nodes.has(id) ? r : null; }).filter(Boolean));
      }
    }
    // A condition follows its switch into the copy. One on a node that stayed behind is kept if that node is here.
    nodes.forEach((n) => { const w = n.show_when; if (!w) return; if (map.has(w.node)) n.show_when = Object.assign({}, w, { node: map.get(w.node) }); else if (!S.nodes.has(w.node)) delete n.show_when; });
    nodes.forEach((n) => S.nodes.set(n.id, n));
    (g.groups || []).forEach((x) => S.groups.push(Object.assign({}, x, { at: undefined, nodes: (x.nodes || []).map((id) => map.get(id)).filter(Boolean) })));
    S.groups = S.groups.filter((x) => x.nodes.length);
    namePorts();
    return { ids: nodes.map((n) => n.id), missing };
  };

  // ---- groups ---------------------------------------------------------------------------
  M.COLORS = ['#5b8c5a', '#4a86b8', '#8a74c0', '#c08a3e', '#b8606f', '#3f9a94', '#7d8790'];
  M.group = (ids) => {
    if (!ids.length) return null;
    const g = { title: 'Group', nodes: ids.slice(), color: M.COLORS[S.groups.length % M.COLORS.length] };
    S.groups.push(g);
    return g;
  };
})();
