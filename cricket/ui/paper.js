/* The page of a Drawing sheet: small on its node, and large to drag the views around. */
(function () {
  'use strict';
  const { S, M, V, H, el } = CK, X = CK.paper = {};
  const pages = new Map(); // node id => { page, names, svg, text }
  let big = null, asked = 0;

  const of = (id) => { if (!pages.has(id)) pages.set(id, { page: 0, names: [], svg: null, text: 'Making the page…' }); return pages.get(id); };
  const ask = (id) => { const p = of(id); p.waits = (p.waits || 0) + 1; H.send({ t: 'page', node: id, page: p.page }); };

  // A new result: the pages are old. Asked for a moment later, so dragging a slider stays quick.
  X.stale = () => { clearTimeout(asked); asked = setTimeout(() => { if (!H.idle()) return X.stale(); for (const n of S.nodes.values()) {
    if (n.type !== 'drawing_set') continue;
    const later = ((S.result && S.result.nodes && S.result.nodes[n.id]) || {}).later;
    if (later === 'gate') { Object.assign(of(n.id), { svg: null, text: 'Waiting for a Data gate that is off' }); fill(n.id); if (big && big.id === n.id) enlarge(); }
    else if (later === 'click') { Object.assign(of(n.id), { svg: null, text: 'Made once the parts list is worked out' }); fill(n.id); if (big && big.id === n.id) enlarge(); } // never an old page
    else if (!later) ask(n.id);
  } }, 150); };
  X.show = (m) => {
    const p = of(m.node);
    p.waits = Math.max(0, (p.waits || 0) - 1);
    if (p.waits && p.names.length && (m.page || 0) !== p.page) return; // turned meanwhile: the right page is on its way
    Object.assign(p, { names: m.names || [], page: m.page || 0, svg: m.svg || null, text: m.text || '' });
    fill(m.node);
    if (big && big.id === m.node) enlarge();
  };

  // Only drawings of our own come in, but they are read as a picture, never as a page.
  function picture(p, alt) {
    if (!p.svg) return el('p', { class: 'dim', text: p.text || 'No page yet' });
    const s = document.importNode(new DOMParser().parseFromString(p.svg, 'image/svg+xml').documentElement, true);
    s.setAttribute('role', 'img');
    s.setAttribute('aria-label', alt);
    return s;
  }
  const turn = (id, by) => { const p = of(id); p.page = (p.page + by + p.names.length) % Math.max(1, p.names.length); ask(id); };
  const pager = (id) => { const p = of(id), off = p.names.length < 2; return el('div', { class: 'pager' },
    el('button', { type: 'button', class: 'btn', 'aria-label': 'Previous page', disabled: off, onclick: () => turn(id, -1) }, '‹'),
    el('span', { text: p.names.length ? `${p.names[p.page]} (${p.page + 1} of ${p.names.length})` : '' }),
    el('button', { type: 'button', class: 'btn', 'aria-label': 'Next page', disabled: off, onclick: () => turn(id, 1) }, '›')); };

  X.body = (id) => { const b = el('div', { class: 'body paper' }); requestAnimationFrame(() => { fill(id, b); if (!of(id).svg && S.result) X.stale(); }); return b; };
  function fill(id, box) {
    box = box || document.querySelector(`.node[data-id="${id}"] .paper`);
    if (!box) return;
    const p = of(id), old = box.querySelector('.sheet'), says = `Page ${p.names[p.page] || ''}`;
    if (old) { // the buttons stay the same ones, or a click that is halfway gets lost
      const now = pager(id), had = box.querySelector('.pager');
      old.replaceChildren(picture(p, says));
      had.querySelector('span').textContent = now.querySelector('span').textContent;
      had.querySelectorAll('button').forEach((b) => { b.disabled = p.names.length < 2; });
      return;
    }
    box.replaceChildren(el('button', { type: 'button', class: 'sheet', 'aria-label': 'Enlarge the page', 'data-tip': 'Enlarge, to look closer and drag the views', onclick: () => X.open(id) }, picture(p, says)), pager(id),
      el('button', { type: 'button', class: 'wide-btn pick', text: 'Save as LayOut or PDF', onclick: () => CK.C.saveSheets(id) }));
  }

  // ---- large -----------------------------------------------------------------
  X.open = (id) => {
    X.close();
    const box = el('div', { id: 'paper', role: 'dialog', 'aria-modal': 'true', 'aria-label': 'The page', tabindex: -1 });
    big = { id, box, back: document.activeElement };
    box.addEventListener('keydown', key);
    box.addEventListener('pointerdown', (e) => { if (e.target === box) X.close(); });
    document.body.append(box);
    enlarge();
    box.focus();
    if (!of(id).svg) ask(id);
  };
  X.close = () => { if (!big) return; const b = big; big = null; b.box.remove(); if (b.back && document.contains(b.back)) b.back.focus({ preventScroll: true }); };
  X.isOpen = () => !!big;

  function enlarge() {
    const { id, box } = big, n = S.nodes.get(id);
    if (!n) return X.close();
    const p = of(id), on = document.activeElement && document.activeElement.dataset ? document.activeElement.dataset.key : null, pic = picture(p, `Page ${p.names[p.page] || ''}`);
    const moves = n.inputs.moves || {}, mine = (k) => k.startsWith(p.names[p.page] + '/');
    box.replaceChildren(el('div', { class: 'desk' }, el('header', {}, pager(id), el('p', { class: 'dim', text: p.svg ? 'Drag a view to move it, or select it and use the arrow keys.' : '' }),
      el('button', { type: 'button', class: 'second back', disabled: !Object.keys(moves).some(mine), text: 'Put back', 'data-tip': 'Every view of this page goes back to its own place', onclick: () => {
        const now = S.nodes.get(id);
        if (!now) return;
        const left = Object.fromEntries(Object.entries(now.inputs.moves || {}).filter(([k]) => !mine(k)));
        V.edit(id, 'moves', Object.keys(left).length ? left : undefined, true);
      } }),
      el('button', { type: 'button', class: 'second', text: 'Close', onclick: X.close })), pic));
    if (!p.svg) return;
    pic.querySelectorAll('g[data-key]').forEach((g) => {
      const b = g.getBBox(), hit = CK.svg('rect', { class: 'hit', x: b.x - 1, y: b.y - 1, width: b.width + 2, height: b.height + 2 });
      g.prepend(hit);
      g.setAttribute('tabindex', '0');
      g.setAttribute('role', 'button');
      g.setAttribute('aria-label', `${g.dataset.key.split('/')[1]}, move with the arrow keys`);
      g.addEventListener('pointerdown', (e) => drag(e, pic, g));
      if (g.dataset.key === on) g.focus({ preventScroll: true });
    });
  }

  function move(key, dx, dy) {
    const n = S.nodes.get(big.id), all = Object.assign({}, n.inputs.moves), was = all[key] || [0, 0], v = [was[0] + dx, was[1] + dy].map((x) => Math.round(x * 2) / 2);
    if (v[0] || v[1]) all[key] = v; else delete all[key];
    V.edit(big.id, 'moves', Object.keys(all).length ? all : undefined, true);
    const back = big && big.box.querySelector('button.back'); // before the new page is there
    if (back) back.disabled = !Object.keys(all).some((k) => k.split('/')[0] === key.split('/')[0]);
  }
  function drag(e, pic, g) {
    if (e.button) return;
    e.preventDefault();
    g.focus({ preventScroll: true });
    const k = pic.viewBox.baseVal.width / pic.getBoundingClientRect().width, x = e.clientX, y = e.clientY;
    let d = [0, 0];
    g.setPointerCapture(e.pointerId);
    g.classList.add('held');
    const go = (m) => { d = [(m.clientX - x) * k, (m.clientY - y) * k]; g.setAttribute('transform', `translate(${d[0]} ${d[1]})`); };
    const end = (m) => {
      g.removeEventListener('pointermove', go); g.removeEventListener('pointerup', end); g.removeEventListener('pointercancel', end);
      g.classList.remove('held');
      if (m.type === 'pointercancel') g.removeAttribute('transform');
      else if (Math.hypot(...d) > 0.3) move(g.dataset.key, ...d);
    };
    g.addEventListener('pointermove', go); g.addEventListener('pointerup', end); g.addEventListener('pointercancel', end);
  }
  function key(e) {
    e.stopPropagation(); // the canvas behind it has keys of its own
    if (e.key === 'Escape') { e.preventDefault(); X.close(); return; }
    if (e.key === 'PageDown' || e.key === 'PageUp') { e.preventDefault(); turn(big.id, e.key === 'PageUp' ? -1 : 1); return; }
    if (e.key === 'Tab') {
      const all = [...big.box.querySelectorAll('button:not(:disabled), g[data-key]')], i = all.indexOf(document.activeElement);
      e.preventDefault();
      if (all.length) all[(i + (e.shiftKey ? -1 : 1) + all.length) % all.length].focus();
      return;
    }
    const by = { ArrowLeft: [-1, 0], ArrowRight: [1, 0], ArrowUp: [0, -1], ArrowDown: [0, 1] }[e.key], g = document.activeElement;
    if (by && g && g.dataset && g.dataset.key) { e.preventDefault(); const s = e.shiftKey ? 10 : 1; move(g.dataset.key, by[0] * s, by[1] * s); }
  }
})();
