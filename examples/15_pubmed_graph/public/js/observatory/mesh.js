// The MeSH headings as an icicle: each column is a level, and a click on a
// heading fills the chart with what is below it. Full Vega.
import { h, thing } from '../ui.js';
import { select } from '../bus.js';
import { RAMP } from '../charts.js';
import { VEGA, INK, DARK_INK, DIM, lighten, light, count, plural, capital, list } from './parts.js';

const HIGH = 580, SHADES = RAMP.slice(0, 6);
const columns = width => width < 560 ? 2 : width < 900 ? 3 : 4;
let at = 'all'; // the heading that fills the chart; kept when the chart is drawn again

const rows = ({ mesh }) => ({ nodes: mesh.filter(n => n.depth).map(n => ({ ...n, count: n.articles.length })) });
const goal = (nodes, id) => { const node = nodes.get(id) || nodes.get('all'); return { d0: node.depth, y0: node.from, y1: node.to }; };

/** Moves the chart to a heading. */
function travel(view, nodes, id, signal) {
  const to = goal(nodes, id), from = { d0: view.signal('d0'), y0: view.signal('y0'), y1: view.signal('y1') };
  const set = part => { for (const key of Object.keys(to)) view.signal(key, from[key] + (to[key] - from[key]) * part); return view.runAsync(); };
  if (matchMedia('(prefers-reduced-motion: reduce)').matches) return set(1);
  const start = performance.now();
  const step = now => {
    if (signal.stopped) return;
    const part = Math.min(1, (now - start) / 420);
    set(1 - (1 - part) ** 3);
    if (part < 1) requestAnimationFrame(step);
  };
  requestAnimationFrame(step);
}

export default {
  name: 'mesh', index: 'MeSH headings', source: 'charts',
  title: 'Under which headings are the articles filed?',
  about: 'Columns go from general to specific. The number and the brightness are the articles filed under a heading or anything below it, each counted once. An article has several headings, so what is below adds up to more than what is above; a heading’s height is only its share among those beside it. Select a heading to look inside.',
  empty: ({ mesh }) => mesh.length < 2,
  says({ mesh }) {
    const all = mesh[0], top = mesh.filter(n => n.depth === 1).toSorted((a, b) => b.articles.length - a.articles.length);
    const own = mesh.filter(n => n.tag).length;
    return [`The ${count(all.articles.length)} articles use ${count(own)} headings. ${capital(list(top.slice(0, 3).map(n => `${n.name.toLowerCase()} (${n.articles.length})`)))} hold the most articles.`];
  },
  controls(data, { redraw, chart }) {
    const nodes = new Map(data.mesh.map(n => [n.id, n]));
    if (!nodes.has(at)) at = 'all';
    const bar = h('nav.crumbs', { 'aria-label': 'Place in the headings' });
    const paint = () => {
      const path = []; for (let node = nodes.get(at); node; node = nodes.get(node.up)) path.unshift(node);
      const here = path.at(-1);
      bar.replaceChildren(...path.flatMap((node, i) => [...(i ? [h('span', { 'aria-hidden': 'true' }, '›')] : []),
        node === here ? h('strong', node.name) : h('button.link', { type: 'button', onclick: () => go(node.id) }, node.name)]),
        ...(here.depth ? [h('button.link.lit', { type: 'button', onclick: () => light(here.articles, here.name) }, `Light up its ${plural(here.articles.length, 'article')}`)] : []));
    };
    const go = id => { at = id; paint(); const live = chart(); if (live) travel(live.view, nodes, id, live); else redraw(); };
    this.go = go;
    paint();
    return bar;
  },
  spec({ data, width }) {
    const shown = columns(width), { nodes } = rows(data), all = new Map(data.mesh.map(n => [n.id, n])), to = goal(all, at);
    const y = field => `(datum.${field} - y0) / (y1 - y0) * height`;
    const x = '(datum.depth - 1 - d0) * column';
    const ink = 'datum.on && datum.count >= 15';
    return {
      $schema: VEGA, width, height: HIGH, padding: 0, autosize: 'none',
      signals: [{ name: 'd0', value: to.d0 }, { name: 'y0', value: to.y0 }, { name: 'y1', value: to.y1 }, { name: 'column', update: `width / ${shown}` }],
      data: [{ name: 'nodes', values: lighten(nodes) }, { name: 'shown', source: 'nodes', transform: [
        { type: 'formula', as: 'top', expr: y('from') }, { type: 'formula', as: 'end', expr: y('to') }, { type: 'formula', as: 'left', expr: x },
        { type: 'filter', expr: `datum.left > -column && datum.left < width - 1 && datum.end > 0 && datum.top < height && datum.end - datum.top > .6` },
        { type: 'formula', as: 'tall', expr: 'min(datum.end, height) - max(datum.top, 0)' }] },
      { name: 'named', source: 'shown', transform: [{ type: 'filter', expr: 'datum.tall > 16' }] }],
      scales: [{ name: 'fill', type: 'threshold', domain: [2, 5, 15, 40, 80], range: SHADES }],
      marks: [
        { type: 'rect', name: 'cell', from: { data: 'shown' }, encode: {
          enter: { cursor: { value: 'pointer' }, cornerRadius: { signal: 'datum.tall > 8 ? 3 : 0' }, tooltip: { signal: "{title: datum.name, 'Articles': datum.count, 'of them lit': datum.lit, 'Headings right below': datum.children}" } },
          update: { x: { field: 'left' }, x2: { signal: 'datum.left + column - 2' }, y: { signal: 'max(datum.top, 0)' }, y2: { signal: 'max(datum.top, 0) + max(datum.tall - (datum.tall > 5 ? 2 : .4), .6)' },
            fill: { scale: 'fill', field: 'count' }, opacity: [{ test: 'datum.on', value: 1 }, { value: DIM }], stroke: { value: null } },
          hover: { stroke: { value: INK }, strokeWidth: { value: 1.5 } } } },
        { type: 'text', interactive: false, from: { data: 'named' }, encode: {
          enter: { fontSize: { value: 12.5 }, baseline: { value: 'middle' } },
          update: { x: { signal: 'max(datum.left, 0) + 9' }, y: { signal: 'max(datum.top, 0) + min(datum.tall / 2, 16)' }, text: { field: 'name' }, limit: { signal: 'column - 52' }, fontWeight: { signal: 'datum.tall > 40 ? 600 : 400' },
            fill: [{ test: ink, value: DARK_INK }, { value: INK }], opacity: [{ test: 'datum.on', value: 1 }, { value: .5 }] } } },
        { type: 'text', interactive: false, from: { data: 'named' }, encode: {
          enter: { fontSize: { value: 12.5 }, baseline: { value: 'middle' }, align: { value: 'right' } },
          update: { x: { signal: 'datum.left + column - 11' }, y: { signal: 'max(datum.top, 0) + min(datum.tall / 2, 16)' }, text: { field: 'count' },
            fill: [{ test: ink, value: DARK_INK }, { value: INK }], opacity: [{ test: 'datum.on', value: 1 }, { value: .5 }] } } }
      ]
    };
  },
  datasets: ({ data }) => rows(data),
  click(d) {
    if (!d.id) return;
    if (d.children) this.go(d.id);
    else if (d.tag) { select('tag', d.tag); light(d.articles, d.name); }
  },
  table: ({ mesh }) => ({ head: ['Level', 'Heading', 'Articles'], rows: mesh.filter(n => n.depth && n.articles.length > 1)
    .map(n => [n.depth, n.tag ? thing('tag', n.tag, n.name) : n.name, n.articles.length]), note: 'Headings with at least two articles, each below the one it belongs to.' })
};
