/* Commands, top bar, keyboard, and what to do with each message from the host. */
(function () {
  'use strict';
  const CK = window.CK;
  const { el, S, M, H, V, L, I, W } = CK;
  const C = (CK.C = {});
  const stage = () => V.stage;

  CK.logo = (size) => {
    const s = CK.svg('svg', { viewBox: '0 0 32 32', width: size, height: size, class: 'logo', 'aria-hidden': 'true' });
    // A cricket drawn as a small graph: two joints, a folded leg, a feeler.
    s.innerHTML = '<path d="M5 22h9l6-13 5 13"/><path d="M14 22c1-7-3-11-9-13" class="thin"/><circle cx="14" cy="22" r="2.6"/><circle cx="20" cy="9" r="2.6"/><circle cx="25" cy="22" r="2.6"/>';
    return s;
  };

  // ---- commands ---------------------------------------------------------------------
  const done = () => { M.commit(); V.sync(); C.selected(); };
  C.selected = () => {
    CK.canvasTools.refresh();
    I.render();
    const ids = [...S.sel];
    if (ids.length === 1) { const n = S.nodes.get(ids[0]), st = M.state(ids[0]); CK.say(`${M.title(n)}, ${M.spec(n) ? M.spec(n).name : 'unknown node'}, selected. ${st.text}`); } else if (ids.length) CK.say(`${ids.length} nodes selected`);
    CK.T.sync();
    C.look();
  };
  C.undo = () => { if (M.undo()) { V.sync(); I.render(); CK.T.sync(); } };
  C.redo = () => { if (M.redo()) { V.sync(); I.render(); CK.T.sync(); } };
  C.remove = () => {
    const many = S.selWire && V.wires.get(S.selWire);
    if (many && many.w.all) CK.toast(`This line stands for ${many.w.all.length} wire${many.w.all.length > 1 ? 's' : ''} of a collapsed group. Open the group to remove one`);
    else if (S.selWire) { const x = V.wires.get(S.selWire); if (x) M.disconnect(x.w); S.selWire = null; done(); } else if (S.sel.size) { M.remove([...S.sel]); done(); }
  };
  C.copy = () => { const t = M.copy([...S.sel]); if (t && navigator.clipboard) navigator.clipboard.writeText(t).catch(() => {}); return t; };
  C.cut = () => { const t = C.copy(); if (t) C.remove(); return t; };
  C.paste = (text, at) => {
    const t = text && /^\s*\{/.test(text) ? text : M.clip();
    if (!t) return;
    const p = V.mouse(), r = M.paste(t, at || (V.inside(p) ? V.toWorld(p.x, p.y) : C.spot()));
    if (!r) { CK.toast('There are no nodes to paste'); return; }
    if (r.missing) V.placeMissing();
    V.sync();
    V.select(r.ids);
    done();
  };
  C.duplicate = () => {
    if (!S.sel.size) return;
    const r = M.paste(M.copy([...S.sel]), null, [28, 28]);
    V.sync(); V.select(r.ids); done();
  };
  C.group = () => {
    if (!S.sel.size) { CK.toast('Select some nodes first, then group them'); return; }
    const g = M.group([...S.sel]);
    M.commit(); V.sync();
    V.renameGroup(g);
  };
  C.ungroup = (g) => {
    const gone = g ? [g] : S.groups.filter((x) => x === S.selGroup || x.nodes.some((id) => S.sel.has(id)));
    if (!gone.length) return;
    S.groups = S.groups.filter((x) => !gone.includes(x));
    S.selGroup = null;
    done();
  };
  // Collapses the groups of the selection, or opens them when all are collapsed. With nothing selected: every group.
  C.fold = () => {
    const near = S.groups.filter((g) => g === S.selGroup || g.nodes.some((id) => S.sel.has(id))), list = near.length ? near : S.sel.size ? [] : S.groups;
    if (!list.length) { CK.toast(S.groups.length ? 'These nodes are not in a group' : 'There are no groups yet. Select some nodes and press Ctrl+G'); return; }
    V.fold(list, list.some((g) => !g.collapsed));
  };
  const allGroups = () => [S.groups.length > 1 && S.groups.some((g) => !g.collapsed) && { label: 'Collapse all groups', icon: 'right', run: () => V.fold(S.groups, true) }, S.groups.length > 1 && S.groups.some((g) => g.collapsed) && { label: 'Open all groups', icon: 'down', run: () => V.fold(S.groups, false) }].filter(Boolean);
  C.groupMenu = (g, anchor) => {
    const box = CK.menu([
      { label: g.collapsed ? 'Open' : 'Collapse', icon: g.collapsed ? 'down' : 'right', key: 'Ctrl+K', run: () => V.fold([g], !g.collapsed) },
      ...allGroups(),
      { label: 'Rename', icon: 'edit', run: () => V.renameGroup(g) },
      { label: 'Select its nodes', icon: 'fit', run: () => V.select(g.nodes) },
      { label: 'Ungroup', icon: 'close', key: 'Ctrl+Shift+G', run: () => C.ungroup(g) }], anchor);
    box.prepend(el('div', { class: 'presets' }, M.COLORS.map((c) => el('button', { type: 'button', 'aria-label': 'Colour ' + c, class: c === g.color ? 'on' : '', style: { background: c }, onclick: () => { g.color = c; CK.closePop(); done(); } }))));
  };
  C.tidy = () => {
    if (!S.nodes.size) return;
    if (V.overview()) { S.groups.forEach((g) => { delete g.at; }); V.sync(); M.commit(); V.fit(); return; } // only the boxes
    const seen = [...S.sel].filter((id) => !V.folded(id)), some = seen.length > 1;
    V.arrange(some ? seen : null); M.commit(); if (!some) V.fit();
  };
  C.publish = (ids) => {
    const list = ids.map((id) => S.nodes.get(id)).filter((n) => M.spec(n) && M.spec(n).control);
    if (!list.length) return;
    const on = !list.every((n) => n.publish);
    list.forEach((n) => { if (on) n.publish = true; else delete n.publish; });
    done();
  };
  // Entity Info shows a slider as a slider or as a box to type in, never as both.
  C.numberBox = (ids) => {
    const list = ids.map((id) => S.nodes.get(id)).filter((n) => n && n.type === 'slider' && n.publish);
    if (!list.length) return;
    const on = !list.every((n) => n.number_box);
    list.forEach((n) => { if (on) n.number_box = true; else delete n.number_box; });
    done();
  };
  // A handle in the model to drag this slider by: only for those that have it switched on. Cricket finds the place, or a click in SketchUp chooses it.
  C.handle = (ids, on) => {
    const list = ids.map((id) => S.nodes.get(id)).filter((n) => n && n.type === 'slider');
    if (!list.length) return;
    if (on === undefined) on = !list.every((n) => n.handle);
    list.forEach((n) => { if (on) n.handle = true; else delete n.handle; });
    done();
  };
  C.placeHandle = (id) => { H.send({ t: 'place_handle', node: id }); };
  // Which control decides whether this one is shown in Entity Info, and how: core/conditions.rb.
  C.always = (id) => { const n = S.nodes.get(id); if (n && n.show_when) { delete n.show_when; done(); } };
  C.showWhen = (id, at) => {
    const n = S.nodes.get(id), leads = n ? M.leads(n) : [], old = n && M.rule(n);
    if (!leads.length) { CK.toast('Add an On / off, a Choice or a slider first. It decides when this one is shown'); return; }
    let lead = old ? old.lead : leads[0], way = old && old.way, list = old && old.list.slice();
    const fresh = () => { way = lead.type === 'slider' ? 'above' : 'is'; list = [lead.type === 'toggle' ? true : lead.type === 'slider' ? M.held(lead, 'min') : String(M.held(lead, 'value'))]; };
    if (!old) fresh();
    const pick = (label, options, now, run) => { const s = el('select', { class: 'sel', 'aria-label': label, onchange: () => run(s.value) }, options.map(([v, text]) => el('option', { value: v, text }))); s.value = now; return s; };
    const go = () => {
      if (!list.length) { CK.toast('Choose at least one'); return; }
      n.show_when = { node: lead.id, [way]: list.length > 1 ? list : list[0] };
      CK.closePop();
      done();
    };
    const rest = el('div', { class: 'when-rest' });
    const draw = () => {
      if (lead.type === 'toggle') rest.replaceChildren(pick('On or off', [['on', 'is on'], ['off', 'is off']], list.includes(way === 'is') ? 'on' : 'off', (v) => { way = 'is'; list = [v === 'on']; }));
      else if (lead.type === 'slider') {
        rest.replaceChildren(pick('How to compare', [['above', 'is above'], ['below', 'is below'], ['is', 'is exactly'], ['is_not', 'is not']], way, (v) => { way = v; list = list.slice(0, 1); }),
          W.number({ label: 'Number to compare with', value: list[0], step: M.held(lead, 'step') || undefined, onInput: (v) => { list = [v]; }, enter: go }).el);
      } else {
        rest.replaceChildren(pick('How to compare', [['is', 'is'], ['is_not', 'is not']], way, (v) => { way = v; }),
          el('div', { class: 'when-list' }, [].concat(M.held(lead, 'options')).map(String).map((o) => el('label', {}, el('input', { type: 'checkbox', checked: list.map(String).includes(o), onchange: (e) => { list = list.map(String).filter((x) => x !== o); if (e.target.checked) list.push(o); } }), el('span', { text: o })))));
      }
    };
    draw();
    const first = pick('The control that decides', leads.map((x) => [x.id, M.title(x) + (x.publish ? '' : ' (not in Entity Info)')]), lead.id, (v) => { lead = S.nodes.get(v); fresh(); draw(); });
    CK.pop(el('div', { class: 'when-pop', role: 'dialog', 'aria-label': 'Show only when' }, el('div', { class: 'menu-title', text: `Show “${M.title(n)}” in Entity Info only when` }), first, rest,
      el('div', { class: 'when-do' }, el('button', { type: 'button', class: 'second', onclick: go }, 'Show only then'), n.show_when && el('button', { type: 'button', class: 'second', onclick: () => { CK.closePop(); C.always(id); } }, 'Always show'))), at);
    first.focus({ preventScroll: true });
  };
  // Any input can become a control in Entity Info; core/expose.rb picks a fitting one.
  C.expose = (id, input) => H.send({ t: 'expose', graph: M.data(), node: id, input });
  // A picture goes into the recipe as a small copy, so the recipe works without the file.
  const SIDE = 240;
  C.readPicture = async (file) => {
    const src = await createImageBitmap(file), k = Math.min(1, SIDE / Math.max(src.width, src.height));
    const w = Math.max(1, Math.round(src.width * k)), h = Math.max(1, Math.round(src.height * k)), c = el('canvas', { width: w, height: h }), g = c.getContext('2d');
    g.fillStyle = '#fff'; g.fillRect(0, 0, w, h);
    g.imageSmoothingQuality = 'high';
    g.drawImage(src, 0, 0, w, h);
    return c.toDataURL('image/png');
  };
  const isPicture = (f) => /^image\//.test(f.type) || /\.(png|jpe?g|bmp|gif|webp)$/i.test(f.name);
  C.usePicture = (id, file) => C.readPicture(file).then((data) => {
    const n = S.nodes.get(id);
    if (!n) return;
    n.inputs.image = data; // not the name of the file: recipes are passed on
    M.commit(); V.sync(); I.render();
  }, () => CK.toast(`"${file.name}" is not a picture that can be read`, 'error'));
  C.picture = (id) => {
    const f = el('input', { type: 'file', accept: 'image/*' });
    f.addEventListener('change', () => { if (f.files[0]) C.usePicture(id, f.files[0]); });
    f.click();
  };
  C.dropFile = (file, at) => {
    if (isTable(file)) { const t = M.add('table_file', at, {}); M.commit(); V.sync(); C.useTable(t.id, file); return; }
    if (!isPicture(file)) { CK.toast('Only pictures and tables can be dropped here', 'error'); return; }
    const n = M.add('picture', at, {});
    C.usePicture(n.id, file).then(() => { if (S.nodes.get(n.id) && !n.inputs.image) { M.remove([n.id]); V.sync(); } else V.select([n.id]); });
  };
  // A small question with one line to fill in.
  C.ask = (title, value, word, at, run) => {
    const f = el('input', { type: 'text', class: 'txt', value, maxlength: 60, 'aria-label': title, spellcheck: 'false' });
    const go = () => { const v = f.value.trim(); if (!v) { f.focus(); return; } CK.closePop(); run(v); };
    f.addEventListener('keydown', (e) => { if (e.key === 'Enter') { e.preventDefault(); e.stopPropagation(); go(); } });
    CK.pop(el('div', { class: 'ask', role: 'dialog', 'aria-label': title }, el('div', { class: 'menu-title', text: title }), el('div', { class: 'save-line' }, f, el('button', { type: 'button', class: 'second', onclick: go }, word))), at);
    f.select();
  };
  const PLAIN = ['output', 'note', 'slider_2d', 'button', 'model_geometry', 'tagged_geometry', 'drawn_curves', 'drawn_points', 'drawn_faces', 'cut_file', 'export', 'goal', 'slider', 'toggle', 'choice', 'text', 'colour'];
  C.canPack = () => S.sel.size > 0 && [...S.sel].some((id) => { const n = S.nodes.get(id); return n && M.spec(n) && !PLAIN.includes(n.type); });
  C.pack = (at) => {
    if (!C.canPack()) { CK.toast('Select the nodes you want to turn into one'); return; }
    const ids = [...S.sel], g = S.groups.find((x) => ids.every((id) => x.nodes.includes(id))), b = V.bounds(ids), p = V.toScreen(b[0], b[1]);
    C.ask('Name of the new node', g && g.title !== 'Group' ? g.title : '', 'Make node', at || { x: p[0], y: p[1] }, (name) => H.send({ t: 'pack', graph: M.data(), ids, name }));
  };
  C.unpack = (id) => H.send({ t: 'unpack', graph: M.data(), node: id });
  C.keepNode = (type) => H.send({ t: 'save_node', graph: M.data(), type });
  C.dropNode = (type) => H.send({ t: 'remove_node', type });
  C.fromLibrary = (type) => H.send({ t: 'use_library', graph: M.data(), type });
  C.canSwitch = M.showable;
  C.power = () => {
    const list = [...S.sel].map((id) => S.nodes.get(id)).filter(C.canSwitch);
    if (!list.length) return;
    const off = !list.every((n) => n.off);
    list.forEach((n) => { if (off) n.off = true; else delete n.off; });
    done();
  };
  // Switches Flatten and the like on or off at one port.
  C.listWay = (id, side, port, way) => {
    const n = S.nodes.get(id), key = side + '.' + port, was = M.listWays(n, side, port), other = { flatten: 'graft', graft: 'flatten' }[way];
    const now = was.includes(way) ? was.filter((x) => x !== way) : [...was.filter((x) => x !== other), way];
    const all = Object.assign({}, n.lists);
    if (now.length) all[key] = M.LISTS.map((x) => x[0]).filter((x) => now.includes(x)); else delete all[key];
    if (Object.keys(all).length) n.lists = all; else delete n.lists;
    done();
  };
  C.quiet = () => {
    const list = [...S.sel].map((id) => S.nodes.get(id)).filter(Boolean), quiet = !list.every((n) => n.quiet);
    if (!list.length) return;
    list.forEach((n) => { if (quiet) n.quiet = true; else delete n.quiet; });
    done();
  };
  C.draft = () => { if (S.open) H.send({ t: 'draft', graph: M.data(), on: !M.draft() }); };
  C.draftWay = (n, way) => { if (n.draft === way) delete n.draft; else n.draft = way; done(); };
  C.pick = (id, mode, index) => H.send({ t: 'pick', graph: M.data(), node: id, mode, index });
  C.saveCut = (id) => H.send({ t: 'cut', node: id });
  C.dimension = (id) => H.send({ t: 'dimension', node: id });
  C.saveSheets = (id) => H.send({ t: 'sheets', node: id });
  C.workOut = (id) => H.send({ t: 'work_out', node: id });
  C.savePack = (id) => H.send({ t: 'save_pack', node: id });
  C.showPicked = (id, index) => H.send({ t: 'picked', node: id, index });
  C.exposable = (n, p) => {
    if (!p || p.broken) return false;
    if (M.isWire(n.inputs[p.name])) { const from = M.from(n, p.name), a = from.length === 1 && S.nodes.get(M.split(from[0])[0]); return !!a && (M.spec(a) && M.spec(a).control ? !a.publish : ['curve', 'point'].includes(p.type) && !/^drawn_/.test(a.type)); }
    if (M.spec(n).control) return false;
    return p.wire !== false && !['surface', 'mesh', 'field', 'geometry', 'transform'].includes(p.type) && !(p.type === 'any' && p.access !== 'item');
  };
  C.preview = (id) => {
    if (S.shown.has(id)) S.shown.delete(id); else S.shown.add(id);
    C.look();
    V.selection();
    I.render();
  };
  // Tells SketchUp which results to highlight, when that changed.
  let looked = '';
  C.look = (fresh) => {
    const msg = { t: 'preview', nodes: [...S.nodes.keys()].filter(M.shows), numbers: S.show.numbers }, now = JSON.stringify(msg);
    if (fresh) looked = JSON.stringify({ t: 'preview', nodes: [], numbers: msg.numbers });
    if (now === looked) return;
    looked = now;
    H.send(msg);
  };
  C.show = (k) => { S.show[k] = !S.show[k]; C.look(); V.selection(); I.render(); CK.T.sync(); };
  C.showNone = () => { S.shown.clear(); S.show.all = S.show.follow = false; C.look(); V.selection(); I.render(); CK.T.sync(); };

  // Lists of different lengths: a Match lists node goes between them and the node that needs them.
  C.match = (id) => {
    const n = S.nodes.get(id), said = [...M.state(id).text.split(':').slice(1).join(':').matchAll(/([^,.]+?) has \d+/g)].map((x) => x[1].trim());
    const ports = (M.spec(n) || { inputs: [] }).inputs.filter((p) => said.includes(p.label) && n.inputs[p.name] !== undefined).slice(0, 6);
    if (ports.length < 2) return;
    const m = M.add('match_lists', [0, 0], {});
    m.pos = null;
    ports.forEach((p, i) => { const k = 'abcdef'[i]; m.inputs[k] = n.inputs[p.name]; n.inputs[p.name] = { from: `${m.id}.${k}` }; });
    V.placeMissing(); V.sync(); done(); V.flash([m.id]);
  };

  // ---- a slider that plays --------------------------------------------------------------------
  let playing = null;
  C.stopPlay = () => {
    if (!playing) return false;
    const { id, value } = playing, v = V.nodes.get(id);
    clearTimeout(playing.timer);
    playing = null;
    if (v) { v.el.classList.remove('playing'); V.edit(id, 'value', value, true); }
    return true;
  };
  C.play = (id) => {
    if (playing) { const same = playing.id === id; C.stopPlay(); if (same) return; }
    const n = S.nodes.get(id), get = (k) => (n.inputs[k] === undefined ? M.inPort(n, k).default : n.inputs[k]), a = Math.min(get('min'), get('max')), b = Math.max(get('min'), get('max')), step = get('step');
    const count = Math.max(1, Math.min(90, step > 0 ? Math.floor((b - a) / step + 1e-9) : 90)), at = (i) => { const x = a + ((b - a) * i) / count; return step > 0 ? CK.clamp(+(a + Math.round((x - a) / step) * step).toFixed(8), a, b) : +x.toFixed(6); };
    let i = Math.round(((get('value') - a) / (b - a || 1)) * count), way = 1;
    playing = { id, value: get('value') };
    V.nodes.get(id).el.classList.add('playing');
    const tick = () => {
      if (!playing || playing.id !== id) return;
      if (!S.nodes.has(id) || !V.nodes.has(id)) { playing = null; return; }
      if (H.idle()) { // the next value only when SketchUp has drawn the last one
        if (i + way > count || i + way < 0) way = -way;
        i += way;
        playing.value = at(CK.clamp(i, 0, count));
        V.edit(id, 'value', playing.value, false);
      }
      playing.timer = setTimeout(tick, 45);
    };
    tick();
  };
  C.film = (id, at) => C.ask('How many pictures?', '60', 'Choose folder', at, (t) => { const n = parseInt(t, 10); if (n >= 2) H.send({ t: 'film', node: id, frames: Math.min(n, 300) }); else CK.toast('Give a number from 2 to 300', 'error'); });

  C.tags = (id) => H.send({ t: 'tags', node: id });
  const isTable = (f) => /\.(csv|tsv|tab|txt|xlsx|xlsm|xls)$/i.test(f.name);
  C.useTable = (id, file) => {
    if (file.size > 8e6) { CK.toast('This file is too large. Use one of at most 8 MB', 'error'); return; }
    const r = new FileReader();
    r.onload = () => { if (S.nodes.has(id)) H.send({ t: 'table', graph: M.data(), node: id, name: file.name, data: String(r.result).split(',')[1] || '' }); };
    r.onerror = () => CK.toast(`"${file.name}" cannot be read`, 'error');
    r.readAsDataURL(file);
  };
  C.table = (id) => {
    const f = el('input', { type: 'file', accept: '.csv,.tsv,.tab,.txt,.xlsx,.xlsm' });
    f.addEventListener('change', () => { if (f.files[0]) C.useTable(id, f.files[0]); });
    f.click();
  };
  C.addNote = (at) => { const n = M.add('note', at, {}); V.sync(); V.select([n.id]); V.editNote(n.id); };
  // Where a node goes when it is not placed by hand: the middle, stepping aside if taken.
  C.spot = () => {
    const p = V.centre().map(Math.round);
    p[0] -= 90; p[1] -= 40;
    while ([...S.nodes.values()].some((n) => n.pos && Math.abs(n.pos[0] - p[0]) < 20 && Math.abs(n.pos[1] - p[1]) < 20)) { p[0] += 28; p[1] += 28; }
    return p;
  };
  // Adds a node. With `wire`, the port to be joined lands on `at`.
  C.place = (type, at, inputs, label, wire) => {
    if (type === 'surface_from_function' && !(inputs && (inputs.heights || inputs.formula)) && !(wire && wire.port === 'heights')) inputs = { formula: 'a * sin(u * 360) * cos(v * 360)', ...inputs }; // a new one shows hills, not a flat sheet
    const n = M.add(type, at, inputs, label);
    V.sync();
    if (wire) {
      const v = V.nodes.get(n.id);
      n.pos = wire.side === 'out' ? [at[0], at[1] - (v.ins[wire.port] || 14)] : [at[0] - v.w, at[1] - (v.outs[wire.port] || 14)];
      n.pos = n.pos.map(Math.round);
      if (wire.near) for (let hit; (hit = [...V.nodes.values()].find((o) => o.n !== n && n.pos[0] < o.n.pos[0] + o.w + 12 && n.pos[0] + v.w + 12 > o.n.pos[0] && n.pos[1] < o.n.pos[1] + o.h + 12 && n.pos[1] + v.h + 12 > o.n.pos[1]));) n.pos[1] = Math.round(hit.n.pos[1] + hit.h + 14);
    }
    CK.used(type);
    if (type === 'script') setTimeout(() => CK.script.open(n.id));
    return n;
  };
  C.placed = (n) => { M.commit(); V.sync(); V.select([n.id]); stage().focus({ preventScroll: true }); };
  C.rename = () => { if (S.selGroup) V.renameGroup(S.selGroup); else if (S.sel.size === 1) V.renameNode([...S.sel][0]); };
  C.import = () => {
    if (H.kind() === 'sketchup') { H.send({ t: 'import' }); return; }
    const f = el('input', { type: 'file', accept: '.json,.cricket' });
    f.addEventListener('change', () => { if (f.files[0]) f.files[0].text().then((t) => { try { const g = JSON.parse(t); if (!Array.isArray(g.nodes)) throw 0; H.send({ t: 'open_file', graph: g }); } catch (e) { CK.toast('This file is not a Cricket recipe', 'error'); } }); });
    f.click();
  };
  C.export = () => {
    if (H.kind() === 'sketchup') { H.send({ t: 'export', graph: M.data() }); return; }
    const url = URL.createObjectURL(new Blob([JSON.stringify(M.data(), null, 2)], { type: 'application/json' }));
    el('a', { href: url, download: S.name.replace(/[^\w -]+/g, '').trim().replace(/\s+/g, '_').toLowerCase() + '.json' }).click();
    setTimeout(() => URL.revokeObjectURL(url), 5000);
  };
  C.context = (e) => {
    const t = document.elementFromPoint(e.clientX, e.clientY), at = { x: e.clientX, y: e.clientY };
    if (!t || !stage().contains(t)) return;
    const node = t.closest('.node'), wire = t.closest('.wire'), head = t.closest('.group > header');
    if (wire) {
      const w = V.wires.get(wire.dataset.wire).w;
      if (w.all) { const shut = [...new Set(w.all.flatMap((o) => [o.from, o.to]))].filter(V.folded); CK.menu([{ label: 'Open its groups', icon: 'down', doc: `Stands for ${w.all.length} wire${w.all.length > 1 ? 's' : ''}`, run: () => V.openGroups(shut) }], at); return; }
      S.sel.clear(); S.selWire = w.key; V.selection();
      CK.menu([{ label: 'Remove wire', icon: 'close', key: 'Alt+click', run: () => { M.disconnect(w); S.selWire = null; done(); } },
        { label: 'Go to its start', icon: 'target', off: w.lost, run: () => { V.select([w.from]); V.reveal(w.from); } }, { label: 'Go to its end', icon: 'target', run: () => { V.select([w.to]); V.reveal(w.to); } }], at);
      return;
    }
    if (head) { C.groupMenu(S.groups[+head.parentNode.dataset.group], at); return; }
    if (node) {
      const id = node.dataset.id;
      if (!S.sel.has(id)) V.select([id]);
      const n = S.nodes.get(id), one = S.sel.size === 1, control = M.spec(n) && M.spec(n).control;
      const row = one && t.closest('.port.in'), port = row && n && M.spec(n) && M.inPort(n, row.dataset.port);
      const outRow = one && t.closest('.port.out'), out = outRow && n && M.spec(n) && M.spec(n).outputs.find((p) => p.name === outRow.dataset.port);
      const listed = port && port.wire !== false && !port.broken && !control ? ['in', port] : out ? ['out', out] : null;
      const ways = listed ? M.listWays(n, listed[0], listed[1].name) : [], tells = { reverse: 'Every list the other way round', simplify: 'Takes away levels with only one thing in them', flatten: 'All in one list', graft: 'Every item in a list of its own' };
      CK.menu([
        ...(listed ? [...M.LISTS.map(([k, label]) => ({ label: `${label} "${listed[1].label}"`, icon: ways.includes(k) ? 'check' : 'Lists', doc: tells[k], run: () => C.listWay(id, listed[0], listed[1].name, k) })), null] : []),
        port && C.exposable(n, port) && { label: `Show "${port.label}" in Entity Info`, icon: 'pin', run: () => C.expose(id, port.name) },
        one && n && n.type === 'cut_file' && { label: 'Save DXF or SVG', icon: 'Finish', run: () => C.saveCut(id) },
        one && n && /^dimension(_angle)?$/.test(n.type) && { label: 'Pick points in the model', icon: 'target', run: () => C.dimension(id) },
        one && n && n.type === 'drawing_set' && { label: 'Enlarge the page', icon: 'eye', run: () => CK.paper.open(id) },
        one && n && n.type === 'drawing_set' && { label: 'Save as LayOut or PDF', icon: 'Finish', run: () => C.saveSheets(id) },
        one && n && n.type === 'export' && { label: 'Save everything', icon: 'Finish', run: () => C.savePack(id) },
        one && n && n.type === 'picture' && { label: 'Choose picture', icon: 'open', run: () => C.picture(id) },
        port && port.wire !== false && !port.broken && { label: `Nodes that fit "${port.label}"`, icon: 'search', run: () => V.suggest(id, port.name) },
        one && n && n.type === 'model_geometry' && { label: 'Use selection', icon: 'target', run: () => C.pick(id) },
        one && n && n.type === 'model_geometry' && M.picked(n).length && { label: 'Add selection', icon: 'plus', run: () => C.pick(id, 'add') },
        one && n && n.type === 'model_geometry' && M.picked(n).length && { label: 'Clear the picked things', icon: 'close', run: () => C.pick(id, 'clear') },
        one && { label: 'Rename', icon: 'edit', key: 'F2', run: C.rename },
        one && M.showable(n) && { label: S.shown.has(id) ? 'Stop showing in SketchUp' : 'Show result in SketchUp', icon: 'eye', run: () => C.preview(id) },
        one && n && n.type === 'slider' && { label: 'Play', icon: 'play', doc: 'Runs through all values until you stop it', run: () => C.play(id) },
        one && n && n.type === 'slider' && { label: 'Save pictures of it playing', icon: 'Finish', run: () => C.film(id, at) },
        one && n && n.type === 'table_file' && { label: 'Choose a file', icon: 'open', run: () => C.table(id) },
        one && n && n.type === 'tagged_geometry' && { label: 'Choose a tag', icon: 'target', run: () => C.tags(id) },
        control && { label: n.publish ? 'Hide from Entity Info' : 'Show in Entity Info', icon: 'pin', run: () => C.publish([...S.sel]) },
        n && n.type === 'slider' && n.publish && { label: n.number_box ? 'Slider in Entity Info' : 'Number box in Entity Info', icon: 'pin', off: !n.number_box && M.tooFine(n), doc: n.number_box ? 'To drag the value again' : M.tooFine(n) ? CK.TOO_FINE : 'To type the exact value there', run: () => C.numberBox([...S.sel]) },
        n && n.type === 'slider' && { label: n.handle ? 'No handle in the model' : 'Handle in the model', icon: 'target', doc: n.handle ? '' : 'To drag it in SketchUp itself', run: () => C.handle([...S.sel], !n.handle) },
        one && n && n.type === 'slider' && n.handle && { label: 'Choose the place of its handle', icon: 'target', doc: 'Then click a point in the model', run: () => C.placeHandle(id) },
        one && M.inInfo(n) && { label: 'Show only when…', icon: 'pin', doc: M.ruleText(n) ? `Now: when ${M.ruleText(n)}` : 'Keeps Entity Info short', run: () => C.showWhen(id, at) },
        [...S.sel].some((x) => C.canSwitch(S.nodes.get(x))) && { label: [...S.sel].every((x) => !C.canSwitch(S.nodes.get(x)) || S.nodes.get(x).off) ? 'Switch on' : 'Switch off', icon: 'power', key: 'Ctrl+E', run: C.power },
        one && n && n.type === 'output' && { label: 'Always show in a draft', icon: n.draft === 'keep' ? 'check' : 'bolt', run: () => C.draftWay(n, 'keep') },
        one && n && n.type === 'output' && { label: 'Leave out of a draft', icon: n.draft === 'skip' ? 'check' : 'bolt', run: () => C.draftWay(n, 'skip') },
        !I.isOpen() && { label: 'Details', icon: 'panel', key: 'Ctrl+I', run: () => I.open(true) }, null,
        C.canPack() && { label: one ? 'Make a node of your own' : 'Make one node from these', icon: 'My nodes', key: 'Ctrl+M', run: () => C.pack(at) },
        one && n && (n.type === 'script' || M.script(n)) && { label: n.type === 'script' ? 'Write the script' : 'Open the script', icon: 'edit', run: () => CK.script.open(id) },
        one && n && M.mine(n) && !M.script(n) && { label: 'Unpack', icon: 'Lists', run: () => C.unpack(id) },
        one && n && M.mine(n) && M.inLibrary(n.type) !== 'same' && { label: 'Save to My nodes', icon: 'plus', run: () => C.keepNode(n.type) },
        one && n && M.mine(n) && M.inLibrary(n.type) === 'other' && { label: 'Use the one in My nodes', icon: 'undo', run: () => C.fromLibrary(n.type) }, null,
        { label: 'Duplicate', icon: 'plus', key: 'Ctrl+D', run: C.duplicate }, { label: 'Copy', key: 'Ctrl+C', run: C.copy }, { label: 'Group', icon: 'Patterns', key: 'Ctrl+G', run: C.group },
        { label: [...S.sel].every((x) => S.nodes.get(x) && S.nodes.get(x).quiet) ? 'Show its wires' : 'Hide its wires', key: 'Ctrl+H', doc: 'A name at each input tells where the value comes from', run: C.quiet },
        !one && { label: 'Tidy these', icon: 'tidy', run: C.tidy },
        { label: 'Disconnect', run: () => { M.wires().filter((w) => S.sel.has(w.to) || S.sel.has(w.from)).forEach(M.disconnect); done(); } }, null,
        { label: one ? 'Delete' : `Delete ${S.sel.size} nodes`, icon: 'trash', key: 'Del', danger: true, run: C.remove }].filter((x) => x === null || x), at);
      return;
    }
    const where = V.toWorld(e.clientX, e.clientY);
    CK.menu([{ label: 'Add a node', icon: 'plus', key: 'Tab', run: () => CK.palette(at) }, { label: 'Add a note', icon: 'note', run: () => C.addNote(where.map(Math.round)) }, { label: 'Paste', key: 'Ctrl+V', off: !M.clip(), run: () => C.paste(null, where) }, null,
      { label: 'Select all', key: 'Ctrl+A', run: () => V.select([...S.nodes.keys()]) }, { label: 'Fit everything', icon: 'fit', key: 'Home', run: () => V.fit() }, { label: 'Tidy up', icon: 'tidy', key: 'Ctrl+L', run: C.tidy }, ...(S.groups.length ? [null, ...(S.groups.length > 1 ? allGroups() : [{ label: S.groups[0].collapsed ? 'Open the group' : 'Collapse the group', icon: S.groups[0].collapsed ? 'down' : 'right', run: () => V.fold(S.groups, !S.groups[0].collapsed) }])] : [])], at);
  };

  // ---- top bar ---------------------------------------------------------------------------
  const T = (CK.T = {});
  let ui = {};
  T.init = () => {
    const name = el('input', { class: 'recipe', type: 'text', 'aria-label': 'Name of the recipe', spellcheck: 'false' });
    name.addEventListener('change', () => { S.name = name.value.trim() || 'Untitled'; M.commit(); T.sync(); });
    name.addEventListener('keydown', (e) => { e.stopPropagation(); if (e.key === 'Enter') stage().focus(); if (e.key === 'Escape') { name.value = S.name; stage().focus(); } });
    name.addEventListener('input', () => { name.style.width = Math.min(260, CK.textW(name.value || 'Untitled', '600 14px Bahnschrift, "Segoe UI"') + 22) + 'px'; });
    ui = {
      name,
      home: el('button', { type: 'button', class: 'btn home', 'aria-label': 'Recipes in this model', 'data-tip': 'Recipes in this model', onclick: () => recipes(ui.home) }, CK.logo(22), CK.icon('down', 12)),
      lib: CK.button('library', 'Node list', () => L.open(!document.body.classList.contains('lib-open')), { tip: 'Node list (Ctrl+B)' }),
      undo: CK.button('undo', 'Undo', C.undo, { tip: 'Undo (Ctrl+Z)' }), redo: CK.button('redo', 'Redo', C.redo, { tip: 'Redo (Ctrl+Y)' }),
      examples: CK.button('open', 'Examples', () => examples(ui.examples), { text: 'Examples', tip: 'Start from an example' }),
      draft: CK.button('bolt', 'Draft', C.draft, { text: 'Draft', tip: 'Show a light version while you try values (Ctrl+Shift+D)' }),
      saved: CK.button('Controls', 'Saved settings', () => saved(ui.saved), { text: 'Saved', tip: 'Save the controls under a name and switch between them' }),
      tidy: CK.button('tidy', 'Tidy up', C.tidy, { text: 'Tidy', tip: 'Tidy up the layout (Ctrl+L)' }), fit: CK.button('fit', 'Fit everything', () => V.fit(S.sel.size > 1 ? [...S.sel] : null), { text: 'Fit', tip: 'Fit everything (Home)' }),
      show: CK.button('eye', 'Show results in SketchUp', () => showing(ui.show), { text: 'Show', tip: 'Highlight the results of nodes in SketchUp' }),
      status: el('button', { type: 'button', class: 'status', onclick: firstProblem }, el('i', { class: 'lamp' }), el('span')),
      theme: CK.button('moon', 'Light or dark', () => T.theme(document.documentElement.dataset.theme === 'dark' ? 'light' : 'dark')),
      help: CK.button('help', 'Help', () => CK.help(), { tip: 'Help, keyboard and mouse (?)' }), more: CK.button('more', 'More', () => more(ui.more)),
      ins: CK.button('panel', 'Details', () => I.open(!I.isOpen()), { tip: 'Details (Ctrl+I)' })
    };
    CK.$('#bar').append(ui.home, name, el('span', { class: 'sep' }), ui.lib, ui.undo, ui.redo, el('span', { class: 'sep' }), ui.examples, ui.draft, ui.saved, ui.show, ui.tidy, ui.fit, el('span', { class: 'grow' }), ui.status, el('span', { class: 'sep' }), ui.theme, ui.help, ui.more, ui.ins);
    CK.$('#corner').append(CK.button('minus', 'Zoom out', () => V.zoomBy(1 / 1.25)), el('button', { type: 'button', class: 'btn', id: 'zoom', 'data-tip': 'Actual size', 'aria-label': 'Actual size', onclick: () => V.zoomBy(1 / V.z) }), CK.button('plus', 'Zoom in', () => V.zoomBy(1.25)));
    CK.$('#corner').append(el('button', { type: 'button', class: 'btn', text: 'Inspect', 'data-tip': 'Find nodes, issues and slow steps (Alt+Shift+I)', onclick: CK.inspectRecipe }));
    CK.canvasTools.setup();
  };
  T.theme = (t, quiet) => {
    document.documentElement.dataset.theme = t;
    if (!quiet) CK.store.set('theme', t);
    ui.theme.replaceChildren(CK.icon(t === 'dark' ? 'sun' : 'moon'));
  };
  T.sync = () => {
    if (!ui.name) return;
    if (document.activeElement !== ui.name) { ui.name.value = S.name; ui.name.dispatchEvent(new Event('input')); }
    ui.undo.disabled = !M.canUndo();
    ui.redo.disabled = !M.canRedo();
    ui.draft.classList.toggle('on', !!M.draft());
    ui.draft.setAttribute('aria-pressed', String(!!M.draft()));
    ui.draft.disabled = ui.show.disabled = !S.open;
    ui.show.classList.toggle('on', S.show.all || S.show.follow || S.shown.size > 0);
    ui.lib.classList.toggle('on', document.body.classList.contains('lib-open'));
    ui.ins.classList.toggle('on', I.isOpen());
    document.title = S.open ? `${S.name} - Cricket` : 'Cricket';
    CK.$('#empty').hidden = !S.open || S.nodes.size > 0;
  };
  function recipes(anchor) {
    CK.menu([{ label: 'New recipe', icon: 'plus', run: () => H.send({ t: 'new' }) }, { label: 'Open a file', icon: 'open', run: C.import }, null, S.components.length ? { title: 'In this model' } : null,
      ...S.components.map((c) => ({ label: c.name || c.recipe || 'Untitled', doc: c.recipe && c.recipe !== c.name ? c.recipe : '', icon: c.ref === S.ref ? 'right' : 'Solids', run: () => H.send({ t: 'open', ref: c.ref }) }))].filter((x, i, a) => x || (i && a[i + 1])), anchor);
  }
  function examples() { CK.browseExamples(); }
  function saved(anchor) {
    const on = M.activeState();
    CK.menu([...M.states().map((s) => ({ label: s.name, icon: s === on ? 'check' : 'right', run: () => { M.loadState(s); done(); } })), M.states().length ? null : { title: 'Nothing saved yet' },
      { label: 'Save these settings', icon: 'plus', off: !M.canSave(), doc: M.canSave() ? '' : 'Show a control in Entity Info first', run: () => { V.select([]); I.open(true); I.saveNew(); } }], anchor);
  }
  function showing(anchor) {
    const row = (k, label, doc) => ({ label, doc, icon: S.show[k] ? 'check' : null, run: () => C.show(k) });
    CK.menu([row('follow', 'What I select', 'The result of the selected nodes'), row('all', 'Every node', 'All points, curves and shapes on the way'), row('numbers', 'With numbers', 'The position in the list, beside each item'), null,
      { label: 'Nothing', icon: 'close', off: !S.show.all && !S.show.follow && !S.shown.size, run: C.showNone }, { title: 'Or press the eye on a node' }], anchor);
  }
  function more(anchor) {
    CK.menu([{ label: 'Find it in SketchUp', icon: 'target', run: () => H.send({ t: 'zoom' }) }, { label: 'Handles in the model', icon: 'target', off: !S.open, doc: 'Drag the sizes in SketchUp itself', run: () => H.send({ t: 'handles' }) }, { label: 'Bake a plain copy', icon: 'Solids', off: !S.open, doc: 'Ordinary geometry beside this one, which stays live', run: () => H.send({ t: 'bake', ref: S.ref }) },
      { label: 'Bake and replace', icon: 'Solids', off: !S.open, doc: 'This component loses its recipe. Undo in SketchUp brings it back', run: () => H.send({ t: 'bake', ref: S.ref, replace: true }) }, null, { label: 'Save as a file', icon: 'Finish', off: !S.open, run: C.export }, { label: 'Open a file', icon: 'open', run: C.import }, null,
      { label: 'Examples', icon: 'open', run: examples },
      { label: 'Guided project', icon: 'help', run: CK.guide },
      { label: 'Recipe recovery', icon: 'open', run: CK.recovery.open }, { label: 'Keyboard and mouse', icon: 'help', key: '?', run: CK.help },
      { label: 'First steps', icon: 'help', doc: 'A fence in ten minutes. Opens in your browser', run: () => H.send({ t: 'help', page: 'first_steps' }) }, { label: 'Report a problem', icon: 'note', doc: 'A form on GitHub. Opens in your browser', run: () => H.send({ t: 'help', page: 'problem' }) }, { title: `Cricket ${S.version}` }], anchor);
  }
  const problems = () => [...S.nodes.values()].filter((n) => !M.spec(n) || M.state(n.id).kind === 'err');
  let nextProblem = 0;
  function firstProblem() {
    const bad = problems().map((n) => n.id).concat([...S.nodes.keys()].filter((id) => M.state(id).kind === 'warn'));
    if (!bad.length) return;
    const id = bad[nextProblem++ % bad.length];
    V.select([id]);
    V.reveal(id);
  }
  T.status = () => {
    let kind = 'ok', text = '';
    const r = S.result, bad = S.open ? problems().length : 0;
    if (H.online === false) { kind = 'off'; text = H.kind() === 'sketchup' ? 'Not connected' : 'Not connected, trying again'; }
    else if (H.online == null) { kind = 'busy'; text = 'Connecting'; }
    else if (!S.open) text = 'Ready';
    else if (H.busySince && performance.now() - H.busySince > 180) { kind = 'busy'; text = 'Working…'; }
    else if (r && r.error) { kind = 'err'; text = r.error; }
    else if (bad) { kind = 'err'; text = `${CK.plural(bad, 'node')} ${bad === 1 ? 'has' : 'have'} a problem`; }
    else if (r) {
      const s = r.stats || {}, bits = [r.draft ? 'Draft' : r.older ? 'A Freeze holds an older result' : 'Up to date', CK.ms(r.took || s.total_ms || r.ms || 0)];
      if (s.faces) bits.push(CK.plural(s.faces, 'face'));
      if (s.copies) bits.push(CK.plural(s.copies, 'copy', 'copies'));
      if (r.draft && r.draft.left_out.length) bits.push(`${r.draft.left_out.slice(0, 2).join(' and ')}${r.draft.left_out.length > 2 ? ` and ${r.draft.left_out.length - 2} more` : ''} left out`);
      text = bits.join(', ');
    } else text = S.nodes.size ? 'Not worked out yet' : 'Empty recipe';
    ui.status.className = 'status is-' + kind;
    ui.status.lastChild.textContent = text;
    ui.status.dataset.tip = (H.online ? (H.kind() === 'sketchup' ? 'Connected to SketchUp. ' : 'Connected to the test server. ') : '') + text + (bad ? '. Click to go to it' : '') + spent(r);
  };

  // Where the time of the last change went.
  function spent(r) {
    if (!r || r.ms == null || !S.open) return '';
    const s = r.stats || {}, all = Object.keys(r.nodes || {}).length, bits = [`Calculating ${CK.ms(r.ms)}, ${r.computed || 0} of ${CK.plural(all, 'node')} worked out anew`];
    if (s.write_ms != null) bits.push(`drawing in SketchUp ${CK.ms(s.write_ms)}`);
    if (r.took) { const rest = r.took - r.ms - (s.write_ms || 0); if (rest >= 1) bits.push(`the rest ${CK.ms(rest)}`); bits.push(`all together ${CK.ms(r.took)}`); }
    return `. ${bits.join('; ')}.${S.compiled === true ? ' The quick C++ part is on.' : S.compiled ? ` The quick C++ part is off: ${S.compiled}.` : ''}`;
  }

  // ---- messages ----------------------------------------------------------------------------------
  H.on('online', () => { T.status(); if (!S.open) CK.start.show(); });
  H.on('busy', () => { T.status(); if (H.busySince) setTimeout(T.status, 200); });
  H.on('silent', () => CK.toast('SketchUp did not answer. Your change is kept here and will be sent with the next one', 'error'));
  H.on('init', (m) => {
    S.compiled = m.compiled;
    S.specs = new Map(m.nodes.map((s) => [s.id, Object.assign({ inputs: [], outputs: [], keywords: [] }, s, { inputs: (s.inputs || []).map(portIn), outputs: (s.outputs || []).map(portIn) })]));
    S.base = m.categories.filter((c) => m.nodes.some((s) => s.category === c));
    S.library = m.library || {};
    S.scripts = m.scripts || {};
    mine();
    S.examples = m.examples || [];
    S.version = m.version || '';
    S.host = m.host || '';
    L.fill();
    if (S.open) { V.sync(); I.render(); }
    CK.start.show();
    T.status();
    const q = new URLSearchParams(location.search);
    if (q.get('example') && !S.open) H.send({ t: 'example', id: q.get('example') });
  });
  // The list of nodes begins with those made for this recipe only, then the person's own.
  const OWN = ['In this recipe', 'My nodes'];
  function mine() {
    M.blockSpecs();
    S.categories = OWN.filter((c) => [...S.specs.values()].some((s) => s.category === c)).concat(S.base || []);
    const now = [...S.specs.values()].filter((s) => OWN.includes(s.category)).map((s) => s.id + s.name + s.category).join();
    if (now !== S.mineShown && L.fill) { S.mineShown = now; L.fill(); }
  }
  H.on('library', (m) => { S.library = m.items || {}; S.scripts = m.scripts || {}; CK.script.shelf(); mine(); I.render(); });
  const portIn = (p) => Object.assign({ label: p.name }, p);

  function show(m) {
    CK.recovery.switchRecipe(!S.open || m.ref !== S.ref || m.origin === 'open');
    const same = S.open && m.ref === S.ref && m.origin !== 'open', before = same && new Map([...S.nodes].map(([id, n]) => [id, JSON.stringify([n.type, n.inputs, n.label, n.publish])]));
    CK.closePop(true);
    V.cancel();
    if (!same) { V.nodes.forEach((v) => v.el.remove()); V.nodes.clear(); }
    S.ref = m.ref == null ? null : m.ref;
    document.body.classList.remove('starting');
    CK.$('#start').hidden = true;
    CK.$('#start').replaceChildren(); // Release the gallery canvases while editing.
    V.measure();
    if (!same) V.forgetOverview();
    M.load(m.graph, { keep: same });
    mine();
    V.placeMissing();
    V.sync();
    M.rebase();
    if (!same) V.first();
    else {
      const news = [...S.nodes].filter(([id, n]) => before.get(id) !== JSON.stringify([n.type, n.inputs, n.label, n.publish])).map(([id]) => id);
      if (m.origin === 'mcp') V.flash(news);
      const b = news.length && V.bounds(news), a = b && V.toScreen(b[0], b[1]);
      if (m.origin === 'mcp' && b && !V.inside({ x: a[0], y: a[1] })) V.fit();
    }
    if (m.look && m.look.length) { V.openGroups(m.look); V.select(m.look); V.fit(m.look, true); }
    I.render();
    T.sync();
    T.status();
    C.look(true);
  }
  H.on('graph', show);
  H.on('tags', (m) => {
    const v = V.nodes.get(m.node), n = S.nodes.get(m.node);
    if (!v) return;
    CK.menu([{ title: 'Tags in this model' }, ...m.items.map((t) => ({ label: t, icon: n.inputs.tag === t ? 'check' : null, run: () => V.edit(m.node, 'tag', t, true) }))], v.el);
  });
  H.on('result', (m) => { S.result = m; CK.canvasTools.refresh(); V.results(); I.results(); T.status(); CK.paper.stale(); });
  H.on('values', (m) => {
    for (const id in m.values) { const n = S.nodes.get(id); if (n) { const x = m.values[id]; M.widen(n, x); M.set(n, 'value', n.type === 'slider_2d' && typeof x === 'string' ? x.split(/[;,\s]+/).map(Number) : x); I.values(id); } }
    M.commit('entity-info', true);
    V.sync();
  });
  // Somebody drags a handle in the model. A length can go past its ends there, and they go along.
  H.on('dragged', (m) => {
    const n = S.nodes.get(m.node);
    if (!n) return;
    for (const k in m.inputs) M.set(n, k, m.inputs[k]);
    I.values(m.node);
    M.commit('handle', true);
    V.sync();
  });
  H.on('exposed', (m) => {
    M.load(m.graph, { keep: true });
    mine();
    V.placeMissing(); V.sync(); M.rebase();
    H.queueGraph(false);
    if (m.ids.length) { V.select(m.ids); V.flash(m.ids); }
    T.sync();
    CK.toast(m.text);
  });
  H.on('opening', C.stopPlay);
  // In a browser only: another tab is at work. Nothing can be changed here until this one takes over.
  let away = null;
  H.on('elsewhere', () => {
    if (away) return;
    C.stopPlay();
    V.cancel();
    CK.closePop(true);
    const text = 'Cricket is open in another tab';
    away = el('dialog', { class: 'welcome', id: 'elsewhere', 'aria-label': text, oncancel: (e) => e.preventDefault() }, el('header', {}, el('h2', { text })),
      el('p', { text: 'Only one can be used at a time. What was done there comes along.' }), el('footer', {}, el('button', { type: 'button', class: 'main', text: 'Use it here', onclick: H.takeOver })));
    document.body.append(away);
    away.showModal();
  });
  H.on('here', () => { if (away) away.remove(); away = null; });
  H.on('dropped', () => CK.toast('Nothing was saved, because the last change gave no result. Press the button again', 'error'));
  H.on('page', CK.paper.show);
  H.on('script_ok', CK.script.done);
  H.on('script_bad', CK.script.bad);
  H.on('script_ask', CK.script.ask);
  H.on('script_kept', CK.script.kept);
  H.on('values_of', I.valuesOf);
  H.on('components', (m) => { S.components = m.items || []; if (!S.open) CK.start.show(); });
  H.on('closed', () => { CK.recovery.switchRecipe(true); H.reset(); M.close(); V.sync(); I.render(); T.sync(); CK.start.show(); T.status(); });
  H.on('toast', (m) => CK.toast(m.text, m.level));
  M.on((what, info) => { if (what === 'change') { H.queueGraph(info.cosmetic); C.look(); mine(); T.status(); if (!S.sel.size && I.isOpen() && !CK.$('#inspector').contains(document.activeElement)) I.render(); } T.sync(); });

  // ---- keyboard --------------------------------------------------------------------------------------
  // The nearest node in a direction from the selected one.
  function step(dx, dy) {
    const ids = [...S.sel], from = ids.length && V.bounds(ids);
    const mid = (b) => [(b[0] + b[2]) / 2, (b[1] + b[3]) / 2];
    const at = from ? mid(from) : V.centre();
    let best = Infinity, got = null;
    for (const id of S.nodes.keys()) {
      if (S.sel.has(id) || V.folded(id)) continue;
      const p = mid(V.bounds([id])), x = p[0] - at[0], y = p[1] - at[1], along = x * dx + y * dy, off = Math.abs(x * dy) + Math.abs(y * dx);
      if (from && along <= 4) continue;
      const d = Math.abs(along) + off * (dx ? 1.2 : 2);
      if (d < best) { best = d; got = id; }
    }
    if (got) { V.select([got]); V.reveal(got); }
  }
  const REGIONS = ['#bar', '#library', '#stage', '#inspector'];
  function region() {
    const now = REGIONS.findIndex((r) => CK.$(r).contains(document.activeElement));
    for (let i = 1; i <= REGIONS.length; i++) {
      const r = CK.$(REGIONS[(now + i + REGIONS.length) % REGIONS.length]);
      const f = r.id === 'stage' ? r : [...r.querySelectorAll('button:not(:disabled), input')].find((x) => x.offsetParent);
      if (f && r.offsetParent) { f.focus(); return; }
    }
  }
  function onKey(e) {
    if (e.defaultPrevented || away) return;
    const ctrl = e.ctrlKey || e.metaKey, k = e.key, field = CK.isField(e.target);
    if (k === 'F6') { e.preventDefault(); region(); return; }
    if (k === 'Escape') {
      if (C.stopPlay()) return;
      if (V.cancel()) return;
      if (e.target !== stage() && S.open) { stage().focus({ preventScroll: true }); return; }
      V.select([]);
      return;
    }
    if (CK.popOpen() && !ctrl) return;
    if (ctrl && e.shiftKey && k.toLowerCase() === 'd') { e.preventDefault(); C.draft(); return; }
    if (ctrl) {
      const run = { h: C.quiet, z: e.shiftKey ? C.redo : C.undo, y: C.redo, d: C.duplicate, g: e.shiftKey ? () => C.ungroup() : C.group, l: C.tidy, k: C.fold, a: () => V.select([...S.nodes.keys()]), 0: () => V.fit(), '=': () => V.zoomBy(1.25), '+': () => V.zoomBy(1.25), '-': () => V.zoomBy(0.8), i: () => I.open(!I.isOpen()), e: C.power, m: () => C.pack(), b: () => L.open(!document.body.classList.contains('lib-open')), f: L.focus, s: () => { if (S.open) C.export(); } }[k.toLowerCase()];
      if (!run || (field && 'zyda'.includes(k.toLowerCase())) || !S.open) return;
      e.preventDefault();
      run();
      return;
    }
    if (field || !S.open) return;
    if (e.altKey && e.shiftKey && !ctrl && e.code === 'KeyI') { e.preventDefault(); CK.inspectRecipe(); return; }
    const onStage = e.target === stage() || e.target === document.body || (stage().contains(e.target) && !e.target.closest('button, .slider'));
    if (k === ' ') { if (onStage) { e.preventDefault(); V.space(true); } return; }
    if (k === '?') { e.preventDefault(); CK.help(); return; }
    if (!onStage) return;
    const arrow = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[k];
    if (arrow) {
      e.preventDefault();
      if (e.altKey && S.sel.size) { const d = e.shiftKey ? 40 : 8; S.sel.forEach((id) => { const n = S.nodes.get(id); if (!V.overview()) n.pos = [n.pos[0] + arrow[0] * d, n.pos[1] + arrow[1] * d]; }); S.groups.forEach((g) => { if (V.overview() && g.at && g.nodes.some((id) => S.sel.has(id))) g.at = [g.at[0] + arrow[0] * d, g.at[1] + arrow[1] * d]; }); M.commit('nudge'); V.sync(); } else step(arrow[0], arrow[1]);
      return;
    }
    const run = { Delete: C.remove, Backspace: C.remove, F2: C.rename, Home: () => V.fit(e.shiftKey ? [...S.sel] : null),
      Enter: () => { const v = S.sel.size === 1 && V.nodes.get([...S.sel][0]); const f = v && v.el.querySelector('.slider, input, select, .switch, .colour, .pt'); if (f) f.focus({ preventScroll: true }); },
      ContextMenu: () => { const id = [...S.sel][0], b = id && V.bounds([id]), p = b ? V.toScreen(b[0] + 20, b[1] + 12) : [V.mouse().x, V.mouse().y]; C.context({ clientX: p[0], clientY: p[1] }); } }[k];
    if (run) { e.preventDefault(); run(); return; }
    if (k === 'Tab' && !e.shiftKey && e.target === stage()) { e.preventDefault(); openPalette(); return; }
    if (k.length === 1 && !e.altKey) { e.preventDefault(); openPalette(k); }
  }
  function openPalette(text) {
    const p = V.mouse(), r = stage().getBoundingClientRect();
    CK.palette(Object.assign(V.inside(p) ? { x: p.x, y: p.y } : { x: r.left + r.width / 2 - 180, y: r.top + r.height / 3 }, { text }));
  }
  const textFocus = () => CK.isField(document.activeElement);
  function onClip(e) {
    if (textFocus() || !S.open || away) return;
    if (e.type === 'paste') { e.preventDefault(); C.paste(e.clipboardData && e.clipboardData.getData('text/plain')); return; }
    if (!S.sel.size || (String(getSelection()) && !stage().contains(document.activeElement))) return; // text picked in the details panel
    const t = e.type === 'cut' ? C.cut() : C.copy();
    if (t && e.clipboardData) { e.preventDefault(); e.clipboardData.setData('text/plain', t); }
  }

  // ---- start --------------------------------------------------------------------------------------------
  T.init();
  V.init();
  L.init();
  I.init();
  const dark = matchMedia('(prefers-color-scheme: dark)'), q = new URLSearchParams(location.search);
  T.theme(q.get('theme') || CK.store.get('theme', null) || (dark.matches ? 'dark' : 'light'), true);
  dark.addEventListener('change', () => { if (!CK.store.get('theme', null)) T.theme(dark.matches ? 'dark' : 'light', true); });
  document.body.classList.toggle('lib-open', CK.store.get('library', innerWidth >= 1000));
  document.body.classList.toggle('ins-open', CK.store.get('inspector', innerWidth >= 1200));
  V.measure();
  addEventListener('keydown', onKey);
  addEventListener('keyup', (e) => { if (e.key === ' ') V.space(false); });
  addEventListener('blur', () => { V.space(false); });
  ['copy', 'cut', 'paste'].forEach((t) => document.addEventListener(t, onClip));
  T.sync();
  T.status();
  window.CricketUI = { receive: H.receive };
  H.send({ t: 'ready' });
})();
