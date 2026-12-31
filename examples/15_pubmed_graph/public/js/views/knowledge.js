// The knowledge view: how the entities relate, with evidence.
//
// Four tabs share one loaded dataset and the view's controls (entity-type
// legend, predicate filter, minimum-evidence slider):
//   Graph     the entity graph; diamonds by type, typed edges labelled, an ego
//             mode for one entity's neighbourhood
//   Relations the triples as a readable list, grouped by predicate
//   Leads     Swanson ABC gaps, drawn A - B - C (leads, not findings)
//   Matrix    a Vega heatmap of two chosen types, a cell opens its evidence
//
// Typed relations are read from the wording by rules, no model; the banner says
// so. Focus (lit articles) and selection are honoured throughout.
import { get } from '../api.js';
import { state, on, focus, select } from '../bus.js';
import { h, s, thing, mark, ENTITY_TYPES, typeName, count, plural, shorten, segmented, loading, toast } from '../ui.js';
import { arrange, placeNames } from '../knowledge/layout.js';

export const title = 'Knowledge';

const PREDICATE_LABEL = {
  gene_associated_with_condition: 'associated with', expressed_in: 'expressed in', regulates: 'regulates',
  interacts_with: 'interacts with', treats: 'treats', predisposes_to_condition: 'predisposes to',
  biomarker_for: 'biomarker for', has_phenotype: 'has phenotype', causes: 'causes', part_of: 'part of'
};

// What a visit leaves behind, so that the browser's back button finds it again
const kept = {
  types: new Set(Object.keys(ENTITY_TYPES)), // which types are shown
  predicate: '',                              // '' = all typed predicates
  minEvidence: 1,
  tab: 'graph'
};
const titles = new Map(); // of the articles, by id

export async function mount(root, ctx) {
  const ego = ctx.params.get('entity') ? Number(ctx.params.get('entity')) : null;
  const view = Object.assign(kept, { ego, meta: null, lit: state.focus, redraw: null, zoom: null });

  const banner = h('p.note', 'Relations such as “treats” are read from the sentences by rules, not by a model, and only between types of entity that can have them. ',
    h('strong', 'When the rules were written, 103 were read by hand and 89 were right'), h('span.quiet', '; most of the others had the direction reversed. Thin lines join things that are named together.'));

  const tabs = h('div.k-tabs', { role: 'tablist' });
  const stageEl = h('div.k-stage');
  const controls = h('div.k-controls');

  root.append(h('div.k-head',
    h('div.k-title', h('h1', 'Knowledge graph'), banner),
    tabs, controls));
  root.append(stageEl);

  // Shared data, kept for the session.
  const names = get('/api/names', { keep: true }).then(all => all.forEach(it => { if (it.kind === 'article') titles.set(it.id, it.name); }), () => {}); // without them an article is a number
  view.meta = await loading(stageEl, get('/api/knowledge/meta', { keep: true }));
  await names;
  if (ctx.signal.aborted) return;

  // ── tabs ──
  const TABS = { graph: 'Graph', relations: 'Relations', leads: 'Leads', matrix: 'Matrix' };
  for (const [key, label] of Object.entries(TABS)) {
    tabs.append(h('button', { role: 'tab', 'aria-selected': String(key === view.tab),
      onclick: () => { view.tab = key; if (view.ego != null && key !== 'graph') location.hash = '#/knowledge'; else show(); } }, label));
  }
  const tab = () => view.ego == null ? view.tab : 'graph'; // one entity's neighbours are a graph
  const syncTabs = () => [...tabs.children].forEach(b => b.setAttribute('aria-selected', String(b.textContent === TABS[tab()])));

  ctx.on('focus', now => { view.lit = now; view.redraw?.('focus'); });
  // Only the outline moves: the picture stays where it was moved and zoomed to
  ctx.on('selection', now => stageEl.querySelectorAll('.k-node[data-id]').forEach(node =>
    node.classList.toggle('sel', node.dataset.id === String(view.ego) || (now?.kind === 'entity' && node.dataset.id === String(now.id)))));

  view.stageEl = stageEl;
  view.controls = controls;
  function show() {
    if (ctx.signal.aborted) return;
    syncTabs();
    controls.replaceChildren();
    stageEl.replaceChildren();
    view.redraw = null;
    view.zoom = null;
    if (tab() === 'graph') graphTab(view, ctx);
    else if (tab() === 'relations') relationsTab(view, ctx);
    else if (tab() === 'leads') leadsTab(view, ctx);
    else matrixTab(view, ctx);
  }
  view.rerender = show;

  show();
}

// ── shared controls ──

function typeLegend(view, onToggle) {
  const counts = Object.fromEntries((view.meta.types || []).map(t => [t.type, t.entities]));
  const box = h('div.k-legend', { role: 'group', 'aria-label': 'Entity types' });
  for (const [type, color] of Object.entries(ENTITY_TYPES)) {
    const chip = h('button.k-chip', { type: 'button', 'aria-pressed': String(view.types.has(type)),
      title: plural(counts[type] || 0, 'entity', 'entities'),
      onclick: () => { view.types.has(type) ? view.types.delete(type) : view.types.add(type); chip.setAttribute('aria-pressed', String(view.types.has(type))); onToggle(); } },
      mark('entity', color), h('span', typeName(type)));
    box.append(chip);
  }
  return box;
}

function predicateSelect(view, onChange) {
  const sel = h('select.field', { 'aria-label': 'Relation',
    onchange: e => { view.predicate = e.target.value; onChange(); } },
    h('option', { value: '' }, 'All relations'));
  for (const p of view.meta.predicates) {
    if (p.count === 0) continue;
    sel.append(h('option', { value: p.name }, `${PREDICATE_LABEL[p.name] || p.name} (${p.count})`));
  }
  sel.value = view.predicate;
  return sel;
}

function evidenceSlider(view, onChange) {
  const out = h('span.k-slider-val.num', String(view.minEvidence));
  const input = h('input', { type: 'range', min: 1, max: 12, value: view.minEvidence, 'aria-label': 'Fewest articles that say it',
    oninput: e => { view.minEvidence = Number(e.target.value); out.textContent = String(view.minEvidence); },
    onchange: onChange });
  return h('label.k-field', h('span.quiet', 'Articles, at least'), input, out);
}

// ── Graph tab ──

async function graphTab(view, ctx) {
  const { stageEl, controls } = view;
  const url = view.ego != null
    ? `/api/knowledge/ego?entity=${view.ego}`
    : `/api/knowledge/graph?limit=240&min_evidence=${view.minEvidence}&predicate=${encodeURIComponent(view.predicate)}`;

  if (view.ego == null) {
    controls.append(
      typeLegend(view, () => view.rerender()),
      h('div.k-row', predicateSelect(view, () => view.rerender()), evidenceSlider(view, () => view.rerender())));
  } else {
    controls.append(h('a.btn', { href: '#/knowledge', onclick: () => { view.tab = 'graph'; } }, '\u2190 Back to the whole graph'), typeLegend(view, () => view.rerender()));
  }

  const svgWrap = h('div.k-graph');
  const evidence = h('aside.k-evidence', { hidden: true });
  stageEl.append(h('div.k-graph-shell', svgWrap, evidence));

  const data = await loading(svgWrap, get(url), () => view.rerender()).catch(() => null);
  if (!data || ctx.signal.aborted || !svgWrap.isConnected) return; // another tab was chosen meanwhile
  if (!data.nodes?.length) { svgWrap.replaceChildren(h('div.empty', h('p', 'No relations match these filters. Ask for fewer articles or show more types.'))); return; }

  drawGraph(svgWrap, evidence, data, view, ctx);
}

function drawGraph(wrap, evidencePanel, data, view, ctx) {
  if (data.center) return drawEgo(wrap, evidencePanel, data, view, ctx);
  const W = Math.max(wrap.clientWidth, 340), H = Math.max(wrap.clientHeight, 520); // one unit is one pixel, so names keep their size
  const shown = data.nodes.filter(n => view.types.has(n.type));
  const keep = new Set(shown.map(n => n.id));
  const typed = (data.typed || []).filter(e => keep.has(e.subject) && keep.has(e.object));
  const untyped = (data.untyped || []).filter(e => keep.has(e.a) && keep.has(e.b));

  // neighbours, for components and for lighting labels on hover
  const adj = new Map(shown.map(n => [n.id, new Set()]));
  const link = (a, b) => { adj.get(a)?.add(b); adj.get(b)?.add(a); };
  typed.forEach(e => link(e.subject, e.object));
  untyped.forEach(e => link(e.a, e.b));

  // each joined group is laid out by itself; pairs tied to nothing else wait to be asked for
  const all = components(shown, adj);
  const pairs = all.filter(c => c.length < 3);
  const groups = view.pairs || pairs.length === all.length ? all : all.filter(c => c.length >= 3);
  const drawn = shown.filter(n => groups.some(g => g.includes(n.id)));
  const points = arrange(drawn, [
    ...typed.map(e => ({ source: e.subject, target: e.object, weight: 0.9 })),
    ...untyped.map(e => ({ source: e.a, target: e.b, weight: Math.max(0.2, e.npmi) }))
  ], groups, { width: W, height: H - 52 }); // the hint and the button lie on the rest

  const maxArticles = Math.max(...shown.map(n => n.articles), 1);
  const rOf = n => 4.5 + Math.sqrt(n.articles / maxArticles) * 15;

  const svg = s('svg', { viewBox: `0 0 ${W} ${H}`, class: 'k-svg', role: 'group', 'aria-label': 'Entity relationship graph' });
  const defs = s('defs', {});
  defs.append(arrowMarker('k-arrow', '#7e8da5'), arrowMarker('k-arrow-lit', '#e9eef6'));
  svg.append(defs);
  const scene = s('g', {});
  svg.append(scene);

  const litSet = view.lit?.ids;
  const edgeLit = articles => litSet ? articles?.some(a => litSet.has(a)) : null;
  const labelEls = new Map(); // id -> its label text element, for hover reveal

  // untyped edges first (quiet), then typed (directed)
  const untypedLayer = s('g', { class: 'k-untyped' });
  for (const e of untyped) {
    const a = points.get(e.a), b = points.get(e.b);
    if (!a || !b) continue;
    untypedLayer.append(s('line', { x1: a.x, y1: a.y, x2: b.x, y2: b.y,
      class: 'k-edge-untyped' + stateClass(edgeLit(e.articles)), 'stroke-width': 0.6 + e.npmi * 1.6 }));
  }
  scene.append(untypedLayer);

  const typedLayer = s('g', { class: 'k-typed' });
  const edgeLabelLayer = s('g', { class: 'k-edge-labels' });
  for (const e of typed) {
    const a = points.get(e.subject), b = points.get(e.object);
    if (!a || !b) continue;
    const lit = edgeLit(e.articles);
    const rb = rOf(shown.find(n => n.id === e.object));
    const end = shorten2(a, b, rb + 6);
    const line = s('line', { x1: a.x, y1: a.y, x2: end.x, y2: end.y,
      class: 'k-edge-typed' + stateClass(lit) + (e.negated ? ' neg' : ''),
      'marker-end': `url(#${lit ? 'k-arrow-lit' : 'k-arrow'})`,
      tabindex: 0, role: 'button', 'aria-label': `${nameOf(shown, e.subject)} ${PREDICATE_LABEL[e.predicate]} ${nameOf(shown, e.object)}` });
    const open = () => openEdge(evidencePanel, { kind: 'typed', e }, view, ctx);
    line.addEventListener('click', open);
    line.addEventListener('keydown', ev => { if (ev.key === 'Enter' || ev.key === ' ') { ev.preventDefault(); open(); } });
    // predicate label on hover/focus (and kept on for a sparse graph)
    const mx = (a.x + end.x) / 2, my = (a.y + end.y) / 2;
    const persistent = Math.hypot(b.x - a.x, b.y - a.y) > 96 && typed.length < 70;
    const label = s('text', { x: mx, y: my - 2, class: 'k-edge-label' + stateClass(lit) + (persistent ? '' : ' hover'), 'text-anchor': 'middle' },
      (e.negated ? 'not ' : '') + (PREDICATE_LABEL[e.predicate] || e.predicate));
    edgeLabelLayer.append(label);
    const show = on => label.classList.toggle('on', on);
    line.addEventListener('pointerenter', () => show(true));
    line.addEventListener('pointerleave', () => show(false));
    line.addEventListener('focus', () => show(true));
    line.addEventListener('blur', () => show(false));
    typedLayer.append(line);
  }
  scene.append(typedLayer, edgeLabelLayer);

  // which labels stay on: the most-in-articles nodes that do not collide
  const nameOn = n => shorten(n.name, 28);
  const names = placeNames(drawn, points, rOf, nameOn, { width: W, height: H - 42 });

  const nodeLayer = s('g', { class: 'k-nodes' });
  for (const n of drawn) {
    const p = points.get(n.id);
    if (!p) continue;
    const r = rOf(n);
    const lit = litSet ? overlaps(n, litSet) : null;
    const selected = state.selection?.kind === 'entity' && state.selection.id === n.id;
    const g = s('g', { 'data-id': n.id, class: 'k-node' + stateClass(lit) + (selected ? ' sel' : ''), transform: `translate(${p.x} ${p.y})`,
      tabindex: 0, role: 'button', 'aria-label': `${n.name}, ${typeName(n.type)}, in ${plural(n.articles, 'article')}` });
    g.append(diamond(r, ENTITY_TYPES[n.type] || '#8a97ab', false));
    const label = s('text', { class: 'k-node-label' + (names.has(n.id) ? '' : ' small'), x: names.get(n.id)?.x ?? 0, y: names.get(n.id)?.y ?? r + 12, 'text-anchor': names.get(n.id)?.anchor ?? 'middle' }, nameOn(n));
    g.append(label);
    labelEls.set(n.id, label);
    const act = () => { select('entity', n.id); evidencePanel.hidden = true; };
    g.addEventListener('click', act);
    g.addEventListener('keydown', ev => { if (ev.key === 'Enter' || ev.key === ' ') { ev.preventDefault(); act(); } });
    // reveal this node's and its neighbours' names on hover
    const hover = on => { label.classList.toggle('show', on); (adj.get(n.id) || []).forEach(id => labelEls.get(id)?.classList.toggle('show', on)); };
    g.addEventListener('pointerenter', () => hover(true));
    g.addEventListener('pointerleave', () => hover(false));
    nodeLayer.append(g);
  }
  scene.append(nodeLayer);

  const more = pairs.length && pairs.length !== all.length
    ? h('button.btn.k-pairs', { onclick: () => { view.pairs = !view.pairs; view.redraw(); } }, view.pairs ? 'Leave out separate pairs' : `Show ${plural(pairs.length, 'separate pair')}`) : null;
  view._cleanupZoom?.();
  const zoom = enableZoom(svg, scene, W, H, view);
  view._cleanupZoom = zoom.stop;
  wrap.replaceChildren(...[svg, zoomHint(), zoom.buttons, more].filter(Boolean));
  ctx.after(() => view._cleanupZoom?.());

  view.redraw = () => drawGraph(wrap, evidencePanel, data, view, ctx);
}

// Connected components of the shown nodes over the adjacency.
function components(nodes, adj) {
  const seen = new Set(), out = [];
  for (const n of nodes) {
    if (seen.has(n.id)) continue;
    const stack = [n.id], group = [];
    seen.add(n.id);
    while (stack.length) {
      const id = stack.pop();
      group.push(id);
      for (const nb of (adj.get(id) || [])) if (!seen.has(nb)) { seen.add(nb); stack.push(nb); }
    }
    out.push(group);
  }
  return out;
}

// Ego mode: the chosen entity on the left, its neighbours in columns by
// predicate (typed relations) and one quiet column for "mentioned together".
function drawEgo(wrap, evidencePanel, data, view, ctx) {
  const centre = data.center;
  const byId = new Map(data.nodes.map(n => [n.id, n]));
  const neighbourOf = e => (e.subject === centre.id ? e.object : e.subject);

  // group typed relations by predicate; keep direction for the arrow
  const groups = new Map(); // predicate -> [{ node, rel }]
  for (const e of (data.typed || [])) {
    const other = byId.get(neighbourOf(e));
    if (!other || !view.types.has(other.type)) continue;
    (groups.get(e.predicate) ?? groups.set(e.predicate, []).get(e.predicate)).push({ node: other, rel: e, out: e.subject === centre.id });
  }
  const untyped = (data.untyped || []).map(e => byId.get(e.a === centre.id ? e.b : e.a)).filter(n => n && view.types.has(n.type));

  const CAP = 22; // most neighbours to show in one column; the header keeps the full count
  const byArticles = (a, b) => (b.node.articles || 0) - (a.node.articles || 0);
  const columns = [...groups.entries()].sort((a, b) => b[1].length - a[1].length)
    .map(([pred, list]) => ({ label: PREDICATE_LABEL[pred] || pred, total: list.length, items: [...list].sort(byArticles).slice(0, CAP), predicate: pred }));
  if (untyped.length) {
    const items = untyped.map(node => ({ node, rel: null })).sort(byArticles);
    columns.push({ label: 'mentioned together', total: untyped.length, items: items.slice(0, CAP), untyped: true });
  }

  const colW = 230, firstCol = 300;
  const span = firstCol + Math.max(0, columns.length - 1) * colW + 150; // centre to the last label
  const W = Math.max(760, span + 120);
  const ox = Math.max(0, (W - span) / 2 - 40); // centre the drawing in the stage
  const tallest = Math.max(1, ...columns.map(c => c.items.length));
  const H = Math.max(560, 90 + tallest * 30);
  const svg = s('svg', { viewBox: `0 0 ${W} ${H}`, class: 'k-svg', role: 'group', 'aria-label': `Neighbourhood of ${centre.name}` });
  const defs = s('defs', {}); defs.append(arrowMarker('k-arrow', '#7e8da5')); svg.append(defs);
  const scene = s('g', {}); svg.append(scene);

  const cx = 120 + ox, cy = H / 2;
  const litSet = view.lit?.ids;

  // edges and neighbour nodes, column by column
  columns.forEach((col, ci) => {
    const x = firstCol + ci * colW + ox;
    const n = col.items.length;
    const top = 70, usable = H - 140;
    scene.append(s('text', { x, y: 44, class: 'k-col-head', 'text-anchor': 'middle' }, `${col.label}  ·  ${col.total > n ? `${n} of ${col.total}` : n}`));
    col.items.forEach((item, i) => {
      const y = n === 1 ? cy : top + (usable * i) / (n - 1);
      const lit = item.rel ? (litSet ? item.rel.articles?.some(a => litSet.has(a)) : null) : null;
      const line = s('line', { x1: cx + 14, y1: cy, x2: x - 14, y2: y,
        class: (col.untyped ? 'k-edge-untyped' : 'k-edge-typed') + stateClass(lit) + (item.rel?.negated ? ' neg' : ''),
        'marker-end': col.untyped ? null : 'url(#k-arrow)' });
      if (item.rel) {
        const open = () => openEdge(evidencePanel, { e: item.rel }, view, ctx);
        line.setAttribute('tabindex', '0'); line.setAttribute('role', 'button');
        const [one, other] = item.out ? [centre, item.node] : [item.node, centre];
        line.setAttribute('aria-label', `${one.name} ${col.label} ${other.name}`);
        line.addEventListener('click', open);
        line.addEventListener('keydown', ev => { if (ev.key === 'Enter' || ev.key === ' ') { ev.preventDefault(); open(); } });
      }
      scene.append(line);
      const g = s('g', { 'data-id': item.node.id, class: 'k-node' + (state.selection?.kind === 'entity' && state.selection.id === item.node.id ? ' sel' : ''), transform: `translate(${x} ${y})`, tabindex: 0, role: 'button', 'aria-label': `${item.node.name}, ${typeName(item.node.type)}` });
      g.append(diamond(7, ENTITY_TYPES[item.node.type] || '#8a97ab', false));
      g.append(s('text', { class: 'k-node-label', x: 12, y: 4, 'text-anchor': 'start' }, shorten(item.node.name, 24)));
      const act = () => { select('entity', item.node.id); evidencePanel.hidden = true; };
      g.addEventListener('click', act);
      g.addEventListener('keydown', ev => { if (ev.key === 'Enter' || ev.key === ' ') { ev.preventDefault(); act(); } });
      scene.append(g);
    });
  });

  // the centre, drawn last so it sits on top
  const cg = s('g', { class: 'k-node sel', transform: `translate(${cx} ${cy})` });
  cg.append(diamond(16, ENTITY_TYPES[centre.type] || '#8a97ab', true));
  cg.append(s('text', { class: 'k-node-label', x: 0, y: 32, 'text-anchor': 'middle' }, shorten(centre.name, 22)));
  scene.append(cg);

  if (!columns.length) {
    scene.append(s('text', { x: cx, y: cy + 56, class: 'k-ego-empty', 'text-anchor': 'middle' },
      data.empty_note || 'This entity is never named with another in the corpus.'));
  }

  view._cleanupZoom?.();
  const zoom = enableZoom(svg, scene, W, H, view);
  view._cleanupZoom = zoom.stop;
  wrap.replaceChildren(svg, h('div.k-hint.quiet', columns.length
    ? 'One column for each relation, and one for what is only named with it. Click a line with an arrow for its sentences, a name to open it.'
    : 'Nothing to connect it to yet.'), zoom.buttons);
  ctx.after(() => view._cleanupZoom?.());
  view.redraw = () => drawEgo(wrap, evidencePanel, data, view, ctx);
}

/** A point is lit when a lit article names it, whether or not a relation was read there. */
function overlaps(node, litSet) { return Boolean(node.article_ids?.some(id => litSet.has(id))); }

function nameOf(nodes, id) { return (nodes.find(n => n.id === id) || {}).name || `#${id}`; }
function stateClass(lit) { return lit == null ? '' : (lit ? ' lit' : ' dim'); }

function diamond(r, color, center) {
  const d = `M0 ${-r} L ${r} 0 L 0 ${r} L ${-r} 0 Z`;
  return s('path', { d, fill: color, class: 'k-diamond' + (center ? ' center' : ''), stroke: center ? '#e9eef6' : 'none', 'stroke-width': center ? 2 : 0 });
}

function arrowMarker(id, color) {
  const m = s('marker', { id, viewBox: '0 0 10 10', refX: 9, refY: 5, markerWidth: 7, markerHeight: 7, orient: 'auto-start-reverse' });
  m.append(s('path', { d: 'M0 0 L10 5 L0 10 z', fill: color }));
  return m;
}

function shorten2(a, b, back) {
  const dx = b.x - a.x, dy = b.y - a.y, len = Math.hypot(dx, dy) || 1;
  return { x: b.x - (dx / len) * back, y: b.y - (dy / len) * back };
}

function zoomHint() { return h('div.k-hint.quiet', 'Scroll to zoom, drag to move. Click a name to open it, a line with an arrow for its sentences.'); }

/** view.zoom keeps where the picture was moved to, for when it is drawn again. */
function enableZoom(svg, scene, W, H, view) {
  let { scale, tx, ty } = view.zoom ?? { scale: 1, tx: 0, ty: 0 }, dragging = false, moved = 0, lastX = 0, lastY = 0;
  const apply = () => { view.zoom = { scale, tx, ty }; scene.setAttribute('transform', `translate(${tx} ${ty}) scale(${scale})`); svg.classList.toggle('zoomed', scale > 1.55); };
  const zoomBy = (factor, mx = W / 2, my = H / 2) => {
    const next = Math.max(0.4, Math.min(6, scale * factor));
    tx = mx - (mx - tx) * (next / scale); ty = my - (my - ty) * (next / scale);
    scale = next; apply();
  };
  const onWheel = e => {
    e.preventDefault();
    const rect = svg.getBoundingClientRect();
    zoomBy(e.deltaY < 0 ? 1.12 : 0.89, (e.clientX - rect.left) / rect.width * W, (e.clientY - rect.top) / rect.height * H);
  };
  const down = e => { dragging = true; moved = 0; lastX = e.clientX; lastY = e.clientY; svg.classList.add('dragging'); };
  const move = e => { if (!dragging) return; const rect = svg.getBoundingClientRect(); moved += Math.abs(e.clientX - lastX) + Math.abs(e.clientY - lastY); tx += (e.clientX - lastX) / rect.width * W; ty += (e.clientY - lastY) / rect.height * H; lastX = e.clientX; lastY = e.clientY; apply(); };
  const up = () => { dragging = false; svg.classList.remove('dragging'); };
  svg.addEventListener('wheel', onWheel, { passive: false });
  svg.addEventListener('pointerdown', down);
  addEventListener('pointermove', move);
  addEventListener('pointerup', up);
  svg.addEventListener('click', e => { if (moved > 5) e.stopPropagation(); }, { capture: true }); // the end of a drag opens nothing
  if (view.zoom) apply();
  const button = (text, label, factor) => h('button.btn.icon', { type: 'button', title: label, 'aria-label': label, onclick: () => zoomBy(factor) }, text);
  return {
    buttons: h('div.k-zoom', { role: 'group', 'aria-label': 'Zoom' }, button('+', 'Zoom in', 1.5), button('−', 'Zoom out', 1 / 1.5)),
    stop() { removeEventListener('pointermove', move); removeEventListener('pointerup', up); }
  };
}

// ── edge evidence (shown in the view's side panel) ──

async function openEdge(panel, { e }, view, ctx) {
  panel.hidden = false;
  panel.replaceChildren(h('div.loading'));
  const url = `/api/knowledge/edge?subject=${e.subject}&object=${e.object}&predicate=${e.predicate}`;
  const ev = await get(url).catch(err => { toast(err.message, true); return null; });
  if (!ev || ctx.signal.aborted) return;
  const litArticles = ev.articles || [];
  panel.replaceChildren(
    h('div.k-ev-head',
      h('h3', h('span.k-ev-triple',
        thing('entity', ev.subject.id, ev.subject.name, ENTITY_TYPES[ev.subject.type]),
        h('em', (ev.negated ? 'not ' : '') + (PREDICATE_LABEL[ev.predicate] || ev.predicate)),
        thing('entity', ev.object.id, ev.object.name, ENTITY_TYPES[ev.object.type]))),
      closeButton(panel)),
    h('p.quiet', `${plural(ev.sentences.length, 'sentence')} · ${plural(litArticles.length, 'article')}`),
    h('button.btn', { onclick: () => focus(litArticles, `${ev.subject.name} ${PREDICATE_LABEL[ev.predicate] || ev.predicate} ${ev.object.name}`) }, 'Light up these articles'),
    h('ul.k-sentences', ev.sentences.map(sent => h('li',
      h('p.k-sentence', ...markSentence(sent.text, [sent.subject, sent.object])),
      h('div.k-sentence-foot', thing('article', sent.article, articleLabel(sent.article)), sent.negated && h('span.k-neg', 'negated'))))));
}

function closeButton(panel) {
  return h('button.btn.bare.icon', { 'aria-label': 'Close evidence', onclick: () => { panel.hidden = true; panel.replaceChildren(); } }, '×');
}

function articleLabel(id) { return titles.get(id) || `Article ${id}`; }

// Build a sentence with the two mentions marked, from their {surface, at}.
function markSentence(text, spans) {
  if (!text) return ['(sentence not available)'];
  const marks = spans.filter(Boolean).filter(s => Number.isInteger(s.at) && s.surface)
    .map(s => ({ start: s.at, end: s.at + s.surface.length }))
    .sort((a, b) => a.start - b.start);
  const out = [];
  let cursor = 0;
  for (const m of marks) {
    if (m.start < cursor) continue;
    if (m.start > cursor) out.push(text.slice(cursor, m.start));
    out.push(h('mark.k-mark', text.slice(m.start, m.end)));
    cursor = m.end;
  }
  out.push(text.slice(cursor));
  return out;
}

// ── Relations tab ──

async function relationsTab(view, ctx) {
  const { stageEl, controls } = view;
  controls.append(h('div.k-row', predicateSelect(view, () => view.rerender()), evidenceSlider(view, () => view.rerender())));
  const filter = h('input.field', { type: 'search', placeholder: 'Filter by name\u2026', 'aria-label': 'Filter relations' });
  controls.append(filter);

  const wrap = h('div.k-relations');
  stageEl.append(wrap);
  let shownRows = []; // [element, relation]
  const data = await loading(wrap, get(`/api/knowledge/relations?predicate=${encodeURIComponent(view.predicate)}&limit=2000`), () => view.rerender()).catch(() => null);
  if (!data || ctx.signal.aborted || !wrap.isConnected) return;

  const rows = data.relations.filter(r => r.evidence >= view.minEvidence);
  const byPred = {};
  for (const r of rows) (byPred[r.predicate] ??= []).push(r);

  const render = term => {
    const q = term.trim().toLowerCase();
    wrap.replaceChildren();
    shownRows = [];
    let any = false;
    for (const [pred, list] of Object.entries(byPred)) {
      const matched = q ? list.filter(r => `${r.subject_name} ${r.object_name}`.toLowerCase().includes(q)) : list;
      if (!matched.length) continue;
      any = true;
      wrap.append(h('section.k-rel-group',
        h('h3.k-rel-title', h('span', PREDICATE_LABEL[pred] || pred), h('small.quiet', plural(matched.length, 'relation'))),
        h('ul.k-rel-list', matched.slice(0, 400).map(r => { const row = relationRow(r, view, ctx); shownRows.push([row, r]); return row; }))));
    }
    if (!any) wrap.append(h('div.empty', h('p', 'No relations match.')));
  };
  render('');
  filter.addEventListener('input', () => render(filter.value));
  view.redraw = () => {
    const lit = view.lit?.ids;
    for (const [row, r] of shownRows) {
      const on = lit && r.articles?.some(a => lit.has(a));
      row.classList.toggle('lit', !!on);
      row.classList.toggle('dim', !!lit && !on);
    }
  };
}

function relationRow(r, view, ctx) {
  const litSet = view.lit?.ids;
  const lit = litSet ? r.articles?.some(a => litSet.has(a)) : null;
  return h('li.k-rel' + stateClass(lit),
    thing('entity', r.subject, r.subject_name, ENTITY_TYPES[r.subject_type]),
    h('em.k-rel-pred', (r.negated ? 'not ' : '') + (PREDICATE_LABEL[r.predicate] || r.predicate)),
    thing('entity', r.object, r.object_name, ENTITY_TYPES[r.object_type]),
    h('button.btn.bare.k-rel-ev', { title: 'Show the sentences', onclick: ev => showRelationEvidence(ev.currentTarget, r, ctx) }, plural(r.evidence, 'article')));
}

async function showRelationEvidence(button, r, ctx) {
  const existing = button.closest('li').querySelector('.k-rel-evidence');
  if (existing) { existing.remove(); return; }
  const box = h('div.k-rel-evidence', h('div.loading'));
  button.closest('li').append(box);
  const ev = await get(`/api/knowledge/edge?subject=${r.subject}&object=${r.object}&predicate=${r.predicate}`).catch(() => null);
  if (!ev || ctx.signal.aborted) return;
  box.replaceChildren(
    h('button.btn.bare', { onclick: () => focus(ev.articles, `${r.subject_name} ${PREDICATE_LABEL[r.predicate] || r.predicate} ${r.object_name}`) }, 'Light up these articles'),
    h('ul.k-sentences', ev.sentences.map(sent => h('li',
      h('p.k-sentence', ...markSentence(sent.text, [sent.subject, sent.object])),
      thing('article', sent.article, articleLabel(sent.article))))));
}

// ── Leads tab ──

async function leadsTab(view, ctx) {
  const wrap = h('div.k-leads');
  view.stageEl.append(h('div.page',
    h('header', h('h2', 'Leads'),
      h('p', 'Two things from different topics that no article names together, though each is named with the same third thing. Read A, B, C: A is tied to B in one article, B to C in another, so A and C may be worth connecting (Swanson\u2019s ABC model). ',
        h('strong', 'These are leads to look into, not findings.'))),
    wrap));
  const data = await loading(wrap, get('/api/knowledge/leads', { keep: true }), () => view.rerender()).catch(() => null);
  if (!data || ctx.signal.aborted || !wrap.isConnected) return;
  if (!data.leads.length) { wrap.append(h('div.empty', h('p', 'No leads once pairs that share an article, hubs and synonyms are set aside.'))); return; }
  wrap.append(h('p.quiet.k-leads-count', `${plural(data.leads.length, 'lead')}, the sharpest first. What joins them is in eight articles at most: Down syndrome would join everything. The numbers are the articles that name both: press one to light them up.`));
  wrap.append(h('ol.k-lead-list', data.leads.map(lead => leadRow(lead))));
}

function leadRow(lead) {
  const end = (n, cls) => h(`span.k-lead-end.${cls}`, mark('entity', ENTITY_TYPES[n.type] || '#8a97ab'),
    h('button.thing', { onclick: () => select('entity', n.id) }, n.name));
  const arm = (ids, label, name) => h('button.k-arm', { title: `Light up the ${label} articles`, 'aria-label': `${plural(ids.length, 'article')}, ${name}: light up`,
    onclick: () => focus(ids, name) }, `${count(ids.length)}`);
  const via = lead.via.map(v => h('span.k-via-item',
    arm(v.ab, 'A\u2013B', `${lead.a.name} + ${v.entity.name}`),
    thing('entity', v.entity.id, v.entity.name, ENTITY_TYPES[v.entity.type]),
    arm(v.bc, 'B\u2013C', `${v.entity.name} + ${lead.c.name}`)));
  return h('li.k-lead',
    h('div.k-lead-ends', end(lead.a, 'a'), h('span.k-lead-arrow', '\u21e2'), end(lead.c, 'c')),
    h('div.k-lead-via', h('span.quiet', 'through'), ...via));
}

// ── Matrix tab (Vega heatmap) ──

async function matrixTab(view, ctx) {
  const { stageEl, controls } = view;
  view.matrixRows ??= 'chemical';
  view.matrixCols ??= 'disease';
  const typeOptions = (view.meta.types || []).map(t => t.type);
  const pick = (label, value, set) => {
    const sel = h('select.field', { 'aria-label': label, onchange: e => { set(e.target.value); view.rerender(); } },
      typeOptions.map(t => h('option', { value: t }, typeName(t))));
    sel.value = value; return h('label.k-field', h('span.quiet', label), sel);
  };
  controls.append(h('div.k-row',
    pick('Rows', view.matrixRows, v => view.matrixRows = v),
    pick('Columns', view.matrixCols, v => view.matrixCols = v)));

  const wrap = h('div.k-matrix');
  const evidence = h('aside.k-evidence', { hidden: true });
  stageEl.append(h('div.k-graph-shell', wrap, evidence));
  const small = wrap.clientWidth < 600; // then there is room for a few names only
  const data = await loading(wrap, get(`/api/knowledge/matrix?rows=${view.matrixRows}&cols=${view.matrixCols}&n=${small ? 6 : 14}`), () => view.rerender()).catch(() => null);
  if (!data || ctx.signal.aborted || !wrap.isConnected) return;
  if (!data.cells.length) { wrap.replaceChildren(h('div.empty', h('p', 'No relations between these two types. Try another pair.'))); return; }

  const rowName = Object.fromEntries(data.rows.map(r => [r.id, r.name]));
  const colName = Object.fromEntries(data.cols.map(c => [c.id, c.name]));
  const cellAt = new Map(data.cells.map(c => [`${c.row}-${c.col}`, c]));
  // The full grid, so the heatmap's blocks and its gaps both show.
  const values = [];
  for (const r of data.rows) {
    for (const c of data.cols) {
      const cell = cellAt.get(`${r.id}-${c.id}`);
      values.push({ row: rowName[r.id], col: colName[c.id], value: cell ? cell.value : 0,
        typed: !!(cell && cell.typed), articles: cell ? cell.articles : [], predicate: cell && cell.predicate,
        kind: cell ? (cell.predicate ? (PREDICATE_LABEL[cell.predicate] || cell.predicate) : 'mentioned together') : 'no shared article',
        rowId: r.id, colId: c.id });
    }
  }
  const cols = data.cols.map(c => c.name), rows = data.rows.map(r => r.name);

  const { draw, RAMP } = await import('../charts.js');
  const base = {
    x: { field: 'col', type: 'nominal', title: null, sort: cols, scale: { domain: cols }, axis: { labelAngle: -35, labelLimit: small ? 84 : 118, orient: 'top', labelAlign: 'left' } },
    y: { field: 'row', type: 'nominal', title: null, sort: rows, scale: { domain: rows }, axis: { labelLimit: small ? 110 : 150 } }
  };
  const spec = {
    width: 'container', height: Math.max(220, rows.length * 28),
    autosize: { type: 'fit', contains: 'padding' }, padding: 5,
    data: { values },
    layer: [
      { mark: { type: 'rect', cursor: 'pointer' },
        encoding: { ...base,
          color: { field: 'value', type: 'quantitative', title: 'shared articles', scale: { range: ['#0c1420', ...RAMP], domainMin: 0 }, legend: { orient: 'bottom', direction: 'horizontal', gradientLength: 140 } },
          stroke: { condition: { test: 'datum.typed', value: '#f0b63a' }, value: '#0b1018' },
          strokeWidth: { condition: { test: 'datum.typed', value: 1.5 }, value: 0.5 },
          tooltip: [{ field: 'row', title: typeName(view.matrixRows) }, { field: 'col', title: typeName(view.matrixCols) },
            { field: 'kind', title: 'relation' }, { field: 'value', title: 'shared articles' }] } },
      { transform: [{ filter: 'datum.value > 0' }], mark: { type: 'text', fontSize: 10 },
        encoding: { ...base,
          text: { field: 'value', type: 'quantitative' },
          // dark numerals on the brightest cells, light on the dim ones
          color: { condition: { test: 'datum.value >= 4', value: '#0b1018' }, value: '#c9d6ea' } } }
    ]
  };
  const note = h('p.quiet.k-matrix-note', 'Each cell counts the articles that name both. A gold border marks a pair that also has a typed relation. Click a cell for its articles.');
  const host = h('div');
  wrap.replaceChildren(note, host);
  const chart = await draw(host, spec, { click: datum => { if (datum.rowId) openCell(evidence, datum, ctx); } });
  ctx.after(chart.stop);
  view.redraw = () => {};
}

async function openCell(panel, datum, ctx) {
  panel.hidden = false;
  const articles = datum.articles || [];
  // a typed relation: show its sentences; otherwise the shared articles the cell counts
  let typed = null;
  if (datum.predicate) typed = await get(`/api/knowledge/edge?subject=${datum.rowId}&object=${datum.colId}&predicate=${datum.predicate}`).catch(() => null);
  if (ctx.signal.aborted) return;
  panel.replaceChildren(...[
    h('div.k-ev-head', h('h3', `${datum.row} \u00b7 ${datum.col}`), closeButton(panel)),
    h('p.quiet', datum.kind + (articles.length ? ` \u00b7 ${plural(articles.length, 'shared article')}` : '')),
    articles.length ? h('button.btn', { onclick: () => focus(articles, `${datum.row} + ${datum.col}`) }, 'Light up these articles') : null,
    typed && typed.sentences ? h('ul.k-sentences', typed.sentences.map(sent => h('li',
      h('p.k-sentence', ...markSentence(sent.text, [sent.subject, sent.object])),
      thing('article', sent.article, articleLabel(sent.article))))) : null,
    !typed && articles.length ? h('ul.k-sentences', articles.map(a => h('li', thing('article', a, articleLabel(a))))) : null,
    !articles.length ? h('p.quiet', 'No shared articles.') : null].filter(Boolean));
}
