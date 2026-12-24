/* The window for a node written in Ruby: its name, inputs, outputs and code. */
(function () {
  'use strict';
  const { S, M, H, el } = CK, X = CK.script = {};
  const TYPES = [['number', 'Number'], ['int', 'Whole number'], ['bool', 'Yes or no'], ['text', 'Text'], ['point', 'Point'], ['vector', 'Vector'], ['plane', 'Plane'], ['curve', 'Curve'], ['surface', 'Surface'], ['mesh', 'Mesh'], ['geometry', 'Geometry'], ['field', 'Field'], ['transform', 'Movement'], ['color', 'Colour'], ['any', 'Anything']];
  const WAYS = [['item', 'One at a time'], ['list', 'The whole list'], ['grid', 'List of lists'], ['tree', 'As it comes']];
  const START = { name: '', doc: '', inputs: [{ name: 'count', type: 'int', default: 12 }, { name: 'width', type: 'number', default: 1000 }], outputs: [{ name: 'points', type: 'point', access: 'list' }],
    code: "# count and width are the inputs. The last line is the result.\n(0...count).map { |i| pt(width * i / count, 200 * Math.sin(i), 0) }" };
  let open = null;

  const shelf = () => { const s = S.scripts || {}; return { mine: s.mine || [], examples: s.examples || [] }; };
  const chosen = (key) => { const [k, ...r] = key.split(':'), v = r.join(':'), s = shelf(); return k === 'mine' ? s.mine.find((x) => x.id === v) : k === 'example' ? s.examples.find((x) => x.name === v) : null; };

  // from: a script of the shelf to start with, instead of what the node has.
  X.open = (id, from, key) => {
    const n = S.nodes.get(id);
    if (!n) return;
    X.close();
    const b = M.script(n), d = JSON.parse(JSON.stringify(from || b || START)), st = M.state(id), foreign = from ? !!from.waits : !!b && /did not come from this canvas/.test(st.text || '');
    const box = el('div', { id: 'script', role: 'dialog', 'aria-modal': 'true', 'aria-label': 'Ruby script' });
    open = { id, box, was: null, foreign, back: document.activeElement };
    const f = (label, value, more) => { const i = el('input', Object.assign({ type: 'text', class: 'txt', 'aria-label': label, spellcheck: 'false', autocomplete: 'off' }, more)); i.value = value == null ? '' : typeof value === 'string' ? value : JSON.stringify(value); return i; };
    const pick = (label, list, value) => { const s = el('select', { 'aria-label': label }, list.map(([k, t]) => el('option', { value: k, text: t }))); s.value = value; return s; };
    const name = f('Name of the node', d.name, { placeholder: 'Name, such as Zigzag', maxlength: 60 }), doc = f('What it does', d.doc, { placeholder: 'What it does (shown in the node list)' });
    const code = el('textarea', { class: 'txt code', 'aria-label': 'Ruby code', spellcheck: 'false', wrap: 'off' });
    code.value = d.code;
    const table = (what, list) => {
      const body = el('div', { class: 'ports-edit' });
      const row = (p) => {
        const r = el('div', { class: 'prow' });
        r.port = { p, name: f(`Name of this ${what}`, p.name, { placeholder: 'name' }), type: pick(`Kind of ${what}`, TYPES, p.type || 'any'), way: pick('How lists arrive', WAYS, p.access || 'item'), start: what === 'input' ? f('Value when nothing is connected', p.default, { placeholder: 'needs a wire' }) : null };
        r.append(r.port.name, r.port.type, r.port.way, r.port.start || '', CK.button('close', `Remove this ${what}`, () => { r.remove(); }, { class: 'tiny' }));
        return r;
      };
      body.append(...list.map(row));
      return { el: el('section', {}, el('h3', {}, what === 'input' ? 'Inputs' : 'Outputs'), el('div', { class: 'prow head', 'aria-hidden': 'true' }, el('span', { text: 'Name in the code' }), el('span', { text: 'Kind' }), el('span', { text: 'Lists' }), el('span', { text: what === 'input' ? 'Starts as' : '' }), el('span')), body,
        el('button', { type: 'button', class: 'link', text: what === 'input' ? 'Add an input' : 'Add an output', onclick: () => { const r = row({ name: '', type: 'number' }); body.append(r); r.port.name.focus(); } })),
      read: () => [...body.children].map(({ port: q }) => { const kept = {}; ['doc', 'min', 'max', 'step'].forEach((k) => { if (q.p[k] != null) kept[k] = q.p[k]; }); const nm = q.name.value.trim(), out = Object.assign(kept, { name: nm, type: q.type.value, access: q.way.value });
        if (q.p.label && nm === q.p.name) out.label = q.p.label;
        if (q.start && q.start.value.trim() !== '') out.default = value(q.start.value.trim(), q.type.value);
        return out; }) };
    };
    const ins = table('input', d.inputs), outs = table('output', d.outputs), say = el('p', { class: 'say', role: 'status' });
    const read = () => ({ name: name.value.trim(), doc: doc.value.trim(), code: code.value, inputs: ins.read(), outputs: outs.read() });
    const save = () => {
      if (!name.value.trim()) { X.bad({ text: 'Give the node a name first' }); name.focus(); return; }
      open.sent = JSON.stringify(read());
      say.textContent = '';
      H.send({ t: 'script', graph: M.data(), node: id, script: read() });
    };
    const start = el('select', { 'aria-label': 'Start from a script' }), bin = CK.button('trash', 'Take this one out of My scripts', () => {
      const x = chosen(start.value);
      if (x && !open.bin) { open.bin = true; X.bad({ text: `Press the bin again to take '${x.name}' out of My scripts` }); } else if (x) { open.bin = false; H.send({ t: 'remove_node', type: x.id }); say.textContent = ''; }
    }, { class: 'tiny' });
    open.fill = () => {
      const s = shelf(), was = start.value || key || '', group = (label, list, k, by) => list.length && el('optgroup', { label }, list.map((x) => el('option', { value: k + ':' + x[by], text: x.name })));
      start.replaceChildren(el('option', { value: '', text: 'Start from a script...' }), ...[group('My scripts', s.mine, 'mine', 'id'), group('Examples', s.examples, 'example', 'name')].filter(Boolean));
      start.value = was;
      if (start.selectedIndex < 0) start.value = '';
      bin.hidden = !start.value.startsWith('mine:');
    };
    open.fill();
    start.addEventListener('change', () => {
      const k = start.value, x = chosen(k);
      if (x && open.changed() && open.over !== k) { open.over = k; start.value = key || ''; X.bad({ text: `Your changes are not saved. Choose '${x.name}' again to leave them` }); return; }
      if (x) { X.open(id, x, k); open.box.querySelector('select').focus(); }
    });
    const keep = () => {
      if (!name.value.trim()) { X.bad({ text: 'Give the script a name first' }); name.focus(); return; }
      const now = JSON.stringify(read());
      say.textContent = '';
      H.send({ t: 'save_script', script: read(), replace: open.asked === now });
      open.asked = null;
      open.keeping = now;
    };
    open.say = say;
    open.changed = () => JSON.stringify(read()) !== open.was;
    open.read = read;
    code.addEventListener('keydown', (e) => {
      if (e.key !== 'Tab' || e.ctrlKey || e.altKey) return;
      if (open.leave) { open.leave = false; return; } // Escape, then Tab leaves the box
      e.preventDefault();
      document.execCommand('insertText', false, '  ');
    });
    box.addEventListener('keydown', (e) => {
      e.stopPropagation();
      if (e.key === 'Enter' && e.ctrlKey) { e.preventDefault(); save(); }
      else if (e.key === 'Escape') { e.preventDefault(); if (document.activeElement === code) { open.leave = true; box.querySelector('.save').focus(); } else leave(); }
    });
    box.append(el('div', { class: 'desk' },
      foreign && el('div', { class: 'foreign', role: 'alert' }, el('b', { text: 'Read this script before you allow it' }), el('p', { text: 'It came with a recipe, or Claude wrote it. To leave it off, close this window. It will not run.' })),
      el('div', { class: 'names' }, name, doc, el('div', { class: 'start' }, start, bin)),
      el('div', { class: 'cols' }, el('div', { class: 'side' }, ins.el, outs.el, help()), code),
      foreign && el('div', { class: 'foreign', id: 'script-risk' }, el('b', { text: 'An allowed script can do anything on this computer that you can,' }), ' such as read and delete your files and use the internet. Allow only what you understand or trust.'),
      el('footer', {}, say, el('button', { type: 'button', class: 'second', text: 'Close', onclick: leave }), el('button', { type: 'button', class: 'second keep', 'aria-describedby': foreign ? 'script-risk' : null, text: foreign ? 'Allow and save in My scripts' : 'Save in My scripts', 'data-tip': 'For other recipes. Save as many as you like', onclick: keep }), el('button', { type: 'button', class: 'main save', 'aria-describedby': foreign ? 'script-risk' : null, text: foreign ? 'Allow and run' : 'Save and run', 'data-tip': 'Ctrl+Enter', onclick: save }))));
    document.body.append(box);
    open.was = JSON.stringify(read());
    (foreign ? box.querySelector('.foreign') : name.value ? code : name).focus();
  };
  const value = (t, type) => { if (type === 'text' || type === 'color') return t; try { return JSON.parse(t); } catch { return t; } };
  const help = () => el('details', { class: 'howto' }, el('summary', { text: 'What you can use' }), el('ul', {}, [
    ['pt(x, y, z)', 'a point, in mm'], ['polyline([a, b, c], closed: true)', 'lines through points'], ["node('box', width: 100)", 'any node of Cricket'], ['V3, Curve, Mesh, Frame, Xform', 'the shapes themselves'], ["warn('Too thin')", 'a message on the node'],
    ['{ top: a, side: b }', 'as last line, when there are more outputs']].map(([a, b]) => el('li', {}, el('code', { text: a }), ' ' + b))));

  function leave() {
    if (!open) return;
    if (JSON.stringify(open.read()) !== open.was && !open.sure) { open.sure = true; X.bad({ text: 'Your changes are not saved. Press Close again to leave them' }); return; }
    X.close();
  }
  X.close = () => { if (!open) return; const o = open; open = null; o.box.remove(); if (o.back && document.contains(o.back)) o.back.focus({ preventScroll: true }); };
  X.done = () => X.close();
  X.bad = (m) => {
    if (!open) return CK.toast(m.text, 'error');
    open.say.textContent = m.text;
    open.say.classList.remove('good');
    const line = /^Line (\d+)/.exec(m.text), code = open.box.querySelector('.code');
    if (line) { const at = code.value.split('\n'), from = at.slice(0, line[1] - 1).join('\n').length + (line[1] > 1 ? 1 : 0); code.focus(); code.setSelectionRange(from, from + (at[line[1] - 1] || '').length); }
  };
  X.ask = (m) => { if (open) open.asked = open.keeping; X.bad(m); };
  X.kept = (m) => { if (!open) return; open.was = open.keeping; const s = open.box.querySelector('.start select'); s.value = 'mine:' + m.type; open.fill(); open.say.textContent = m.text; open.say.classList.add('good'); };
  X.shelf = () => { if (open) open.fill(); };
  X.isOpen = () => !!open;
})();
