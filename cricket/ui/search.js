// The search for the best settings, on a Goal node. The canvas asks for one short slice at a time, so the window stays alive.
(() => {
  const CK = window.CK, { el, S, M, H } = CK;
  const X = CK.hunt = {};
  let run = 0, now = null; // now: { id, run, sig, going, m }

  const sig = () => JSON.stringify([[...S.nodes.values()].map((n) => [n.id, n.type, n.inputs, n.publish, n.off]), S.ref]);
  const count = (n) => Number(n).toLocaleString('en-US');
  const show = (d) => (!d || d.value == null ? 'nothing yet' : CK.num(+Number(d.value).toPrecision(6)));
  const button = (text, run, title) => el('button', { type: 'button', class: 'wide-btn pick', text, title, onclick: run });
  const mine = (id) => now && now.id === id ? now : null;

  function begin(id) {
    if (now && now.going) H.send({ t: 'search', do: 'stop', run: now.run });
    now = { id, run: ++run, sig: sig(), going: true, m: null };
    H.send({ t: 'search', do: 'start', graph: M.data(), node: id, run });
    draw();
  }
  function more() {
    if (!now || !now.going) return;
    if (!S.open || !S.nodes.has(now.id)) { halt(); return; }
    if (sig() !== now.sig) { halt('The recipe changed, so the search stopped'); return; }
    H.send({ t: 'search', do: 'more', run: now.run, node: now.id });
  }
  function halt(note) {
    if (!now) return;
    now.note = note;
    if (now.going) H.send({ t: 'search', do: 'stop', run: now.run, node: now.id });
    now.going = false;
    draw();
  }
  function longer() {
    if (sig() !== now.sig) { begin(now.id); return; }
    now.going = true;
    now.note = null;
    H.send({ t: 'search', do: 'longer', run: now.run, node: now.id });
    draw();
  }
  // One undo step, and the search still fits the recipe afterwards.
  function use(d) {
    const same = sig() === now.sig;
    for (const [id, v] of Object.entries(d.values)) { const n = S.nodes.get(id); if (n) n.inputs.value = v; }
    M.commit(); CK.V.sync(); CK.C.selected();
    if (same) now.sig = sig();
    now.used = JSON.stringify(d.values);
    draw();
  }

  H.on('search', (m) => {
    if (!now || m.run !== now.run) return;
    now.m = m;
    if (m.done) now.going = false;
    draw();
    if (now.going) setTimeout(more, 15);
  });

  function designs(m) {
    if (!m.designs) return [];
    if (!m.designs.length) return [el('p', { text: 'Nothing better than the present settings was found' })];
    return [el('ul', { class: 'designs' }, m.designs.map((d, i) => {
      const what = Object.entries(d.values).map(([id, v]) => `${m.controls[id] || id}: ${typeof v === 'number' ? CK.num(v) : v === true ? 'on' : v === false ? 'off' : v}`).join(', ');
      const used = now.used === JSON.stringify(d.values);
      return el('li', { title: what }, el('span', {}, el('b', { text: show(d) }), el('small', { text: d.allowed ? (i ? 'another way' : 'best found') : 'breaks a limit' })),
        el('button', { type: 'button', class: 'second', 'aria-label': `Use ${show(d)}: ${what}`, disabled: used, onclick: () => use(d) }, used ? 'In use' : 'Use'));
    }))];
  }

  X.body = (id) => {
    const h = mine(id), m = h && h.m;
    if (!h) return [button('Find the best settings', () => begin(id), 'Tries the published sliders, switches and choices. Nothing changes until you choose a design')];
    if (m && m.error) return [el('p', { class: 'bad', text: m.error }), button('Try again', () => begin(id))];
    const list = [];
    if (h.going) list.push(el('div', { class: 'bar', role: 'progressbar', 'aria-label': 'Search', 'aria-valuemin': 0, 'aria-valuemax': 100, 'aria-valuenow': Math.round((m ? m.part : 0) * 100) }, el('i', { style: `width:${(m ? m.part : 0) * 100}%` })));
    if (m && m.now !== undefined) list.push(el('dl', {}, el('dt', { text: 'Before' }), el('dd', { text: show(m.now) + (m.now && !m.now.allowed ? ', breaks a limit' : '') }), el('dt', { text: 'Best' }), el('dd', { text: show(m.best) + (m.best && !m.best.allowed ? ', breaks a limit' : '') }), el('dt', { text: 'Tried' }), el('dd', { text: count(m.tries) })));
    if (h.going) { list.push(button('Stop', () => halt())); return list; }
    if (h.note) list.push(el('p', { text: h.note }));
    if (m) {
      list.push(...designs(m));
      if (m.failed) list.push(el('p', { class: 'dim', text: `${count(m.failed)} did not work: ${m.trouble}` }));
      if (m.left_out && m.left_out.length) list.push(el('p', { class: 'dim', title: m.left_out.join('\n'), text: `Not changed: ${m.left_out.map((t) => t.split(':')[0]).join(', ')}` }));
    }
    list.push(m && m.done && m.tries < m.combinations && !h.note ? button('Search longer', longer) : button('Search again', () => begin(id)));
    return list;
  };

  function draw() {
    if (!now) return;
    const box = document.querySelector(`.node[data-id="${now.id}"] .hunt`);
    if (!box) return;
    const at = box.contains(document.activeElement);
    box.replaceChildren(...X.body(now.id));
    if (at) { const b = box.querySelector('button:not(:disabled)'); if (b) b.focus(); }
  }
  X.reset = () => { if (now && now.going) halt(); now = null; };
})();
