// Starter project, example gallery and optional editor-local recovery.
(function () {
  'use strict';
  const CK = window.CK;
  const { el, svg, S, H, M } = CK;
  const button = (text, onclick, style = 'second') => el('button', { type: 'button', text, onclick, class: style });
  const para = text => el('p', { text });
  function dialog(title) {
    CK.closePop();
    const d = el('dialog', { class: 'welcome', 'aria-label': title,
      onkeydown: e => e.stopPropagation(), onclose: () => d.remove() });
    d.append(el('header', {}, el('h2', { text: title }), button('Close', () => d.close())));
    document.body.append(d);
    d.showModal();
    return d;
  }

  // Draw only the connections, in dependency columns. No geometry needs evaluating.
  function diagram(rows) {
    if (rows.length > 1000) return null; // Custom examples can exceed the browser's recursion depth.
    const cols = [], depth = [], seen = new Set();
    function visit(i) {
      if (depth[i] != null) return depth[i];
      if (!rows[i] || seen.has(i)) return 0;
      seen.add(i);
      let level = 0;
      for (const j of rows[i][1]) level = Math.max(level, visit(j) + 1);
      seen.delete(i);
      (cols[level] ||= []).push(i);
      return depth[i] = level;
    }
    rows.forEach((_, i) => visit(i));
    const canvas = el('canvas', { width: 392, height: 140, 'aria-hidden': 'true' });
    const ctx = canvas.getContext('2d');
    if (!ctx) return null;
    ctx.scale(0.7, 0.7);
    const dx = 512 / Math.max(1, cols.length - 1);
    const points = [];
    cols.forEach((ids, col) => {
      const dy = Math.min(42, 178 / ids.length);
      ids.forEach((id, j) => { points[id] = [cols.length === 1 ? 280 : 24 + col * dx, 100 + (j - (ids.length - 1) / 2) * dy]; });
    });
    ctx.strokeStyle = rows.length > 100 ? '#71958966' : '#719589bb';
    ctx.lineWidth = rows.length > 100 ? 1 : 2;
    ctx.beginPath();
    rows.forEach(([, links], i) => {
      const [x,y] = points[i];
      for (const j of links) {
        if (!points[j]) continue;
        const [u,v] = points[j], mid = (x + u) / 2;
        ctx.moveTo(u,v);
        ctx.bezierCurveTo(mid,v,mid,y,x,y);
      }
    });
    ctx.stroke();
    rows.forEach(([type], i) => {
      const [x,y] = points[i], w = Math.min(27, dx * 0.62), h = Math.min(16, 125 / cols[depth[i]].length);
      ctx.fillStyle = type === 'output' ? '#b45624' : S.specs.get(type)?.category === 'Controls' ? '#236baf' : '#287052';
      ctx.fillRect(x-w/2,y-h/2,w,h);
    });
    return canvas;
  }

  CK.exampleGallery = (enabled, close) => {
    const search = el('input', { type: 'search', placeholder: 'Search examples or node names', 'aria-label': 'Search examples' });
    const size = el('select', { 'aria-label': 'Filter by node count' },
      ['All sizes', 'Up to 30 nodes', '31–80 nodes', 'Over 80 nodes'].map(text => el('option', { text })));
    const count = el('span', { class: 'dim', 'aria-live': 'polite' });
    const cards = el('div', { class: 'cards' });
    const entries = S.examples.map(e => {
      const rows = e.preview || [];
      const names = [...new Set(rows.map(r => r[0]))].map(id => S.specs.get(id)?.name || id);
      const text = [e.name, e.doc, ...names, ...rows.map(r => r[0])].join(' ').toLowerCase();
      const card = el('button', { type: 'button', class: 'card', disabled: !enabled, onclick: () => {
        if (close) close();
        H.send({ t: 'example', id: e.id });
      } }, e.image ? el('img', { src: e.image, alt: '', loading: 'lazy' }) : rows.length ? diagram(rows) : null,
      el('b', { text: e.name }), rows.length ? el('small', { text: rows.length + ' nodes' }) : null, para(e.doc || ''));
      cards.append(card);
      return { card, text, group: rows.length <= 30 ? 1 : rows.length <= 80 ? 2 : 3 };
    });
    function filter() {
      const terms = search.value.toLowerCase().trim().split(/\s+/);
      let visible = 0;
      for (const e of entries) {
        e.card.hidden = !!(size.selectedIndex && e.group !== size.selectedIndex) || !terms.every(w => e.text.includes(w));
        if (!e.card.hidden) visible++;
      }
      count.textContent = visible ? visible + ' of ' + entries.length : 'No matches';
    }
    search.oninput = size.onchange = filter;
    if (!entries.length) cards.append(para('No examples installed.'));
    filter();
    return el('div', { class: 'gallery' }, el('div', { class: 'gallery-tools' }, search, size, count), cards);
  };
  CK.browseExamples = () => {
    const d = dialog('Examples');
    d.classList.add('gallery-dialog');
    d.append(CK.exampleGallery(H.online !== false, () => d.close()));
    d.querySelector('input').focus();
  };

  function panelGraph(height) {
    return { cricket: 1, name: 'My first panel', nodes: [
      { id: 'outline', type: 'rectangle', inputs: { width: 600, height: 400 } },
      { id: 'thickness', type: 'slider', label: 'Thickness', publish: true, inputs: { value: height, min: 6, max: 80, step: 1, unit: 'mm' } },
      { id: 'panel', type: 'extrude', inputs: { curve: { from: 'outline.curve' }, height: { from: 'thickness.value' } } },
      { id: 'result', type: 'output', inputs: { geometry: { from: 'panel.mesh' }, name: 'Panel' } }
    ] };
  }
  CK.guide = () => {
    const d = dialog('Build your first panel');
    const steps = [
      ['Draw a rectangle', 'Rectangle creates a flat outline, 600 mm wide and 400 mm deep.'],
      ['Give it thickness', 'Connect the Rectangle curve to Extrude. A closed outline becomes a solid when you give it height.'],
      ['Adjust the slider', 'Connect the Thickness slider to Height on Extrude. Drag it to choose a thickness for your panel.'],
      ['Send it to SketchUp', 'Output receives the mesh from Extrude. Create a new recipe with these four nodes, then try changing Thickness on the canvas.']
    ];
    let step = 0;
    const label = el('strong'), title = el('h3'), note = para('');
    const picture = svg('svg', { viewBox: '0 0 400 205', class: 'panel-demo', role: 'img', 'aria-label': 'Panel preview' });
    const value = el('output'), slider = el('input', { type: 'range', min: 6, max: 80, value: 18, 'aria-label': 'Thickness in millimetres' });
    const control = el('label', { class: 'thickness' }, 'Thickness', slider, value);
    const back = button('Back', () => { step--; draw(); });
    const next = button('Next', () => {
      if (step < steps.length - 1) { step++; draw(); return; }
      d.close();
      H.send({ t: 'create_copy', graph: panelGraph(+slider.value) });
    }, 'main');
    function draw() {
      label.textContent = 'Step ' + (step + 1) + ' of 4';
      title.textContent = steps[step][0];
      note.textContent = steps[step][1];
      control.hidden = step < 2;
      back.disabled = step === 0;
      next.textContent = step === 3 ? 'Create recipe' : 'Next';
      value.textContent = slider.value + ' mm';
      const h = step ? +slider.value * 0.58 : 0;
      const face = (points, fill) => svg('polygon', { points, fill, stroke: '#225a43', 'stroke-width': 1.5, 'stroke-linejoin': 'round' });
      picture.replaceChildren(face('43,82 170,26 357,94 230,150', step ? '#b7dec3' : 'none'));
      if (step) picture.append(
        face('43,82 230,150 230,' + (150+h) + ' 43,' + (82+h), '#579576'),
        face('230,150 357,94 357,' + (94+h) + ' 230,' + (150+h), '#347658'));
      picture.setAttribute('aria-label', '600 by 400 mm ' + (step ? 'panel, ' + value.textContent + ' thick' : 'outline'));
    }
    slider.oninput = draw;
    d.append(label, title, picture, control, note, el('footer', {}, back, next));
    draw();
    next.focus();
  };

  // Off by default. Keep a single atomic record so a failed write preserves the last good copies.
  const key = 'cricket.localRecovery.v1';
  let timer = 0, session = null, warned = false;
  function read() {
    const raw = localStorage.getItem(key);
    if (raw === null) return null;
    const copies = JSON.parse(raw);
    if (!Array.isArray(copies) || !copies.every(c => c && Array.isArray(c.graph?.nodes))) throw Error('Invalid recovery data');
    return copies;
  }
  function issue() {
    if (!warned) CK.toast('Recovery could not save this recipe. Save a file from the menu.', 'error');
    warned = true;
  }
  function flush() {
    if (!timer) return;
    clearTimeout(timer);
    timer = 0;
    if (!S.open || !S.nodes.size) return;
    try {
      const copies = read();
      if (!copies) return;
      if (!session) session = Date.now() + '-' + Math.random().toString(36).slice(2);
      const entry = { session, at: Date.now(), graph: M.data() };
      const next = [entry, ...copies.filter(c => c.session !== session)].slice(0, 3);
      localStorage.setItem(key, JSON.stringify(next));
      warned = false;
    } catch { issue(); }
  }
  let enabled = false;
  try { enabled = localStorage.getItem(key) !== null; } catch { /* blocked storage */ }
  function schedule() {
    if (enabled && S.open && !timer) timer = setTimeout(flush, 1500);
  }
  function open() {
    flush();
    const d = dialog('Recipe recovery');
    const body = el('div', { class: 'copies' });
    d.append(para('When enabled, Cricket saves edited recipes on this device after about 1.5 seconds. It keeps up to three recent editing sessions. Copies include inputs, scripts and file references. They do not include the SketchUp model.'),
      para('Anyone using this browser profile may see these copies. Clearing browser data removes them. Save important work as a file.'), body);
    function render() {
      body.replaceChildren();
      try {
        const copies = read();
        enabled = copies !== null;
        if (!enabled) {
          body.append(button('Enable local recovery', () => {
            try {
              localStorage.setItem(key, '[]');
              enabled = true;
              schedule();
              flush();
              render();
            } catch { body.replaceChildren(para('Storage is unavailable. Use Save as a file instead.')); }
          }, 'main'));
          return;
        }
        body.append(para(warned ? 'The last save failed. Export your work to a file.' : 'Local recovery is on.'));
        if (!copies.length) body.append(para('No copies yet. Edit a recipe to save your first copy.'));
        for (const c of copies) {
          const restore = button('Open a copy', () => {
            d.close();
            H.send({ t: 'create_copy', graph: { ...c.graph, name: (c.graph.name || 'Recipe') + ' (recovered)' } });
          });
          restore.disabled = H.online === false;
          body.append(el('div', { class: 'copy-row' }, el('div', {}, el('strong', { text: c.graph.name || 'Recipe' }),
            para(c.graph.nodes.length + ' nodes · ' + new Date(c.at).toLocaleString())), restore));
        }
      } catch {
        body.append(para('Cannot read local copies. Storage may be blocked or the saved data may be damaged.'));
      }
      const clear = button('Turn off and delete copies', () => {
        clear.replaceWith(button('Confirm deletion of all local recovery copies', () => {
          try {
            localStorage.removeItem(key);
            enabled = warned = false;
            clearTimeout(timer);
            timer = 0;
            session = null;
            render();
          } catch { body.append(para('Could not delete the copies. Check your storage permissions.')); }
        }));
      });
      body.append(clear);
    }
    render();
  }
  CK.recovery = { schedule, open, switchRecipe(newSession) { flush(); if (newSession) session = null; } };
  window.addEventListener('pagehide', flush);
  document.addEventListener('visibilitychange', () => { if (document.hidden) flush(); });
  window.addEventListener('storage', e => {
    if (e.key === key || e.key === null) enabled = e.key === key && e.newValue !== null;
  });
})();
