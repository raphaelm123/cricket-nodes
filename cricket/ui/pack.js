/* The Fabrication pack window: the parts, how each is made, and one button that saves everything. */
(function () {
  'use strict';
  const $ = (id) => document.getElementById(id);
  let P = null, sheets = null, busy = false, timer = 0;

  const out = (m) => {
    if (window.sketchup && window.sketchup.cricket) window.sketchup.cricket(JSON.stringify(m));
    else if (location.protocol.startsWith('http')) fetch('/pack', { method: 'POST', body: JSON.stringify({ ...m, recipe: m.t === 'ready' ? new URLSearchParams(location.search).get('recipe') : null }) }).then((r) => r.json()).then((l) => l.forEach(window.CricketPack.receive));
    else setTimeout(() => out(m), 200);
  };
  function el(tag, props, ...kids) {
    const e = document.createElement(tag);
    for (const [k, v] of Object.entries(props || {})) if (k.startsWith('on')) e.addEventListener(k.slice(2), v); else if (v === true) e.setAttribute(k, ''); else if (v !== false && v != null) e.setAttribute(k, v);
    kids.flat().forEach((c) => c != null && c !== false && e.append(c));
    return e;
  }
  const many = (n, one) => `${n} ${one}${n === 1 ? '' : 's'}`;
  const num = (v) => String(Math.round(v * 10) / 10);

  const FILES = [
    ['cutting', 'Cutting files', 'DXF for a laser, router or plasma cutter. One file for each sheet, with true circles and flowing curves. For a router, each depth has its own layer.', 'sheet'],
    ['saw', 'Saw lists', 'Which lengths to saw from which bar. For tubes also the bending table and paper templates for the ends.', 'saw'],
    ['timber', 'Timber machine file', 'BTLx with every joint, for a joinery machine.', 'timber'],
    ['print', '3D print files', 'STL for each part, and one 3MF with all of them.', 'print'],
    ['step', 'STEP files', 'A solid of each part for CAD programs. Holes, balls, bends and turned shapes are truly round.', null],
    ['list', 'Parts list', 'Every part with its number, size and count. Opens in Excel.', null],
    ['stickers', 'Stickers', 'A label for every piece, with its number, size and a QR code. Print on A4 label paper.', null],
    ['pdf', 'Drawings as PDF', 'Views, and a page with dimensions for the parts.', 'drawings'],
    ['drawings', 'Drawings for LayOut', 'The same pages, to go on editing.', 'drawings']
  ];
  const used = (way) => way === 'timber' ? P.timbers > 0 : P.items.some((i) => i.way === way || (way === 'sheet' && i.way === 'router'));

  function picture(d) {
    const s = document.createElementNS('http://www.w3.org/2000/svg', 'svg'), p = document.createElementNS('http://www.w3.org/2000/svg', 'path');
    p.setAttribute('d', d);
    s.append(p);
    s.setAttribute('aria-hidden', 'true');
    requestAnimationFrame(() => { const b = p.getBBox(), m = Math.max(b.width, b.height) * 0.03; s.setAttribute('viewBox', `${b.x - m} ${b.y - m} ${b.width + 2 * m} ${b.height + 2 * m}`); });
    return s;
  }

  // Settings go to SketchUp a moment after the last keystroke.
  function change(o, now) {
    Object.assign(P.options, o);
    sheets = null;
    clearTimeout(timer);
    timer = setTimeout(() => { timer = 0; out({ t: 'options', options: o.ways ? o : P.options }); }, now ? 0 : 400);
  }
  function number(key, label) {
    return el('input', { type: 'number', id: 'o_' + key, value: P.options[key], min: 0, step: 'any', 'aria-label': label,
      oninput: (e) => { const v = parseFloat(e.target.value); if (isFinite(v)) change({ [key]: v }); }, onblur: (e) => { if (!isFinite(parseFloat(e.target.value))) e.target.value = P.options[key]; } });
  }
  const text = (key) => el('input', { type: 'text', id: 'o_' + key, value: P.options[key], oninput: (e) => change({ [key]: e.target.value }) });
  const field = (label, ...kids) => el('label', {}, label, el('span', { class: 'row' }, ...kids));

  function parts() {
    return el('table', {}, el('thead', {}, el('tr', {}, el('th', { colspan: 2 }, 'Part'), el('th', {}, 'Pieces'), el('th', {}, 'Size in mm'), el('th', {}, 'Made by'))),
      el('tbody', {}, P.items.map((i) => el('tr', { 'data-part': i.number },
        el('td', { class: 'pic' }, picture(i.picture)),
        el('td', {}, el('b', {}, `${i.number}  ${i.name}`), i.material && el('small', {}, i.material)),
        el('td', { class: 'num' }, String(i.count)),
        el('td', { class: 'num' }, i.round ? `${num(i.size[0])} long, Ø${num(i.size[1])}` : i.size.map(num).join(' × ')),
        el('td', {}, i.can.length > 1 ? el('select', { 'aria-label': `How to make ${i.name}`, onchange: (e) => { i.way = e.target.value; change({ ways: { [i.number]: i.way } }, true); } },
          i.can.map((w) => el('option', { value: w, selected: w === i.way }, P.ways[w]))) : P.ways[i.way])))));
  }

  function settings() {
    const g = [];
    if (used('sheet')) g.push(el('div', { class: 'sect set' }, field('Sheet size', number('width', 'Sheet width'), '×', number('height', 'Sheet height'), 'mm'), field('Space between parts', number('gap', 'Space between parts'), 'mm'),
      P.items.some((i) => i.way === 'sheet') && field('Width of the cut', number('kerf', 'Width of the cut'), 'mm', el('small', {}, '0 = the machine corrects for it')),
      P.items.some((i) => i.way === 'router') && field('Router bit', number('bit', 'Diameter of the router bit'), 'mm'), P.items.some((i) => i.way === 'router') && field('Drill holes up to', number('drill', 'Largest drill'), 'mm'),
      P.items.some((i) => i.way === 'router') && el('label', {}, el('span', { class: 'row' }, el('input', { type: 'checkbox', id: 'o_bones', checked: P.options.bones, onchange: (e) => change({ bones: e.target.checked }) }), 'Room for the bit in inside corners')),
      el('button', { class: 'link', id: 'fit', onclick: () => { $('fit').textContent = 'Laying out…'; setTimeout(() => out({ t: 'preview' }), 30); } }, 'Show the parts on the sheets')), el('div', { id: 'sheets' }));
    if (used('saw')) g.push(el('div', { class: 'sect set' }, field('Length of the bars you buy', number('stock', 'Length of the bars'), 'mm'), field('Width of the saw cut', number('saw', 'Width of the saw cut'), 'mm')));
    if (P.drawings && ['pdf', 'drawings'].some((k) => P.options.files.includes(k))) g.push(el('div', { class: 'sect set' },
      field('Paper', el('select', { id: 'o_paper', onchange: (e) => change({ paper: e.target.value }) }, P.papers.map((x) => el('option', { selected: x === P.options.paper }, x)))), field('Project', text('project')), field('Drawn by', text('author'))));
    return g;
  }

  function files() {
    return el('div', { class: 'files' }, FILES.map(([k, name, what, needs]) => {
      const can = needs === 'drawings' ? P.drawings : !needs || used(needs);
      return el('label', { class: can ? '' : 'off' }, el('input', { type: 'checkbox', id: 'f_' + k, checked: can && P.options.files.includes(k), disabled: !can,
        onchange: (e) => { change({ files: e.target.checked ? [...P.options.files, k] : P.options.files.filter((x) => x !== k) }, true); } }), el('span', {}, name),
      el('small', {}, can ? what : needs === 'drawings' ? 'This SketchUp has no LayOut tools.' : needs === 'timber' ? 'No timbers from the node Timber joints.' : `No part is set to “${P.ways[needs]}”.`));
    }));
  }

  // Only for files that hold the shapes themselves.
  function finer() {
    if (!['step', 'print'].some((k) => P.options.files.includes(k) && (k === 'step' || used('print')))) return '';
    return el('div', { class: 'files', style: 'margin-top:8px' }, el('label', {}, el('input', { type: 'checkbox', id: 'o_finer', checked: P.options.finer !== false, onchange: (e) => change({ finer: e.target.checked }) }), el('span', {}, 'Finer than the model'),
      el('small', {}, 'Works out round and curved shapes again in smaller steps, for 3D print and STEP. Your model stays light. Saving takes a little longer.')));
  }

  function watch() {
    if (!P.problems.length) return null;
    const by = new Map(P.items.map((i) => [i.number, i.name]));
    return el('div', { id: 'watch' }, el('b', {}, 'Look at this first'), el('ul', {}, P.problems.slice(0, 8).map(([n, s]) => el('li', {}, n ? `${n} ${by.get(n)}: ${s}.` : s)), P.problems.length > 8 && el('li', {}, `and ${P.problems.length - 8} more`)));
  }

  function draw() {
    const main = $('page'), top = main.scrollTop, on = document.activeElement && document.activeElement.id;
    const caret = on && document.activeElement.type === 'text' ? document.activeElement.selectionStart : null;
    const s = settings();
    main.replaceChildren(el('h1', {}, P.title), el('p', { class: 'sub' }, `${many(P.pieces, 'piece')}, ${many(P.items.length, 'different part')}. Check how each part is made, then save.`), ...[watch()].filter(Boolean),
      el('h2', {}, 'Parts'), parts(), ...(s.length ? [el('h2', {}, 'Settings'), ...s] : []), el('h2', {}, 'What goes in the folder'), files(), finer());
    main.scrollTop = top;
    if (on && $(on)) { $(on).focus({ preventScroll: true }); if (caret != null) $(on).setSelectionRange(caret, caret); }
    if (sheets) showSheets();
    $('foot').hidden = false;
    foot();
  }

  function foot(say, bad) {
    const n = P.options.files.filter((k) => !$('f_' + k) || !$('f_' + k).disabled).length;
    $('save').disabled = busy || !n;
    $('say').textContent = say || (n ? 'Makes one new folder. Your model does not change.' : 'Switch on at least one kind of file.');
    $('say').classList.toggle('bad', !!bad);
  }

  function showSheets() {
    if (!$('sheets')) return;
    $('fit').textContent = 'Show the parts on the sheets';
    $('sheets').replaceChildren(...sheets.sheets.map((s) => el('figure', {}, el('img', { alt: `Parts on ${s.name}`, src: 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(s.svg) }), el('figcaption', {}, s.name))), ...sheets.told.map((t) => el('p', { class: 'sub' }, t + '.')));
  }

  function saved(m) {
    $('page').replaceChildren(el('h1', {}, 'Your pack is saved'), el('p', { class: 'sub', style: 'user-select:text' }, m.folder), el('div', { id: 'done' },
      m.notes.length ? el('div', { id: 'watch' }, el('b', {}, 'Look at this first'), el('ul', {}, m.notes.map((n) => el('li', {}, n + '.')))) : null,
      el('h2', {}, many(m.files.length, 'file')), el('ul', {}, m.files.map((f) => el('li', {}, f))),
      el('button', { class: 'go', id: 'open', onclick: () => out({ t: 'open' }) }, 'Open the folder'), el('button', { class: 'link', id: 'back', onclick: () => out({ t: 'again' }) }, 'Back to the parts')));
    $('page').scrollTop = 0;
    $('foot').hidden = true;
    $('open').focus();
  }

  $('save').addEventListener('click', () => {
    if (busy) return;
    clearTimeout(timer);
    if (timer) out({ t: 'options', options: P.options });
    timer = 0;
    busy = true;
    foot('Choose a place for the new folder.');
    out({ t: 'save' });
  });

  $('as-nodes').addEventListener('click', () => {
    if (busy) return;
    clearTimeout(timer);
    if (timer) out({ t: 'options', options: P.options });
    timer = 0;
    out({ t: 'nodes' });
  });

  window.CricketPack = {
    receive(m) {
      if (m.t === 'pack') { if (timer) return; P = m; busy = false; draw(); }
      else if (m.t === 'preview') { sheets = m; showSheets(); }
      else if (m.t === 'busy') foot(m.text);
      else if (m.t === 'cancelled') { busy = false; foot(m.text); }
      else if (m.t === 'saved') { busy = false; saved(m); }
      else if (m.t === 'wrong') { busy = false; if (P) foot(m.text, true); }
      else if (m.t === 'stop') { $('foot').hidden = true; $('page').replaceChildren(el('h1', {}, 'No pack yet'), el('p', { class: 'sub' }, m.text), el('p', { style: 'margin-top:12px' }, el('button', { class: 'go', onclick: () => out({ t: 'again' }) }, 'Try again'))); }
    }
  };
  const dark = new URLSearchParams(location.search).get('theme') === 'dark' || matchMedia('(prefers-color-scheme: dark)').matches;
  if (dark) document.documentElement.dataset.theme = 'dark';
  out({ t: 'ready' });
})();
