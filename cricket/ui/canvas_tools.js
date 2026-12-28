// Optional canvas displays. None of these settings are part of a recipe.
(function () {
  'use strict';
  const CK = window.CK;
  const { V, S, H, el } = CK;
  const prefs = CK.store.get('canvasViews', {}) || {};
  let heat = !!prefs.heat, elbows = !!prefs.elbows, previews = !!prefs.previews;
  let legend, picture, timer, request = 0, pending = null;

  function timing(v, r) {
    const ms = r && !r.error && !r.later && !r.idle && r.ms;
    const band = !heat || !(ms > 0) ? '' : ms >= 200 ? 'hot' : ms >= 40 ? 'warm' : 'cool';
    if ((v.band || '') === band) return;
    v.band = band;
    if (band) v.el.dataset.timing = band;
    else delete v.el.dataset.timing;
  }

  function invalidate() {
    clearTimeout(timer);
    pending = null;
    if (picture) { picture.remove(); picture = null; }
  }
  function selected() {
    if (!S.open || !previews || S.sel.size !== 1) return;
    const id = S.sel.values().next().value;
    if (V.folded(id) || !V.nodes.has(id)) return;
    return id;
  }
  function refresh() {
    invalidate();
    const id = selected();
    if (!id) return;
    timer = setTimeout(() => {
      if (id !== selected() || !H.idle() || !S.result?.nodes?.[id]?.outputs || H.online === false) return;
      pending = { id, ref: S.ref, ticket: ++request };
      H.send({ t: 'thumbnail', node: id, ref: S.ref, ticket: request });
    }, 140);
  }
  H.on('thumbnail', m => {
    if (!pending || pending.ticket !== m.ticket || pending.id !== selected() ||
        pending.ref !== S.ref || m.node !== pending.id || !H.idle()) return;
    const view = V.nodes.get(pending.id);
    pending = null;
    const lines = Array.isArray(m.lines) ? m.lines.slice(0, 240).filter(a => Array.isArray(a) && a.length === 4 && a.every(Number.isFinite)) : [];
    if (!lines.length) return;
    const xs = lines.flatMap(l => [l[0], l[2]]), ys = lines.flatMap(l => [l[1], l[3]]);
    const left = Math.min(...xs), top = Math.min(...ys);
    const w = Math.max(...xs) - left, h = Math.max(...ys) - top;
    const scale = Math.min(290 / (w || 1e-12), 150 / (h || 1e-12));
    if (!(scale > 0)) return;
    const x = u => 160 + (u - left - w / 2) * scale;
    const y = v => 88 + (v - top - h / 2) * scale;
    const canvas = el('canvas', { width: 320, height: 176, role: 'img', 'aria-label': 'Sampled output geometry' });
    const ctx = canvas.getContext('2d');
    if (!ctx) return;
    ctx.strokeStyle = ctx.fillStyle = '#206c57';
    ctx.lineWidth = 2;
    ctx.beginPath();
    for (const [a,b,c,d] of lines) {
      if (a === c && b === d) ctx.fillRect(x(a)-3, y(b)-3, 6, 6);
      else { ctx.moveTo(x(a), y(b)); ctx.lineTo(x(c), y(d)); }
    }
    ctx.stroke();
    picture = el('div', { class: 'geometry-sample' }, canvas, el('small', { text: 'Sampled view' }));
    view.el.append(picture);
  });

  function setup() {
    const corner = CK.$('#corner');
    legend = el('div', { class: 'timing-key', hidden: !heat, 'aria-label': 'Last calculation time per node' },
      el('strong', { text: 'Last run' }), ...['<40 ms', '40–199 ms', '200+ ms'].map(text => el('span', { text })));
    const toggle = (label, doc, on, change) => ({ label, doc, icon: on ? 'check' : null, run() {
      change();
      CK.store.set('canvasViews', { heat, elbows, previews });
    } });
    const button = el('button', { type: 'button', class: 'btn', text: 'View', 'aria-haspopup': 'menu',
      'data-tip': 'Performance heatmap, wire routing and geometry previews',
      onclick: () => CK.menu([
        toggle('Performance heatmap', 'Colour nodes by last calculation time. Zero and unavailable times stay unmarked.', heat, () => {
          heat = !heat;
          legend.hidden = !heat;
          for (const [id,v] of V.nodes) timing(v, S.result?.nodes?.[id]);
        }),
        toggle('Elbow wires', 'Use rounded bends and route returning wires outside their end nodes.', elbows, () => {
          elbows = !elbows;
          V.redrawWires();
        }),
        toggle('Geometry preview', 'Select one node to see a sample of its first available geometric output.', previews, () => {
          previews = !previews;
          refresh();
        })
      ], button) });
    corner.append(button, legend);
  }
  CK.canvasTools = { setup, refresh, invalidate, timing, elbows: () => elbows };
})();
