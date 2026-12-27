/* Automatic layout: columns from left to right, few crossings, straight wires, real node sizes. */
(function () {
  'use strict';
  const CK = window.CK;
  const GAP_X = 58, GAP_Y = 20, PAD = 14, PAD_TOP = 34;

  // nodes: [{id, w, h, ins: {port: y}, outs: {port: y}, group}], wires: [{from, out, to, in}]
  // Returns Map id -> [x, y].
  // A group is laid out on its own first and then moved about as one block, so frames do not overlap.
  CK.layout = (nodes, wires) => {
    const byId = new Map(nodes.map((n) => [n.id, n]));
    wires = wires.filter((w) => byId.has(w.from) && byId.has(w.to) && w.from !== w.to);
    const groups = new Map();
    nodes.forEach((n) => { if (n.group != null) (groups.get(n.group) || groups.set(n.group, []).get(n.group)).push(n); });
    for (const [g, list] of groups) if (list.length < 2) groups.delete(g);
    // A block that would sit in a loop with the rest is dropped again.
    const block = (id) => { const g = byId.get(id).group; return groups.has(g) ? 'group ' + g : id; };
    for (;;) {
      const stuck = loops(nodes.map((n) => block(n.id)), wires.map((w) => [block(w.from), block(w.to)]));
      const bad = [...groups.keys()].filter((g) => stuck.has('group ' + g)).sort((a, b) => groups.get(a).length - groups.get(b).length)[0];
      if (bad === undefined) break;
      groups.delete(bad);
    }
    if (!groups.size) return parts(nodes, wires);
    const outer = nodes.filter((n) => !groups.has(n.group)), inner = new Map();
    for (const [g, list] of groups) {
      const ids = new Set(list.map((n) => n.id));
      const own = wires.filter((w) => ids.has(w.from) && ids.has(w.to)), ends = [];
      // Wires that cross the frame start or end at a point on its side, so they get a lane too.
      const end = (key, wire, last) => { if (!ends.some((e) => e.id === key)) { ends.push({ id: key, w: 0, h: 6, ins: { p: 3 }, outs: { p: 3 }, last, side: true }); own.push(wire); } };
      wires.forEach((w) => {
        if (ids.has(w.to) && !ids.has(w.from)) end(`in ${w.to}.${w.in}`, { from: `in ${w.to}.${w.in}`, out: 'p', to: w.to, in: w.in });
        if (ids.has(w.from) && !ids.has(w.to)) end(`out ${w.from}.${w.out}`, { from: w.from, out: w.out, to: `out ${w.from}.${w.out}`, in: 'p' }, true);
      });
      const pos = parts(list.concat(ends), own), lane = {};
      ends.forEach((e) => { lane[e.id] = pos.get(e.id)[1] + 3; pos.delete(e.id); });
      const big = { id: 'group ' + g, w: 0, h: 0, ins: {}, outs: {} };
      let x0 = Infinity, y0 = Infinity;
      pos.forEach((p) => { x0 = Math.min(x0, p[0]); y0 = Math.min(y0, p[1]); });
      pos.forEach((p, id) => {
        const n = byId.get(id);
        p[0] += PAD - x0; p[1] += PAD_TOP - y0;
        big.w = Math.max(big.w, p[0] + n.w + PAD); big.h = Math.max(big.h, p[1] + n.h + PAD);
        for (const [side, name] of [['ins', 'in'], ['outs', 'out']]) for (const k in n[side]) {
          const y = lane[`${name} ${id}.${k}`];
          big[side][`${id}.${k}`] = y == null ? p[1] + n[side][k] : y + PAD_TOP - y0;
        }
      });
      inner.set(big.id, pos);
      outer.push(big);
    }
    const all = parts(outer, wires.filter((w) => block(w.from) !== block(w.to)).map((w) => {
      const a = block(w.from), b = block(w.to);
      return { from: a, out: a === w.from ? w.out : `${w.from}.${w.out}`, to: b, in: b === w.to ? w.in : `${w.to}.${w.in}` };
    }));
    for (const [id, pos] of inner) { const o = all.get(id); all.delete(id); pos.forEach((p, k) => all.set(k, [p[0] + o[0], p[1] + o[1]])); }
    return all;
  };

  // The ids that take part in, or sit between, loops.
  function loops(ids, wires) {
    const left = new Set(ids), to = new Map(), from = new Map(), ins = new Map(), outs = new Map();
    const push = (map, k, v) => (map.get(k) || map.set(k, []).get(k)).push(v);
    for (const [a, b] of wires) if (a !== b && left.has(a) && left.has(b)) { push(to, a, b); push(from, b, a); }
    left.forEach((id) => { ins.set(id, (from.get(id) || []).length); outs.set(id, (to.get(id) || []).length); });
    // What has nothing before it or nothing after it is in no loop; taking it away can free the next.
    const todo = [...left].filter((id) => !ins.get(id) || !outs.get(id));
    while (todo.length) {
      const id = todo.pop();
      if (!left.delete(id)) continue;
      for (const [near, count] of [[to, ins], [from, outs]]) for (const x of near.get(id) || []) { count.set(x, count.get(x) - 1); if (left.has(x) && !count.get(x)) todo.push(x); }
    }
    return left;
  }

  // Separate graphs are laid out one below the other, largest first.
  function parts(nodes, wires) {
    const byId = new Map(nodes.map((n) => [n.id, n])), near = new Map(nodes.map((n) => [n.id, []]));
    wires.forEach((w) => { near.get(w.from).push(w.to); near.get(w.to).push(w.from); });
    const seen = new Set(), list = [];
    for (const n of nodes) {
      if (seen.has(n.id)) continue;
      const part = [], todo = [n.id];
      seen.add(n.id);
      while (todo.length) { const id = todo.pop(); part.push(byId.get(id)); near.get(id).forEach((x) => { if (!seen.has(x)) { seen.add(x); todo.push(x); } }); }
      list.push(part);
    }
    list.sort((a, b) => b.length - a.length);
    const out = new Map();
    let y = 0, x = 0;
    for (const part of list) {
      if (part.length === 1) { out.set(part[0].id, [x, y]); x += part[0].w + 32; continue; }
      const ids = new Set(part.map((n) => n.id));
      const pos = onePart(nodes.filter((n) => ids.has(n.id)), wires.filter((w) => ids.has(w.from)));
      let top = Infinity, bottom = -Infinity;
      pos.forEach((p, id) => { top = Math.min(top, p[1]); bottom = Math.max(bottom, p[1] + byId.get(id).h); });
      pos.forEach((p, id) => out.set(id, [Math.round(p[0]), Math.round(p[1] - top + y)]));
      y += bottom - top + 56;
    }
    return out;
  }

  function onePart(nodes, wires) {
    const ins = new Map(nodes.map((n) => [n.id, []])), outs = new Map(nodes.map((n) => [n.id, []]));
    wires.forEach((w) => { ins.get(w.to).push(w); outs.get(w.from).push(w); });
    // 1. Columns: the longest way from a start. Wires that close a loop are ignored.
    const col = new Map(), open = new Set(), order = [];
    for (const n of nodes) { // not a function that calls itself: a long chain would be too deep for that
      if (col.has(n.id)) continue;
      const trail = [{ id: n.id, k: 0, d: 0 }];
      open.add(n.id);
      while (trail.length) {
        const t = trail[trail.length - 1], w = ins.get(t.id)[t.k];
        if (!w) { open.delete(t.id); col.set(t.id, t.d); order.push(t.id); trail.pop(); continue; }
        if (col.has(w.from) || open.has(w.from)) { t.d = Math.max(t.d, col.has(w.from) ? col.get(w.from) + 1 : 0); t.k++; continue; }
        open.add(w.from);
        trail.push({ id: w.from, k: 0, d: 0 });
      }
    }
    const byId = new Map(nodes.map((n) => [n.id, n]));
    // Pull a node to the right when that shortens its wires (sliders end up beside what they feed).
    for (const id of order.slice().reverse()) {
      if (byId.get(id).side || !outs.get(id).length || ins.get(id).length > outs.get(id).length) continue;
      const to = Math.min(...outs.get(id).map((w) => col.get(w.to))) - 1;
      if (to > col.get(id)) col.set(id, to);
    }
    const n0 = Math.max(...col.values()) + 1;
    nodes.forEach((n) => { if (n.last) col.set(n.id, n0 - 1); });
    const cols = Array.from({ length: n0 }, () => []);
    const item = new Map();
    nodes.forEach((n) => { const it = { n, h: n.h, w: n.w, c: col.get(n.id), y: 0, prev: [], next: [] }; item.set(n.id, it); cols[it.c].push(it); });
    // 2. Long wires get a small invisible stop in every column they cross.
    for (const w of wires) {
      let a = item.get(w.from), pa = a.n.outs[w.out] || 14;
      const b = item.get(w.to), pb = b.n.ins[w.in] || 14;
      if (a.c >= b.c) continue;
      for (let c = a.c + 1; c < b.c; c++) {
        const d = { stop: true, h: 8, w: 0, c, y: 0, prev: [], next: [] };
        cols[c].push(d);
        link(a, pa, d, 4);
        a = d; pa = 4;
      }
      link(a, pa, b, pb);
    }
    // 3. Order within the columns: sweep back and forth, keep the best.
    const ranks = () => cols.forEach((c) => c.forEach((it, i) => { it.i = i; }));
    ranks();
    const crossings = () => {
      let k = 0;
      for (const c of cols) {
        const e = [];
        c.forEach((it) => it.next.forEach((l) => e.push([it.i + l.pa / 1000, l.to.i + l.pb / 1000])));
        e.sort((p, q) => p[0] - q[0] || p[1] - q[1]);
        for (let i = 0; i < e.length; i++) for (let j = i + 1; j < e.length; j++) if (e[i][0] < e[j][0] && e[i][1] > e[j][1]) k++;
      }
      return k;
    };
    let best = Infinity, keep = null;
    for (let s = 0; s < 24; s++) {
      const right = s % 2 === 0;
      for (const c of right ? cols : cols.slice().reverse()) {
        c.forEach((it) => {
          const l = right ? it.prev : it.next;
          it.key = l.length ? l.reduce((t, e) => t + (right ? e.from.i + e.pa / 400 : e.to.i + e.pb / 400), 0) / l.length : it.i;
        });
        c.sort((p, q) => p.key - q.key || p.i - q.i);
        c.forEach((it, i) => { it.i = i; });
      }
      const k = crossings();
      if (k < best) { best = k; keep = cols.map((c) => c.slice()); }
      if (!k) break;
    }
    keep.forEach((c, i) => { cols[i] = c; });
    ranks();
    // 4. Heights: pull ports level with each other without overlaps.
    const gap = (a, b) => (a.stop || b.stop ? 10 : GAP_Y);
    cols.forEach((c) => { let y = 0; c.forEach((it, i) => { it.y = y; y += it.h + (c[i + 1] ? gap(it, c[i + 1]) : 0); }); });
    const settle = (c, prev, next) => {
      const want = c.map((it) => {
        let t = 0, k = 0;
        if (prev) it.prev.forEach((l) => { const w = it.stop && l.from.stop ? 4 : 1 / Math.sqrt(l.from.next.length); t += w * (l.from.y + l.pa - l.pb); k += w; });
        if (next) it.next.forEach((l) => { const w = it.stop && l.to.stop ? 4 : 1; t += w * (l.to.y + l.pb - l.pa); k += w; });
        return k ? t / k : it.y;
      });
      place(c, want, gap);
    };
    for (let s = 0; s < 8; s++) {
      for (let i = n0 - 1; i >= 0; i--) settle(cols[i], false, true);
      for (let i = 0; i < n0; i++) settle(cols[i], true, s > 3);
    }
    for (let i = n0 - 1; i >= 0; i--) settle(cols[i], true, true);
    // 5. Across.
    const pos = new Map();
    let x = 0;
    cols.forEach((c, i) => {
      const w = Math.max(0, ...c.map((it) => it.w));
      const wide = c.reduce((t, it) => t + it.next.length, 0);
      c.forEach((it) => { if (!it.stop) pos.set(it.n.id, [it.prev.length || i === n0 - 1 ? x : x + w - it.w, it.y]); });
      x += w + GAP_X + Math.min(36, wide * 2);
    });
    return pos;
  }
  function link(a, pa, b, pb) { const l = { from: a, pa, to: b, pb }; a.next.push(l); b.prev.push(l); }

  // Nearest heights to `want` that keep the order and the gaps (pool adjacent violators).
  function place(c, want, gap) {
    const off = [];
    let o = 0;
    c.forEach((it, i) => { off.push(o); o += it.h + (c[i + 1] ? gap(it, c[i + 1]) : 0); });
    const blocks = [];
    c.forEach((it, i) => {
      let b = { sum: want[i] - off[i], n: 1 };
      while (blocks.length && blocks[blocks.length - 1].sum / blocks[blocks.length - 1].n > b.sum / b.n) { const p = blocks.pop(); b = { sum: b.sum + p.sum, n: b.n + p.n }; }
      blocks.push(b);
    });
    let i = 0;
    for (const b of blocks) for (let k = 0; k < b.n; k++, i++) c[i].y = b.sum / b.n + off[i];
  }
})();
