// Snapshot the last run only when requested. Browsing never triggers a solve.
(function () {
  'use strict';
  const CK = window.CK;
  const { S, M, V, el } = CK;
  CK.inspectRecipe = () => {
    if (!S.open || document.getElementById('recipe-inspector')) return;
    const run = S.result || {}, stats = run.stats || {};
    const times = [['Calculation', run.ms], ['SketchUp drawing', stats.write_ms], ['Total', run.took]]
      .filter(([, n]) => Number.isFinite(n)).map(([label, n]) => label + ' ' + CK.ms(n));
    const rows = Array.from(S.nodes, ([id, node]) => {
      const title = M.title(node), status = M.state(id);
      const result = run.nodes && run.nodes[id];
      const ms = result && Number.isFinite(result.ms) ? result.ms : null;
      const search = [title, node.type, id, status.text].join(' ').toLowerCase();
      return { id, type: node.type, title, status, ms, search };
    }).sort((a, b) => (b.ms ?? -1) - (a.ms ?? -1));

    let page = 0, mode = 'All', matches;
    const size = 50;
    const button = (text, onclick) => el('button', { type: 'button', class: 'btn', text, onclick });
    const dialog = el('dialog', { id: 'recipe-inspector', 'aria-labelledby': 'inspect-title',
      onkeydown: e => e.stopPropagation(), onclose: () => dialog.remove() });
    const list = el('div', { class: 'inspect-list' });
    const count = el('span', { 'aria-live': 'polite' });
    const prev = button('Previous', () => { page--; render(); });
    const next = button('Next', () => { page++; render(); });
    function jump(row) {
      dialog.close();
      if (!S.open || S.nodes.get(row.id)?.type !== row.type) return;
      V.select([row.id]);
      V.reveal(row.id);
      V.stage.focus({ preventScroll: true });
    }
    function render() {
      const start = page * size, end = Math.min(start + size, matches.length);
      prev.disabled = page === 0;
      next.disabled = end >= matches.length;
      count.textContent = end ? (start + 1) + '–' + end + ' of ' + matches.length : '0 nodes';
      list.replaceChildren(...matches.slice(start, end).map(row => {
        const { id, title, ms, status } = row;
        return el('button', { type: 'button', class: 'inspect-row', onclick: () => jump(row) },
          el('span', {}, el('strong', { text: title }), ' · ' + id,
            status.text && el('small', { class: status.kind, text: status.text })),
          el('b', { text: ms === null ? '—' : CK.ms(ms) }));
      }));
      if (!end) list.append(el('p', { text: 'No matching nodes' }));
      list.scrollTop = 0;
    }
    const input = el('input', { type: 'search', placeholder: 'Search name, type, ID or message',
      'aria-label': 'Search nodes', oninput: filter, onkeydown: e => {
        if (e.key === 'Enter' && !e.isComposing && matches.length) jump(matches[page * size]);
      } });
    const anchor = S.sel.size === 1 ? [...S.sel][0] : null;
    const filters = new Map([
      ['All', () => true],
      ['Issues', row => ['err', 'warn'].includes(row.status.kind)]
    ]);
    if (anchor && S.nodes.has(anchor)) {
      for (const [label, back] of [['Inputs', true], ['Dependents', false]]) {
        const connected = M.along(anchor, back);
        connected.delete(anchor);
        filters.set(label, row => connected.has(row.id));
      }
    }
    const tabs = Array.from(filters.keys(), label => button(label, () => { mode = label; filter(); }));
    function filter() {
      const query = input.value.toLowerCase().trim();
      const accept = filters.get(mode);
      matches = rows.filter(row => accept(row) && row.search.includes(query));
      tabs.forEach(tab => tab.setAttribute('aria-pressed', String(tab.textContent === mode)));
      page = 0;
      render();
    }
    dialog.append(
      el('div', { class: 'inspect-bar' }, el('strong', { id: 'inspect-title', text: 'Inspect recipe' }),
        button('Close', () => dialog.close())),
      el('div', { text: times.length ? 'Last run · ' + times.join(' · ') : 'No run timings available' }),
      input, el('div', { class: 'inspect-tabs' }, tabs),
      el('div', { text: filters.size > 2 ? 'Selected node · ' + anchor : 'Select one node before opening to trace its connections.' }),
      list, el('div', { class: 'inspect-bar' }, prev, count, next));
    filter();
    document.body.append(dialog);
    dialog.showModal();
    input.focus();
  };
})();
