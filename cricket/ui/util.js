/* Cricket canvas: small helpers, icons, popovers. No dependencies. */
(function () {
  'use strict';
  const CK = (window.CK = {});

  // ---- DOM ------------------------------------------------------------
  function fill(node, props, kids) {
    for (const k in props || {}) {
      const v = props[k];
      if (v == null || v === false) continue;
      if (k === 'class') node.setAttribute('class', v);
      else if (k === 'html') node.innerHTML = v;
      else if (k === 'text') node.textContent = v;
      else if (k === 'style' && typeof v === 'object') for (const s in v) { if (s.startsWith('--')) node.style.setProperty(s, v[s]); else node.style[s] = v[s]; }
      else if (k === 'data') for (const d in v) node.dataset[d] = v[d];
      else if (k.startsWith('on')) node.addEventListener(k.slice(2), v);
      else node.setAttribute(k, v === true ? '' : v);
    }
    for (const c of kids.flat(3)) if (c != null && c !== false) node.append(c);
    return node;
  }
  CK.el = (tag, props, ...kids) => fill(document.createElement(tag), props, kids);
  CK.svg = (tag, props, ...kids) => fill(document.createElementNS('http://www.w3.org/2000/svg', tag), props, kids);
  CK.$ = (sel, root) => (root || document).querySelector(sel);
  CK.clamp = (v, a, b) => Math.max(a, Math.min(b, v));
  CK.isField = (t) => !!t && (t.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(t.tagName));
  CK.reduced = () => matchMedia('(prefers-reduced-motion: reduce)').matches;
  CK.store = {
    get(k, d) { try { const v = localStorage.getItem('cricket.' + k); return v == null ? d : JSON.parse(v); } catch (e) { return d; } },
    set(k, v) { try { localStorage.setItem('cricket.' + k, JSON.stringify(v)); } catch (e) { /* private mode */ } }
  };
  const gauge = document.createElement('canvas').getContext('2d');
  const widths = new Map();
  CK.textW = (s, font) => {
    const k = font + '|' + s;
    if (!widths.has(k)) { gauge.font = font; widths.set(k, gauge.measureText(s).width); }
    return widths.get(k);
  };

  // ---- numbers and words ------------------------------------------------
  CK.num = (v) => {
    if (typeof v !== 'number' || !isFinite(v)) return v == null ? '' : String(v);
    return String(Math.abs(v) >= 1e6 ? Math.round(v) : +v.toFixed(4));
  };
  CK.big = (n) => Math.round(n).toLocaleString('en-GB');
  CK.decimals = (v) => { const s = String(v); const e = s.match(/e-(\d+)$/); return e ? +e[1] : (s.split('.')[1] || '').length; };
  CK.round = (v, step) => +v.toFixed(Math.min(8, Math.max(CK.decimals(step), 0)));
  CK.plural = (n, one, many) => `${CK.big(n)} ${n === 1 ? one : many || one + 's'}`;
  CK.ms = (n) => (n >= 1000 ? (n / 1000).toFixed(1) + ' s' : (n >= 10 ? Math.round(n) : +(+n).toFixed(1)) + ' ms');

  // Sums typed in a number field: 1200/3, 2*(40+5). 1,5 is one and a half; 1,500 is fifteen hundred. Returns null when it is not a sum.
  CK.sum = (text) => {
    const s = String(text).replace(/\s+/g, '').replace(/^([^,]*\d),(\d{1,2}|\d{4,})(?=\D|$)(?!.*,)/, '$1.$2').replace(/,(?=\d{3}(\D|$))/g, '').replace(/(mm|deg|°|%)$/i, '');
    if (!s || !/^[-+*/^%().\de]+$/i.test(s)) return null;
    let i = 0;
    const atom = () => {
      if (s[i] === '(') { i++; const v = add(); if (s[i] !== ')') throw 0; i++; return v; }
      const m = /^(\d+\.?\d*|\.\d+)(e[-+]?\d+)?/i.exec(s.slice(i));
      if (!m) throw 0;
      i += m[0].length;
      return +m[0];
    };
    const pow = () => { const a = atom(); if (s[i] === '^') { i++; return a ** un(); } return a; };
    const un = () => { if (s[i] === '-') { i++; return -un(); } if (s[i] === '+') { i++; return un(); } return pow(); };
    const mul = () => { let a = un(); while ('*/%'.includes(s[i] || ' ')) { const o = s[i++], b = un(); a = o === '*' ? a * b : o === '/' ? a / b : a % b; } return a; };
    const add = () => { let a = mul(); while ('+-'.includes(s[i] || ' ')) { const o = s[i++], b = mul(); a = o === '+' ? a + b : a - b; } return a; };
    try { const v = add(); return i === s.length && isFinite(v) ? v : null; } catch (e) { return null; }
  };

  // ---- icons --------------------------------------------------------------
  const P = {
    Controls: '<path d="M1.5 5h5M10.5 5h4M1.5 11h2M7.5 11h7"/><circle cx="8.5" cy="5" r="2"/><circle cx="5.5" cy="11" r="2"/>',
    Maths: '<path d="M2 4.8h5M4.5 2.3v5M9.3 4.8h4.5M9.5 9.2l4 4M13.5 9.2l-4 4M2 11.2h5"/>',
    Lists: '<path d="M6 3.5h8M6 8h8M6 12.5h8"/><path d="M2 3.5h1M2 8h1M2 12.5h1" stroke-width="2"/>',
    Vectors: '<path d="M2.5 13.5l10-10M7 3h6v6"/>',
    Measure: '<path d="M1.500 10.800L10.800 1.500l3.700 3.700-9.300 9.300zM4 8.300l1.500 1.500M6.200 6.100l2.200 2.200M8.400 3.900l1.500 1.500"/>',
    Curves: '<path d="M2.5 12.5C5 2 10.5 14 13.5 3.5"/><circle cx="2.5" cy="12.5" r="1.2"/><circle cx="13.5" cy="3.5" r="1.2"/>',
    Surfaces: '<path d="M1.5 11.500C4 8 6 8 8.5 10.500S13 12 14.5 9L12 3.500C10.5 6 9 6 7 4.500S4.5 3 3.5 5zM5 3.500c.5 2 .3 4-.5 5.700M9.5 5.500c.6 2 .7 3.5.3 5.7"/>',
    Solids: '<path d="M8 1.700l5.5 3.100v6.400L8 14.300l-5.5-3.100V4.800zM2.5 4.800L8 8l5.5-3.200M8 8v6.3"/>',
    Structure: '<path d="M1.500 12.500h13M3 12.500L8 3.500l5 9M5.500 8h5M5.500 8l2.500 4.500L10.500 8"/>',
    Meshes: '<path d="M8 1.800l5.800 4-2.200 7.200H4.400L2.200 5.800zM2.200 5.800L8 8l5.800-2.200M4.400 13L8 8l3.600 5M8 1.800V8"/>',
    Growth: '<path d="M8 14.500V7M8 9.500C8 6.500 5.800 5 2.800 5c0 3 2.200 4.500 5.200 4.500zM8 7c0-3 2-4.800 5.200-4.800C13.200 5.200 11 7 8 7z"/>',
    Terrain: '<path d="M1.500 13L6 5l3 5 1.800-2.500L14.500 13zM4.300 8h3.400"/>',
    Making: '<circle cx="4" cy="4.500" r="2.200"/><circle cx="4" cy="11.500" r="2.200"/><path d="M5.900 5.700L14 11.500M5.900 10.300L14 4.500"/>',
    Folding: '<path d="M2 11.500l3.500-7 3 7 3-7 2.500 7M2 11.500h12"/>',
    Analysis: '<circle cx="8" cy="8" r="3"/><path d="M8 1.300v1.900M8 12.800v1.900M1.300 8h1.900M12.800 8h1.900M3.250 3.250l1.350 1.350M11.400 11.400l1.350 1.350M3.250 12.750l1.350-1.350M11.400 4.600l1.350-1.350"/>',
    'In this recipe': '<path d="M3 2.500h6.500L13 6v7.500H3zM9.500 2.500V6H13"/><path d="M5.500 9.500h5M8 7v5"/>',
    'My nodes': '<path d="M8 13.800C3.500 10.800 1.800 8.500 1.800 5.900a3.100 3.100 0 0 1 6.200-.9 3.100 3.100 0 0 1 6.200.9c0 2.600-1.700 4.900-6.200 7.900z"/>',
    power: '<path d="M8 1.800v6M4.600 4.200a5.200 5.200 0 1 0 6.800 0"/>', bolt: '<path d="M9 1.500L3.500 9H8l-1 5.500L12.500 7H8z"/>',
    Fields: '<path d="M6 2.800a3.700 3.700 0 0 1 3.600 3c.2 1 .7 1.300 1.600 1.500a2.900 2.900 0 1 1-3.300 3.400c-.2-.8-.6-1.200-1.500-1.200A3.350 3.350 0 0 1 6 2.800z"/>',
    Patterns: '<path d="M2.5 2.500h3v3h-3zM10.5 2.500h3v3h-3zM2.5 10.500h3v3h-3zM10.5 10.500h3v3h-3zM6.7 6.700h2.600v2.600H6.700z"/>',
    Transform: '<path d="M13.5 8A5.5 5.5 0 1 1 11.7 3.9"/><path d="M12.3 1.200v3h-3"/>',
    Finish: '<path d="M2 8.500V13a1 1 0 0 0 1 1h10a1 1 0 0 0 1-1V8.500M8 1.500v8.500M4.7 6.800L8 10l3.3-3.2"/>',
    search: '<circle cx="7" cy="7" r="4.5"/><path d="M10.5 10.500L14 14"/>',
    plus: '<path d="M8 3v10M3 8h10"/>', minus: '<path d="M3 8h10"/>', close: '<path d="M4 4l8 8M12 4l-8 8"/>',
    down: '<path d="M4 6l4 4 4-4"/>', right: '<path d="M6 4l4 4-4 4"/>',
    undo: '<path d="M3 6h7a3.5 3.5 0 0 1 0 7H6M3 6l3-3M3 6l3 3"/>', redo: '<path d="M13 6H6a3.5 3.5 0 0 0 0 7h4M13 6l-3-3M13 6l-3 3"/>',
    fit: '<path d="M2 5.500V2h3.500M10.5 2H14v3.500M14 10.500V14h-3.500M5.5 14H2v-3.5"/><path d="M6 6h4v4H6z"/>',
    tidy: '<path d="M2 3h4v3H2zM2 10h4v3H2zM10 6.500h4v3h-4zM6 4.500h1.500A.5.5 0 0 1 8 5v6.500H6M8 8h2"/>',
    sun: '<circle cx="8" cy="8" r="2.8"/><path d="M8 1.500v1.500M8 13v1.500M1.5 8H3M13 8h1.500M3.4 3.400l1 1M11.6 11.600l1 1M3.4 12.600l1-1M11.6 4.400l1-1"/>',
    moon: '<path d="M13.5 9.500A6 6 0 0 1 6.5 2.500a6 6 0 1 0 7 7z"/>',
    help: '<circle cx="8" cy="8" r="6.3"/><path d="M6.2 6.300a1.8 1.8 0 1 1 2.6 1.600c-.6.3-.8.6-.8 1.300M8 11.300v.3"/>',
    more: '<path d="M3.5 8h.1M8 8h.1M12.5 8h.1" stroke-width="2.2"/>',
    eye: '<path d="M1.5 8S4 3.5 8 3.5 14.5 8 14.5 8 12 12.5 8 12.5 1.5 8 1.5 8z"/><circle cx="8" cy="8" r="2"/>',
    pin: '<path d="M2.5 3h11v10h-11zM5 6h2.500M5 10h2.500M10 6h1M10 10h1"/>',
    panel: '<path d="M2 3h12v10H2zM10 3v10"/>', library: '<path d="M2 3h12v10H2zM6 3v10"/>',
    target: '<circle cx="8" cy="8" r="4.5"/><path d="M8 1.500v4M8 10.500v4M1.5 8h4M10.5 8h4"/>',
    reset: '<path d="M3 8a5 5 0 1 0 1.6-3.700M3 2.500v3h3"/>', edit: '<path d="M10.5 3l2.5 2.500L6 12.500l-3 .5.5-3z"/>',
    check: '<path d="M3 8.500l3.500 3.500L13 4.500"/>',
    open: '<path d="M2 12.500v-9h4l1.5 1.500H14v7.500z"/>', trash: '<path d="M3 4.500h10M6.5 4V2.500h3V4M4.5 4.500l.5 9h6l.5-9"/>',
    play: '<path d="M4.5 2.500l8 5.500-8 5.500z"/>', stop: '<path d="M4 4h8v8H4z"/>',
    note: '<path d="M3 2.500h10v8l-3 3H3zM5.5 6h5M5.5 8.500h3"/>'
  };
  CK.icon = (name, size) => {
    const s = CK.svg('svg', { viewBox: '0 0 16 16', width: size || 16, height: size || 16, class: 'icon', 'aria-hidden': 'true' });
    s.innerHTML = P[name] || P.more;
    return s;
  };
  CK.button = (icon, label, run, opts) => CK.el('button', { type: 'button', class: 'btn ' + ((opts && opts.class) || ''), 'aria-label': label, 'data-tip': (opts && opts.tip) || label, onclick: run },
    icon && CK.icon(icon), opts && opts.text && CK.el('span', { text: opts.text }));

  // ---- floating things: popover, menu, tooltip, toast ----------------------
  CK.place = (box, x, y, avoid) => {
    const w = box.offsetWidth, h = box.offsetHeight, m = 8;
    let px = x, py = y;
    if (px + w > innerWidth - m) px = avoid ? Math.max(m, avoid.right - w) : innerWidth - w - m;
    if (py + h > innerHeight - m) py = avoid && avoid.top - h - 4 > m ? avoid.top - h - 4 : innerHeight - h - m;
    box.style.left = Math.max(m, px) + 'px';
    box.style.top = Math.max(m, py) + 'px';
  };

  let pop = null;
  CK.closePop = (silent) => {
    if (!pop) return;
    const p = pop;
    pop = null;
    p.box.remove();
    if (p.done) p.done();
    if (!silent && p.back && document.contains(p.back)) p.back.focus({ preventScroll: true });
  };
  CK.popOpen = () => !!pop;
  // Shows `box` under `anchor` (an element, or {x, y}). One at a time. Escape or a click outside closes it.
  CK.pop = (box, anchor, done) => {
    CK.closePop(true);
    CK.tipHide();
    const back = document.activeElement;
    box.classList.add('pop');
    document.body.append(box);
    if (anchor instanceof Element) {
      const r = anchor.getBoundingClientRect();
      CK.place(box, r.left, r.bottom + 4, r);
    } else CK.place(box, anchor.x, anchor.y);
    pop = { box, done, back };
    return box;
  };
  addEventListener('pointerdown', (e) => { if (pop && !pop.box.contains(e.target)) CK.closePop(true); }, true);
  addEventListener('keydown', (e) => {
    if (pop && e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); CK.closePop(); }
  }, true);

  // items: [{label, key, icon, run, off, danger, doc}] or null for a line
  CK.menu = (items, anchor) => {
    const box = CK.el('div', { class: 'menu', role: 'menu' });
    for (const it of items) {
      if (!it) { if (box.lastChild) box.append(CK.el('hr')); continue; }
      if (it.title) { box.append(CK.el('div', { class: 'menu-title', text: it.title })); continue; }
      box.append(CK.el('button', { type: 'button', role: 'menuitem', class: it.danger ? 'danger' : '', disabled: it.off, onclick: () => { CK.closePop(); it.run(); } },
        it.icon ? CK.icon(it.icon) : CK.el('span', { class: 'icon' }),
        CK.el('span', { class: 'grow' }, CK.el('span', { text: it.label }), it.doc && CK.el('small', { text: it.doc })), it.key && CK.el('kbd', { text: it.key })));
    }
    box.addEventListener('keydown', (e) => {
      const list = [...box.querySelectorAll('button:not(:disabled)')];
      const i = list.indexOf(document.activeElement);
      const go = { ArrowDown: i + 1, ArrowUp: i - 1 + list.length, Home: 0, End: list.length - 1 }[e.key];
      if (go != null) { e.preventDefault(); e.stopPropagation(); list[go % list.length].focus(); }
      if (e.key === 'Tab') { e.preventDefault(); CK.closePop(); }
    });
    CK.pop(box, anchor);
    const first = box.querySelector('button:not(:disabled)');
    if (first) first.focus({ preventScroll: true });
    return box;
  };

  let tip, tipTimer, tipFor;
  CK.tipHide = () => { clearTimeout(tipTimer); tipFor = null; if (tip) tip.hidden = true; };
  // content: text, or a function that gives an element (called when it shows)
  CK.tipShow = (anchor, content, delay, side) => {
    if (tipFor === anchor) return;
    CK.tipHide();
    tipFor = anchor;
    tipTimer = setTimeout(() => {
      const c = typeof content === 'function' ? content() : content;
      if (!c || !document.contains(anchor)) return;
      tip = tip || document.body.appendChild(CK.el('div', { class: 'tip', role: 'tooltip' }));
      tip.replaceChildren(c);
      tip.hidden = false;
      const r = anchor.getBoundingClientRect();
      if (side === 'right') CK.place(tip, r.right + 10, r.top - 4);
      else CK.place(tip, r.left, r.bottom + 8, r);
    }, delay == null ? 350 : delay);
  };
  CK.tipRefresh = () => { const a = tipFor; return a && tip && !tip.hidden ? a : null; };
  document.addEventListener('pointerover', (e) => {
    const t = e.target.closest && e.target.closest('[data-tip]');
    if (t) CK.tipShow(t, t.dataset.tip, 450);
    else if (tipFor && tipFor.dataset && tipFor.dataset.tip) CK.tipHide();
  });
  document.addEventListener('pointerdown', CK.tipHide, true);

  CK.toast = (text, level) => {
    const host = CK.$('#toasts');
    const t = CK.el('div', { class: 'toast ' + (level || 'info'), role: level === 'error' ? 'alert' : 'status' },
      CK.el('span', { text }), CK.el('button', { type: 'button', class: 'btn', 'aria-label': 'Dismiss', onclick: () => t.remove() }, CK.icon('close', 12)));
    host.append(t);
    while (host.children.length > 4) host.firstChild.remove();
    setTimeout(() => t.remove(), level === 'error' ? 9000 : 4000);
  };
  CK.say = (text) => { const l = CK.$('#live'); if (l) l.textContent = text; };
})();
