/* Library on the left, inspector on the right, start screen, help. */
(function () {
  'use strict';
  const CK = window.CK;
  const { el, S, M, W, H, V } = CK;

  // ---- library -------------------------------------------------------------------
  const L = (CK.L = {});
  const unfolded = new Set(CK.store.get('unfolded', ['Controls']));
  L.init = () => {
    const box = CK.$('#library');
    const find = el('input', { class: 'find', type: 'search', placeholder: 'Find a node', 'aria-label': 'Find a node in the list', spellcheck: 'false', oninput: () => fillList(find.value.trim()) });
    const list = el('div', { class: 'lib-list' });
    const rail = el('nav', { class: 'rail', 'aria-label': 'Categories' });
    box.append(rail, el('div', { class: 'lib' }, el('div', { class: 'findbox' }, CK.icon('search', 14), find), list));
    find.addEventListener('keydown', (e) => { if (e.key === 'Escape') { find.value = ''; fillList(''); V.stage.focus(); } if (e.key === 'ArrowDown') { const f = list.querySelector('.lib-item'); if (f) { e.preventDefault(); f.focus(); } } });
    list.addEventListener('keydown', (e) => {
      const all = [...list.querySelectorAll('button')].filter((b) => b.offsetParent), i = all.indexOf(document.activeElement);
      if (e.key === 'ArrowDown' || e.key === 'ArrowUp') { e.preventDefault(); (all[i + (e.key === 'ArrowDown' ? 1 : -1)] || find).focus(); }
    });
    // Everything of a category, under its headings. A search shows all categories, otherwise only the open ones are unfolded.
    L.fill = () => {
      rail.replaceChildren(...S.categories.map((c) => el('button', { type: 'button', class: 'btn', 'aria-label': c, 'data-tip': c, onclick: () => { L.open(true); unfold(c, true); find.value = ''; fillList(''); const s = list.querySelector(`[data-cat="${c}"]`); if (s) list.scrollTop = s.offsetTop - list.offsetTop; } }, CK.icon(c))));
      fillList(find.value.trim());
    };
    function unfold(c, on) { if (on) unfolded.add(c); else unfolded.delete(c); CK.store.set('unfolded', [...unfolded]); }
    function grouped(items) {
      const out = [];
      let last = null;
      for (const s of items) {
        if (s.section && s.section !== last) out.push(el('h4', { class: 'lib-part', text: s.section }));
        last = s.section;
        out.push(item(s));
      }
      return out;
    }
    function fillList(q) {
      list.replaceChildren();
      const sections = new Map(S.categories.map(c => [c, []]));
      const scores = new Map();
      for (const spec of S.specs.values()) {
        const score = q ? CK.match(spec, q) : 1;
        if (score <= 0) continue;
        scores.set(spec, score);
        sections.get(spec.category)?.push(spec);
      }
      const groups = [...sections];
      if (q) {
        for (const [, specs] of groups) specs.sort((a, b) => scores.get(b) - scores.get(a));
        groups.sort((a, b) => (scores.get(b[1][0]) || 0) - (scores.get(a[1][0]) || 0));
      }
      for (const [c, items] of groups) {
        if (!items.length) continue;
        const open = !!q || unfolded.has(c);
        const body = el('div', { class: 'lib-items', hidden: !open }, open && (q ? items.map(item) : grouped(items)));
        const head = el('button', { type: 'button', class: 'lib-cat', 'aria-expanded': String(open), data: { cat: c }, onclick: () => {
          const now = body.hidden;
          if (now && !body.children.length) body.append(...grouped(items));
          body.hidden = !now;
          head.setAttribute('aria-expanded', String(now));
          unfold(c, now);
        } }, CK.icon(c, 15), el('span', { class: 'grow', text: c }), el('small', { text: items.length }), CK.icon('down', 12));
        list.append(head, body);
      }
      if (!list.children.length) list.append(el('p', { class: 'dim none', text: S.specs.size ? 'Nothing found' : 'Waiting for the list of nodes' }));
    }
    function item(spec) {
      const b = el('button', { type: 'button', class: 'lib-item' }, CK.nodeIcon(spec.id, spec.category, 18), el('span', { text: spec.name }));
      let ghost = null, from = null;
      b.addEventListener('pointerenter', () => { if (!ghost) CK.tipShow(b, () => libTip(spec), 260, 'right'); });
      b.addEventListener('pointerleave', CK.tipHide);
      b.addEventListener('pointerdown', (e) => { if (!e.button) { from = [e.clientX, e.clientY]; b.setPointerCapture(e.pointerId); } });
      b.addEventListener('pointermove', (e) => {
        if (!from) return;
        if (!ghost && Math.hypot(e.clientX - from[0], e.clientY - from[1]) > 5) { ghost = document.body.appendChild(el('div', { class: 'ghost' }, CK.icon(spec.category, 15), spec.name)); CK.tipHide(); }
        if (ghost) { ghost.style.transform = `translate(${e.clientX - 20}px,${e.clientY - 12}px)`; ghost.classList.toggle('ready', V.inside({ x: e.clientX, y: e.clientY })); }
      });
      const drop = (e) => {
        if (ghost) { ghost.remove(); if (e.type === 'pointerup' && V.inside({ x: e.clientX, y: e.clientY }) && S.open) { const [x, y] = V.toWorld(e.clientX - 20, e.clientY - 12); CK.C.placed(CK.C.place(spec.id, [x, y])); } ghost = null; from = 'done'; setTimeout(() => { from = null; }); return; }
        from = null;
      };
      if (spec.category === 'My nodes') b.addEventListener('contextmenu', (e) => { e.preventDefault(); from = null; CK.tipHide(); CK.menu([{ label: 'Take out of My nodes', icon: 'trash', danger: true, off: !S.library[spec.id], doc: 'Recipes that use it keep their own copy', run: () => CK.C.dropNode(spec.id) }], { x: e.clientX, y: e.clientY }); });
      b.addEventListener('pointerup', drop);
      b.addEventListener('pointercancel', drop);
      b.addEventListener('click', () => { if (from === 'done' || !S.open) return; CK.C.placed(CK.C.place(spec.id, CK.C.spot())); });
      return b;
    }
    L.open = (on) => { document.body.classList.toggle('lib-open', on); CK.store.set('library', on); setTimeout(V.measure); if (CK.T) CK.T.sync(); };
    L.focus = () => { L.open(true); find.focus(); find.select(); };
  };
  function libTip(spec) {
    const line = (p) => el('li', {}, el('i', { class: `dot t-${p.type} a-${p.access || 'item'}` }), el('span', { text: p.label }), el('small', { text: M.kind(p) }));
    const ins = spec.inputs.filter((p) => p.wire !== false);
    return el('div', { class: 'lib-tip' }, el('b', { text: spec.name }), el('p', { text: spec.doc || '' }),
      CK.exampleFor(spec.id) && el('p', { text: CK.exampleFor(spec.id) }),
      ins.length > 0 && [el('h4', { text: 'In' }), el('ul', {}, ins.slice(0, 8).map(line))], el('h4', { text: 'Out' }), el('ul', {}, spec.outputs.map(line)), el('p', { class: 'dim', text: 'Drag onto the canvas, or click' }));
  }

  // ---- inspector --------------------------------------------------------------------
  const I = (CK.I = {});
  let box, shown = null, editors = {}, viewers = {}, follow = []; // follow: what else to renew when a value changes
  I.init = () => { box = CK.$('#inspector'); };
  I.open = (on) => { document.body.classList.toggle('ins-open', on); CK.store.set('inspector', on); setTimeout(V.measure); if (on) I.render(); if (CK.T) CK.T.sync(); };
  I.isOpen = () => document.body.classList.contains('ins-open');
  I.values = (id) => {
    if (!I.isOpen()) return;
    follow.forEach((f) => f());
    if (id !== shown) return;
    const n = S.nodes.get(id);
    for (const k in editors) if (!M.isWire(n.inputs[k])) { editors[k].w.set(n.inputs[k]); editors[k].reset.hidden = n.inputs[k] === undefined; }
  };
  I.render = () => {
    if (!box || !I.isOpen()) return;
    editors = {};
    viewers = {};
    follow = [];
    shown = null;
    const ids = [...S.sel].filter((id) => S.nodes.has(id)), top = box.scrollTop, same = box.dataset.for === ids.join();
    box.dataset.for = ids.join();
    box.replaceChildren(...(ids.length === 1 ? forNode(S.nodes.get(ids[0])) : ids.length ? forMany(ids) : forRecipe()));
    if (same) box.scrollTop = top;
  };

  const section = (title, ...kids) => el('section', {}, el('h3', { text: title }), ...kids);
  function forNode(n) {
    const spec = M.spec(n), ports = M.ports(n);
    shown = n.id;
    const label = W.text({ label: 'Name of this node', value: n.label || '', placeholder: spec ? spec.name : n.type, onInput: (v) => { if (v.trim()) n.label = v.trim(); else delete n.label; M.commit(); V.sync(); }, enter: () => V.stage.focus() });
    label.el.classList.add('name');
    const out = [el('div', { class: 'ins-head' }, CK.icon(spec ? spec.category : 'help', 18), label.el,
      M.showable(n) && CK.button('eye', 'Show this result in SketchUp', () => CK.C.preview(n.id), { class: M.shows(n.id) ? 'on' : '' })),
    el('p', { class: 'kind', text: spec ? `${spec.name}, ${spec.category.toLowerCase()}` : 'Unknown node' })];
    if (spec) out.push(el('p', { class: 'doc', text: spec.doc || '' }));
    else out.push(el('p', { class: 'problem err', text: `This version of Cricket has no node called "${n.type}". Its settings are kept.` }));
    out.push(el('div', { class: 'state' }));
    if (n.type === 'script' || M.script(n)) out.push(el('button', { type: 'button', class: 'wide-btn pick', text: n.type === 'script' ? 'Write the script' : 'Open the script', onclick: () => CK.script.open(n.id) }));
    if (spec && spec.control) {
      const sw = W.bool({ label: "Show in SketchUp's Entity Info", value: !!n.publish, onInput: () => CK.C.publish([n.id]) });
      out.push(el('label', { class: 'switch-row' }, el('span', { class: 'grow' }, "Show in SketchUp's Entity Info", el('small', { text: 'Lets you change it without opening this window' })), sw.el));
      if (n.type === 'slider' && n.publish) {
        const box = W.bool({ label: 'As a number box', value: !!n.number_box, onInput: () => CK.C.numberBox([n.id]) }), why = el('small'), row = el('label', { class: 'switch-row as-box' }, el('span', { class: 'grow' }, 'As a number box', why), box.el);
        const say = () => { why.textContent = M.tooFine(n) ? CK.TOO_FINE : 'Type the exact value there instead of sliding'; };
        say();
        follow.push(say);
        out.push(row);
      }
      if (n.type === 'slider') {
        const on = W.bool({ label: 'Handle in the model', value: !!n.handle, onInput: () => CK.C.handle([n.id]) }), link = (text, run) => el('button', { type: 'button', class: 'link', onclick: run }, text), placed = M.handlePlaced(n);
        out.push(el('label', { class: 'switch-row handle-row' }, el('span', { class: 'grow' }, 'Handle in the model', el('small', { text: placed ? 'On the point you chose' : n.handle ? 'Cricket finds the place' : 'Drag it in SketchUp itself' })), on.el));
        if (n.handle) out.push(el('div', { class: 'when-row handle-place' }, link(placed ? 'Choose another point' : 'Choose the point yourself', () => CK.C.placeHandle(n.id)), placed && link('Let Cricket find it', () => CK.C.handle([n.id], true))));
      }
    }
    if (M.inInfo(n)) {
      const when = M.ruleText(n), now = el('small'), at = (e) => CK.C.showWhen(n.id, e.currentTarget);
      out.push(when ? el('div', { class: 'when-row' }, el('span', { class: 'grow' }, `Only when ${when}`, now), el('button', { type: 'button', class: 'link', onclick: at }, 'Change'), el('button', { type: 'button', class: 'link', onclick: () => CK.C.always(n.id) }, 'Always show'))
        : el('button', { type: 'button', class: 'link when-add', onclick: at }, 'Show only when…'));
      const say = () => { now.textContent = M.hidden(n) ? (spec.control ? 'Not shown now. It keeps its value' : 'Not shown now') : 'Shown now'; };
      say();
      follow.push(say);
    }
    if (ports.ins.length) out.push(section(spec && spec.control ? 'Settings' : 'Inputs', ports.ins.map((p) => inputRow(n, p))));
    if (ports.outs.length) out.push(section('Results', ports.outs.map((p, i) => outputRow(n, p, i === 0))));
    if (n.type !== 'note') out.push(section('Note', W.text({ label: 'Note', value: n.note || '', lines: 2, placeholder: 'Anything worth remembering', onInput: (v) => { if (v.trim()) n.note = v.trim(); else delete n.note; M.commit(); V.sync(); } }).el));
    out.push(el('p', { class: 'id', text: `id: ${n.id}`, 'data-tip': 'The name formulas, recipes and Claude use for this node' }));
    setTimeout(I.results);
    return out;
  }
  // What a "From the model" node uses: nothing to type, only to pick.
  function pickRow(n) {
    const v = n.inputs.link, names = M.picked(n), SHOW = 40;
    const button = (text, mode, tip) => el('button', { type: 'button', class: 'wide-btn', 'data-tip': tip, onclick: () => CK.C.pick(n.id, mode) }, text);
    return el('div', { class: 'irow picks' }, el('div', { class: 'ilabel' }, el('span', { text: 'Picked' }), names.length > 0 && el('small', { text: v.text || '' })),
      names.length ? el('div', { class: 'froms' }, names.slice(0, SHOW).map((t, i) => el('span', { class: 'from' }, el('button', { type: 'button', class: 'link', 'data-tip': 'Select it in SketchUp', text: names.filter((x) => x === t).length > 1 ? `${t} ${names.slice(0, i + 1).filter((x) => x === t).length}` : t, onclick: () => CK.C.showPicked(n.id, i) }),
        el('button', { type: 'button', class: 'btn tiny', 'aria-label': `Take out ${t}`, 'data-tip': 'Take it out of the list. The original stays', onclick: () => CK.C.pick(n.id, 'remove', i) }, CK.icon('close', 12)))), names.length > SHOW && el('p', { class: 'dim', text: `and ${names.length - SHOW} more` })) : el('p', { class: 'dim', text: v ? v.text || 'Nothing picked' : 'Nothing yet' }),
      el('div', { class: 'pickbar' }, button('Use selection', 'replace', 'Use what is selected in SketchUp instead of this list'), names.length > 0 && button('Add', 'add', 'Add what is selected in SketchUp'), names.length > 0 && button('Clear', 'clear', 'Empty the list. The originals stay')),
      el('p', { class: 'idoc', text: 'Select groups, faces, lines or guide points in SketchUp, then press Use selection.' }));
  }
  const KIND = { corner: 'Corner', middle: 'Middle of an edge', centre: 'Centre of a circle' };
  // The picked points of a Dimension, or the views that were dragged on a page.
  function keptRow(n, p) {
    const v = n.inputs[p.name], dim = /^dimension(_angle)?$/.test(n.type), list = !v ? [] : dim ? (v.points || []).map((x) => KIND[x.kind] || x.kind) : Object.keys(v).map((k) => k.replace('/', ': '));
    return el('div', { class: 'irow picks' }, el('div', { class: 'ilabel' }, el('span', { text: p.label })), list.length ? el('div', { class: 'froms' }, list.map((t) => el('span', { class: 'from' }, el('span', { class: 'link', text: t })))) : el('p', { class: 'dim', text: dim ? 'None yet' : 'Every view is in its own place' }),
      el('div', { class: 'pickbar' }, dim ? el('button', { type: 'button', class: 'wide-btn', onclick: () => CK.C.dimension(n.id) }, list.length ? 'Pick again' : 'Pick points') : el('button', { type: 'button', class: 'wide-btn', onclick: () => CK.paper.open(n.id) }, 'Enlarge the page'),
        !dim && list.length > 0 && el('button', { type: 'button', class: 'wide-btn', onclick: () => { V.edit(n.id, 'moves', undefined, true); I.render(); } }, 'Put all back')));
  }
  function foundRow(n) {
    const names = M.picked(n), v = n.inputs.link;
    return el('div', { class: 'irow picks' }, el('div', { class: 'ilabel' }, el('span', { text: 'Found' }), el('small', { text: v ? v.text || '' : '' })),
      names.length > 0 && el('div', { class: 'froms' }, names.slice(0, 40).map((t, i) => el('span', { class: 'from' }, el('button', { type: 'button', class: 'link', 'data-tip': 'Select it in SketchUp', text: t, onclick: () => CK.C.showPicked(n.id, i) }))), names.length > 40 && el('p', { class: 'dim', text: `and ${names.length - 40} more` })),
      el('button', { type: 'button', class: 'wide-btn', onclick: () => CK.C.tags(n.id) }, 'Choose a tag'));
  }
  function tableRow(n) {
    return el('div', { class: 'irow' }, el('div', { class: 'ilabel' }, el('span', { text: 'Table' })), el('p', { class: 'dim', text: n.inputs.data ? n.inputs.name || 'In this recipe' : 'Nothing yet, so a sample is used' }),
      el('button', { type: 'button', class: 'wide-btn', onclick: () => CK.C.table(n.id) }, n.inputs.data ? 'Choose another file' : 'Choose a file'), el('p', { class: 'idoc', text: 'CSV, text or Excel. A copy is kept in this recipe: choose the file again after changing it.' }));
  }
  function pictureRow(n) {
    const v = n.inputs.image;
    return el('div', { class: 'irow picture' }, el('div', { class: 'ilabel' }, el('span', { text: 'Picture' })), v ? el('img', { src: v, alt: 'The picture in this recipe' }) : el('p', { class: 'dim', text: 'Nothing yet, so a test picture is used' }),
      el('button', { type: 'button', class: 'wide-btn', onclick: () => CK.C.picture(n.id) }, v ? 'Change picture' : 'Choose picture'), el('p', { class: 'idoc', text: 'A small copy is kept in this recipe. You can also drop a file on the canvas.' }));
  }
  function inputRow(n, p) {
    if (n.type === 'picture' && p.name === 'image') return pictureRow(n);
    if (n.type === 'model_geometry' && p.name === 'link') return pickRow(n);
    if (n.type === 'note' && p.name === 'text') return el('div', { class: 'irow' }, W.text({ label: 'Text of the note', value: n.inputs.text || '', lines: 4, onInput: (x) => V.edit(n.id, 'text', x, true) }).el);
    if (n.type === 'tagged_geometry' && p.name === 'link') return foundRow(n);
    if (n.type === 'table_file' && p.name === 'data') return tableRow(n);
    if (V.KEPT[n.type] === p.name) return keptRow(n, p);
    const v = n.inputs[p.name], row = el('div', { class: 'irow' + (p.broken ? ' lost' : '') });
    const reset = el('button', { type: 'button', class: 'btn tiny', hidden: v === undefined || M.isWire(v), 'aria-label': `Reset ${p.label}`, 'data-tip': 'Back to the default', onclick: () => { V.edit(n.id, p.name, undefined, true); I.render(); } }, CK.icon('reset', 13));
    row.append(el('div', { class: 'ilabel' }, p.wire !== false && el('i', { class: `dot t-${p.type} a-${p.access || 'item'}` }), el('span', { text: p.label }), el('small', { text: p.wire === false ? '' : M.kind(p) }),
      p.wire !== false && !p.broken && CK.button('plus', `Nodes that fit "${p.label}"`, (e) => V.suggest(n.id, p.name, e && e.currentTarget), { class: 'suggest tiny' }), CK.C.exposable(n, p) && CK.button('pin', `Show "${p.label}" in Entity Info`, () => CK.C.expose(n.id, p.name), { class: 'expose tiny' }), reset));
    if (M.isWire(v)) {
      row.append(el('div', { class: 'froms' }, M.wires().filter((w) => w.to === n.id && w.in === p.name).map((w) => {
        const a = S.nodes.get(w.from);
        return el('span', { class: 'from' + (a ? '' : ' lost') }, el('button', { type: 'button', class: 'link', disabled: !a, text: a ? `${M.title(a)}, ${M.outPort(a, w.out).label.toLowerCase()}` : `${w.ref} is missing`, onclick: () => { V.select([w.from]); V.reveal(w.from); } }),
          el('button', { type: 'button', class: 'btn tiny', 'aria-label': 'Disconnect', 'data-tip': 'Disconnect', onclick: () => { M.disconnect(w); M.commit(); V.sync(); I.render(); } }, CK.icon('close', 12)));
      })));
    } else if (!p.broken) {
      const w = W.make({ port: p, value: v, wide: true, onInput: (x, final) => { V.edit(n.id, p.name, x, final); if (p.gallery) I.render(); }, clear: () => V.edit(n.id, p.name, undefined, true) });
      if (w) { editors[p.name] = { w, reset }; row.append(el('div', { class: 'ied' }, w.el)); } else row.append(el('p', { class: 'dim', text: p.required ? 'Connect a wire here' : 'Nothing connected' }));
    }
    if (p.doc) row.append(el('p', { class: 'idoc', text: p.doc }));
    return row;
  }
  function outputRow(n, p, open) {
    const what = el('small'), list = el('div', { class: 'viewer', hidden: !open });
    const view = { port: p.name, what, list, limit: 60, open };
    viewers[p.name] = view;
    const head = el('button', { type: 'button', class: 'ilabel out', 'aria-expanded': String(open), onclick: () => { view.open = !view.open; list.hidden = !view.open; head.setAttribute('aria-expanded', String(view.open)); if (view.open) ask(view, true); } }, CK.icon('right', 12), el('i', { class: `dot t-${p.type} a-${p.access || 'item'}` }), el('span', { text: p.label }), what);
    return el('div', { class: 'irow' }, head, p.doc && el('p', { class: 'idoc', text: p.doc }), list);
  }
  // wanted: somebody opened the list just now. Then a node that nothing needs is worked out too.
  const ask = (view, wanted) => { if (shown && (M.output(shown, view.port) || (wanted && ((S.result && S.result.nodes && S.result.nodes[shown]) || {}).idle))) H.send({ t: 'inspect', node: shown, port: view.port, limit: view.limit }); else view.list.replaceChildren(el('p', { class: 'dim', text: 'No result yet' })); };
  I.results = () => {
    if (!I.isOpen()) return;
    if (!shown) { if (!S.sel.size && box.dataset.for === '' && !box.contains(document.activeElement)) I.render(); return; }
    const st = M.state(shown), state = box.querySelector('.state');
    if (state) state.replaceChildren(...(st.text ? [el('p', { class: 'problem ' + st.kind, text: st.text })] : []));
    for (const k in viewers) {
      const v = viewers[k], text = M.describe(M.output(shown, k));
      v.what.textContent = text;
      if (v.open && H.idle()) ask(v);
    }
  };
  I.valuesOf = (msg) => {
    const v = viewers[msg.port];
    if (msg.node !== shown || !v) return;
    const nums = msg.items.map(Number), plot = msg.items.length > 2 && nums.every((x) => isFinite(x));
    v.list.replaceChildren(...[plot && plotOf(nums), el('ol', { start: 0 }, msg.items.map((t) => el('li', {}, el('span', { text: t })))),
      msg.total > msg.items.length && el('button', { type: 'button', class: 'link', text: `Show more (${CK.big(msg.total)} in all)`, onclick: () => { v.limit = Math.min(v.limit * 5, 5000); ask(v); } }), !msg.items.length && el('p', { class: 'dim', text: 'Nothing here' })].filter(Boolean));
  };
  function plotOf(nums) {
    const w = 240, h = 44, lo = Math.min(...nums), hi = Math.max(...nums), k = hi > lo ? (h - 8) / (hi - lo) : 0;
    const d = nums.map((v, i) => `${i ? 'L' : 'M'}${((i / (nums.length - 1)) * w).toFixed(1)} ${(h - 4 - (k ? (v - lo) * k : h / 2 - 4)).toFixed(1)}`).join('');
    return el('figure', { class: 'plot', 'aria-label': `Values from ${CK.num(lo)} to ${CK.num(hi)}` }, CK.svg('svg', { viewBox: `0 0 ${w} ${h}`, preserveAspectRatio: 'none' }, CK.svg('path', { d })), el('figcaption', {}, el('span', { text: 'lowest ' + CK.num(lo) }), el('span', { text: 'highest ' + CK.num(hi) })));
  }
  function forMany(ids) {
    const act = (label, run) => el('button', { type: 'button', class: 'wide-btn', text: label, onclick: run });
    const line = (axis, pick) => () => {
      const b = V.bounds(ids);
      ids.forEach((id) => { const n = S.nodes.get(id), v = V.nodes.get(id); n.pos[axis] = Math.round(pick(b, v)); });
      M.commit(); V.sync();
    };
    const spread = (axis) => () => {
      const size = (id) => V.nodes.get(id)[axis ? 'h' : 'w'], list = ids.slice().sort((a, b) => S.nodes.get(a).pos[axis] - S.nodes.get(b).pos[axis]), b = V.bounds(ids);
      const room = b[axis + 2] - b[axis] - list.reduce((t, id) => t + size(id), 0), gap = Math.max(12, room / (list.length - 1));
      let at = b[axis];
      list.forEach((id) => { S.nodes.get(id).pos[axis] = Math.round(at); at += size(id) + gap; });
      M.commit(); V.sync();
    };
    return [el('div', { class: 'ins-head' }, el('h2', { text: `${ids.length} nodes selected` })),
      ...(ids.some(V.folded) ? [] : [section('Arrange', el('div', { class: 'grid2' }, act('Align left', line(0, (b) => b[0])), act('Align right', line(0, (b, v) => b[2] - v.w)), act('Align top', line(1, (b) => b[1])), act('Even gaps down', spread(1)), act('Even gaps across', spread(0)), act('Tidy these', () => CK.C.tidy())))]),
      section('Do', el('div', { class: 'grid2' }, act('Group', () => CK.C.group()), act('Duplicate', () => CK.C.duplicate()), act('Copy', () => CK.C.copy()), act('Delete', () => CK.C.remove()))),
      section('Selected', el('ul', { class: 'plain' }, ids.slice(0, 30).map((id) => { const n = S.nodes.get(id), sp = M.spec(n); return el('li', {}, el('button', { type: 'button', class: 'link row', onclick: () => { V.select([id]); V.reveal(id); } }, CK.icon(sp ? sp.category : 'help', 14), M.title(n))); })))];
  }
  // Named sets of the controls: use one, save the present values, rename or remove.
  function savedList() {
    if (!M.canSave()) return el('p', { class: 'dim', text: 'Show a control in Entity Info first. Then you can save its values here and switch between them.' });
    const on = M.activeState(), after = () => { M.commit(); V.sync(); I.render(); };
    const row = (s) => el('li', { class: 'saved' + (s === on ? ' on' : '') },
      el('button', { type: 'button', class: 'link row', 'aria-pressed': String(s === on), onclick: () => { M.loadState(s); after(); } }, CK.icon(s === on ? 'check' : 'right', 14), el('span', { text: s.name })),
      CK.button('more', `More for ${s.name}`, (e) => CK.menu([
        { label: 'Save the present values here', icon: 'open', off: s === on, run: () => { M.saveState(s.name); after(); } },
        { label: 'Rename', icon: 'edit', run: () => rename(s) },
        { label: 'Remove', icon: 'close', danger: true, run: () => { M.removeState(s); after(); } }], (e && e.currentTarget) || document.activeElement)));
    const field = (value, label, act) => {
      const box = el('input', { type: 'text', value, maxlength: 60, 'aria-label': label, placeholder: 'Name, such as Tall' });
      const go = () => { if (act(box.value)) after(); else { CK.toast(box.value.trim() ? 'That name is already used' : 'Give these settings a name'); box.focus(); } };
      box.addEventListener('keydown', (e) => { e.stopPropagation(); if (e.key === 'Enter') go(); if (e.key === 'Escape') I.render(); });
      return [box, el('button', { type: 'button', class: 'second', onclick: go }, 'Save')];
    };
    const line = el('div', { class: 'save-line' }, field('', 'Name for the present values', (v) => M.saveState(v)));
    const rename = (s) => { line.replaceChildren(...field(s.name, 'New name', (v) => M.renameState(s, v))); line.firstChild.select(); };
    return el('div', {}, M.states().length > 0 && el('ul', { class: 'plain' }, M.states().map(row)), line);
  }
  I.saveNew = () => { const f = CK.$('#inspector .save-line input'); if (f) { f.scrollIntoView({ block: 'center' }); f.focus(); } };
  function forRecipe() {
    const r = S.result, bad = [...S.nodes.values()].filter((n) => !M.spec(n) || M.state(n.id).kind === 'err');
    const jump = (n, text) => el('li', {}, el('button', { type: 'button', class: 'link row', onclick: () => { V.select([n.id]); V.reveal(n.id); } }, CK.icon(M.spec(n) ? M.spec(n).category : 'help', 14), el('span', {}, M.title(n), text && el('small', { text }))));
    const pub = [...S.nodes.values()].filter((n) => n.publish || (M.inInfo(n) && M.ruleText(n))), only = (n) => M.ruleText(n) && `only when ${M.ruleText(n)}${M.hidden(n) ? ', not shown now' : ''}`;
    const chip = (m) => (m ? el('i', { class: 'chip' + (W.hex(m) ? '' : ' material'), style: W.hex(m) ? { background: m } : null }) : null);
    const controls = el('ul', { class: 'plain' }), list = () => controls.replaceChildren(...pub.map((n) => jump(n, only(n))));
    list();
    if (pub.some((n) => n.show_when)) follow.push(list);
    return [el('div', { class: 'ins-head' }, el('h2', { text: S.name })),
      W.text({ label: 'What this recipe makes', value: S.doc, lines: 3, placeholder: 'What this recipe makes', onInput: (v) => { S.doc = v.trim(); M.commit(); } }).el,
      bad.length > 0 && section('To fix', el('ul', { class: 'plain bad' }, bad.map((n) => jump(n, M.state(n.id).text || `Unknown node "${n.type}"`)))),
      section('Controls in Entity Info', pub.length ? controls : el('p', { class: 'dim', text: "None yet. Select a slider and switch on “Show in SketchUp's Entity Info”." })),
      section('Saved settings', savedList()),
      section('What it makes', r && r.parts && r.parts.length ? el('ul', { class: 'plain parts' }, r.parts.map((p) => el('li', {}, chip(p.material), el('span', { class: 'grow', text: p.name }), el('small', { text: [p.tag, CK.plural(p.pieces, 'piece')].filter(Boolean).join(', ') })))) : el('p', { class: 'dim', text: 'Nothing yet. Connect geometry to an Output node.' }))].filter(Boolean);
  }

  // ---- start screen ---------------------------------------------------------------------
  const start = (CK.start = {});
  start.show = () => {
    const box = CK.$('#start'), can = H.online !== false;
    document.body.classList.toggle('starting', !S.open);
    box.hidden = S.open;
    if (S.open) return;
    CK.closePop(true);
    const here = S.components.filter((c) => c.ref != null);
    box.replaceChildren(el('div', { class: 'start-in' },
      el('header', {}, CK.logo(44), el('div', {}, el('h1', { text: 'Cricket' }), el('p', { text: 'Draw with rules. Connect nodes, move a slider, and the model rebuilds itself.' }))),
      el('div', { class: 'start-do' }, el('button', { type: 'button', class: 'main', disabled: !can, onclick: () => H.send({ t: 'new' }) }, CK.icon('plus'), 'New recipe'), el('button', { type: 'button', class: 'second', disabled: !can, onclick: () => CK.C.import() }, CK.icon('open'), 'Open a file'),
        el('button', { type: 'button', class: 'second', disabled: !can, 'data-tip': 'A fence in ten minutes, with a picture for every step. Opens in your browser', onclick: () => H.send({ t: 'help', page: 'first_steps' }) }, CK.icon('help'), 'First steps'),
        el('button', { type: 'button', class: 'second', disabled: !can, text: 'Guided project', onclick: CK.guide }),
        el('button', { type: 'button', class: 'second', text: 'Recipe recovery', onclick: CK.recovery.open })),
      here.length > 0 && [el('h2', { text: 'In this model' }), el('div', { class: 'here' }, here.map((c) => el('button', { type: 'button', class: 'second', onclick: () => H.send({ t: 'open', ref: c.ref }) }, CK.icon('Solids'), el('span', { text: c.name || c.recipe }))))],
      S.examples.length > 0 && [el('h2', { text: 'Start from an example' }), CK.exampleGallery(can)],
      H.online === false && el('p', { class: 'problem err', text: 'Not connected to SketchUp. Trying again…' })));
  };

  // ---- help -------------------------------------------------------------------------------
  const KEYS = [
    ['Add', [['Double-click, Tab or type', 'Find a node'], ['2400', 'A slider with that value'], ['0..10', 'A slider with that range'], ['height = 900', 'A named slider'], ['x * 2 + 5', 'A formula'], ['"hello', 'Text'], ['// hello', 'A note']]],
    ['Connect', [['Click a dot or an input', 'Show what fits there'], ['Drag from a dot', 'New wire'], ['Drop on empty canvas', 'Find a node that fits'], ['Shift + drop', 'Add to the wires already there'], ['Drag a connected input', 'Move the wire'], ['Alt + click a wire', 'Remove it']]],
    ['Look around', [['Drag, or Space + drag', 'Pan'], ['Wheel', 'Zoom'], ['Home or Ctrl + 0', 'Fit everything'], ['Shift + Home', 'Fit the selection'], ['Ctrl + + / -', 'Zoom in or out'], ['F6', 'Next area']]],
    ['Edit', [['Shift + drag', 'Select an area'], ['Ctrl + A', 'Select all'], ['Ctrl + C, X, V', 'Copy, cut, paste'], ['Ctrl + D, or Alt + drag', 'Duplicate'], ['Ctrl + G', 'Group'], ['Ctrl + Shift + G', 'Ungroup'], ['Ctrl + K', 'Collapse or open groups'], ['F2', 'Rename'], ['Ctrl + M', 'Make one node from the selection'], ['Ctrl + E', 'Switch nodes off or on'], ['Ctrl + H', 'Hide or show the wires of nodes'], ['Ctrl + Shift + D', 'Draft on or off'], ['Delete', 'Remove'], ['Ctrl + Z / Y', 'Undo, redo'], ['Ctrl + L', 'Tidy up']]],
    ['By keyboard', [['Arrow keys', 'Go to the next node'], ['Alt + arrows', 'Move the selection'], ['Enter', 'Edit the first value'], ['Escape', 'Back to the canvas'], ['Ctrl + I', 'Details panel'], ['Ctrl + B', 'Node list']]],
    ['Values', [['Drag a number', 'Change it'], ['+ Shift / Alt', 'Faster, slower'], ['1200/3', 'Sums work in number fields'], ['Up, down', 'One step'], ['Hover a dot', 'See the values']]]
  ];
  // Pages on the internet; the host opens them in the browser.
  const GO = [['first_steps', 'First steps', 'A fence in ten minutes, with a picture for every step. Opens in your browser'], ['problem', 'Report a problem', 'A form on GitHub. Opens in your browser']];
  CK.help = () => {
    const wires = [['d0', 'One value'], ['d1', 'A list'], ['d2', 'A list of lists']].map(([d, t]) => el('li', {}, CK.svg('svg', { width: 64, height: 14 }, CK.svg('g', { class: `wire t-number ${d}` }, CK.svg('path', { class: 'a', d: 'M2 7H62' }), CK.svg('path', { class: 'b', d: 'M2 7H62' }))), t));
    const types = ['number', 'bool', 'text', 'color', 'point', 'vector', 'plane', 'curve', 'surface', 'mesh', 'field', 'transform', 'any'].map((t) => el('li', {}, el('i', { class: `dot t-${t}` }), M.word(t)));
    CK.pop(el('div', { class: 'help', role: 'dialog', 'aria-label': 'Help', tabindex: -1 },
      el('header', {}, el('h2', { text: 'Help' }), el('div', { class: 'help-go' }, GO.map(([page, text, tip]) => el('button', { type: 'button', class: 'second', 'data-tip': tip, onclick: () => H.send({ t: 'help', page }) }, text))), CK.button('close', 'Close', () => CK.closePop())),
      el('div', { class: 'help-in' }, KEYS.map(([t, rows]) => el('section', {}, el('h3', { text: t }), el('dl', {}, rows.map(([k, d]) => [el('dt', { text: k }), el('dd', { text: d })])))),
        el('section', { class: 'legend' }, el('h3', { text: 'Wires' }), el('ul', {}, wires)), el('section', { class: 'legend types' }, el('h3', { text: 'Colours' }), el('ul', {}, types)))), { x: 0, y: 0 });
    CK.$('.help').focus();
  };
})();
