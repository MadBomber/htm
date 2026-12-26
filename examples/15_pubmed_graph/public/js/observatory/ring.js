// Entities around a ring, grouped by type; a line for two that articles name
// together, bundled with others that go the same way. Full Vega.
import { h, thing, ENTITY_TYPES, typeName } from '../ui.js';
import { VEGA, INK, INK2, DIM, lighten, light, open, fit, capital, count, plural, list } from './parts.js';

const TYPES = Object.keys(ENTITY_TYPES);
const color = type => ENTITY_TYPES[type] || '#8a97ab';

const measures = width => { const room = width < 560 ? 92 : 196, size = Math.min(width, 860); return { room, size, radius: size / 2 - room }; };

/** As many as have room for a name: the ones in most articles, with a line between them. */
function chosen({ ring }, width) {
  const most = Math.floor(2 * Math.PI * (measures(width).radius + 13) / 14.5) - 9;
  const kept = new Set(ring.nodes.toSorted((a, b) => b.articles.length - a.articles.length).slice(0, most).map(n => n.id));
  const links = ring.links.filter(l => kept.has(l.a) && kept.has(l.b)), tied = new Set(links.flatMap(l => [l.a, l.b]));
  return { nodes: ring.nodes.filter(n => tied.has(n.id)).toSorted((a, b) => TYPES.indexOf(a.type) - TYPES.indexOf(b.type) || b.articles.length - a.articles.length), links };
}

/** Where all goes: angles in radians from the top, clockwise. */
export function layout(ring, width) {
  const { nodes, links } = chosen({ ring }, width), small = width < 560;
  const { room, size, radius } = measures(width);
  const groups = [...new Set(nodes.map(n => n.type))], gap = 1.1, slots = nodes.length + groups.length * gap, turn = 2 * Math.PI / slots;
  const at = (angle, r) => [Math.sin(angle) * r, -Math.cos(angle) * r];
  const place = new Map(), arcs = [];
  let slot = gap / 2;
  for (const type of groups) {
    const own = nodes.filter(n => n.type === type), from = slot;
    for (const node of own) { place.set(node.id, (slot + .5) * turn); slot += 1; }
    arcs.push({ type, name: capital(typeName(type)), from: from * turn, to: slot * turn, middle: (from + slot) / 2 * turn, articles: [...new Set(own.flatMap(n => n.articles))] });
    slot += gap;
  }
  const middle = new Map(arcs.map(a => [a.type, a.middle])), type = new Map(nodes.map(n => [n.id, n])), near = new Map(nodes.map(n => [n.id, [n.id]]));
  for (const { a, b } of links) { near.get(a).push(b); near.get(b).push(a); }
  return {
    size, radius, high: 2 * radius + (small ? 2 * room : 2 * 190), arcs,
    nodes: nodes.map(n => {
      const angle = place.get(n.id), [x, y] = at(angle, radius + 13), left = angle > Math.PI;
      return { ...n, angle, x, y, left, turn: angle * 180 / Math.PI + (left ? 90 : -90), text: fit(n.name, room - 18, small ? 10.5 : 12), near: near.get(n.id), count: n.articles.length };
    }),
    links: links.map(l => {
      const [one, other] = [type.get(l.a), type.get(l.b)], ends = [place.get(l.a), place.get(l.b)], same = one.type === other.type;
      const way = same ? [at(ends[0], radius), at((ends[0] + ends[1]) / 2, radius * .55), at(ends[1], radius)]
        : [at(ends[0], radius), at(middle.get(one.type), radius * .5), [0, 0], at(middle.get(other.type), radius * .5), at(ends[1], radius)];
      return { ...l, count: l.articles.length, one: one.name, other: other.name, way: way.map(([x, y]) => ({ x, y })) };
    })
  };
}

const rows = (data, width) => { const { nodes, links, arcs } = layout(data.ring, width); return { nodes, links, arcs }; };

export default {
  name: 'ring', index: 'Named together', source: 'charts', aside: true,
  title: 'What is studied together?',
  about: 'A line joins two entities that at least two articles both name; the more articles, the thicker. Lines between the same two types run together. Point at a name to see only its lines.',
  empty: ({ ring }) => !ring.links.length,
  says({ ring }) {
    const ties = new Map();
    for (const { a, b } of ring.links) for (const id of [a, b]) ties.set(id, (ties.get(id) || 0) + 1);
    const [most, number] = [...ties].toSorted((x, y) => y[1] - x[1])[0], cross = ring.links.filter(l => ring.nodes.find(n => n.id === l.a).type !== ring.nodes.find(n => n.id === l.b).type).length;
    return [number > 1 ? `${capital(ring.nodes.find(n => n.id === most).name)} has the most partners, ${count(number)}. ` : `${plural(ring.links.length, 'pair')} of entities ${ring.links.length === 1 ? 'is' : 'are'} named together by two articles or more. `,
      cross ? `${count(cross)} of the ${count(ring.links.length)} lines join entities of different types.` : '',
      ring.everywhere.length ? ` ${capital(list(ring.everywhere.map(e => `${e.name} (${e.count} articles)`)))} ${ring.everywhere.length > 1 ? 'are' : 'is'} left out: joined to nearly everything, ${ring.everywhere.length > 1 ? 'they' : 'it'} would hide the rest.` : ''];
  },
  spec({ data, width }) {
    const { size, radius, high, nodes, links, arcs } = layout(data.ring, width), small = width < 560;
    const mine = 'active === datum.a || active === datum.b';
    return {
      $schema: VEGA, width: size, height: high, padding: { left: 0, right: 0, top: 0, bottom: small ? 62 : 0 }, autosize: 'none',
      signals: [
        { name: 'active', value: null, on: [{ events: '@name:pointerover, @dot:pointerover', update: 'datum.id' }, { events: '@name:pointerout, @dot:pointerout', update: 'null' }] },
        { name: 'cx', update: 'width / 2' }, { name: 'cy', update: 'height / 2' }
      ],
      data: [{ name: 'nodes', values: lighten(nodes) }, { name: 'links', values: lighten(links) }, { name: 'arcs', values: lighten(arcs) }],
      scales: [{ name: 'thick', type: 'linear', domain: [2, Math.max(3, ...links.map(l => l.count))], range: [1.2, 5] },
        { name: 'type', type: 'ordinal', domain: arcs.map(a => a.name), range: arcs.map(a => color(a.type)) }],
      marks: [
        { type: 'group', from: { facet: { data: 'links', name: 'way', field: 'way' } }, encode: { enter: { x: { signal: 'cx' }, y: { signal: 'cy' } } }, marks: [
          { type: 'line', interactive: true, from: { data: 'way' }, encode: {
            enter: { interpolate: { value: 'bundle' }, tension: { value: .88 }, x: { field: 'x' }, y: { field: 'y' }, cursor: { value: 'pointer' }, strokeCap: { value: 'round' },
              tooltip: { signal: "{title: parent.one + ' and ' + parent.other, 'Articles naming both': parent.count}" } },
            update: { strokeWidth: { signal: "scale('thick', parent.count)" },
              stroke: [{ test: 'active === parent.a || active === parent.b', value: '#cce3fd' }, { value: '#84b9f3' }],
              strokeOpacity: [{ test: 'active !== null', signal: '(active === parent.a || active === parent.b) ? 1 : .07' }, { test: 'parent.on', value: .5 }, { value: .07 }] },
            hover: { stroke: { value: INK }, strokeOpacity: { value: 1 } } } }] },
        { type: 'arc', from: { data: 'arcs' }, encode: { enter: { x: { signal: 'cx' }, y: { signal: 'cy' }, startAngle: { field: 'from' }, endAngle: { field: 'to' }, innerRadius: { value: radius + 3 }, outerRadius: { value: radius + 7 },
          fill: { scale: 'type', field: 'name' }, tooltip: { field: 'name' } }, update: { opacity: [{ test: 'datum.on', value: 1 }, { value: DIM }] } } },
        { type: 'text', name: 'name', from: { data: 'nodes' }, encode: {
          enter: { x: { signal: 'cx + datum.x' }, y: { signal: 'cy + datum.y' }, angle: { field: 'turn' }, align: { signal: "datum.left ? 'right' : 'left'" }, baseline: { value: 'middle' },
            text: { field: 'text' }, fontSize: { value: small ? 10.5 : 12 }, cursor: { value: 'pointer' }, tooltip: { signal: "{title: datum.name, 'Articles': datum.count, 'Joined to': length(datum.near) - 1}" } },
          update: { fill: { value: INK }, fontWeight: [{ test: 'active === datum.id', value: 700 }, { value: 400 }],
            opacity: [{ test: 'active !== null', signal: 'indexof(datum.near, active) >= 0 ? 1 : .2' }, { test: 'datum.on', value: 1 }, { value: .22 }] } } }
      ],
      legends: [{ fill: 'type', orient: 'none', legendX: 0, legendY: small ? high + 6 : 0, title: 'Type of entity', symbolType: 'square', symbolSize: 90, ...(small ? { columns: 3, direction: 'horizontal' } : {}) }]
    };
  },
  datasets: ({ data, width }) => rows(data, width),
  click(d, _view, item) {
    const link = item.mark.marktype === 'line' ? item.mark.group.datum : null;
    if (link) light(link.articles, `${link.one} and ${link.other}`);
    else if (d.near) open('entity', d.id, d.articles, d.name);
    else if (d.articles) light(d.articles, `with ${d.name.toLowerCase()} of the ring`);
  },
  beside({ ring }) {
    const own = new Map(ring.nodes.map(n => [n.id, n]));
    const one = id => thing('entity', id, own.get(id).name, color(own.get(id).type));
    return [h('h3', 'Most often together'), h('ol.pairs', ring.links.toSorted((a, b) => b.articles.length - a.articles.length).slice(0, 7).map(l =>
      h('li', h('div.pair', one(l.a), one(l.b)), h('button.link', { type: 'button', onclick: () => light(l.articles, `${own.get(l.a).name} and ${own.get(l.b).name}`) }, plural(l.articles.length, 'article')))))];
  },
  table({ ring }) {
    const own = new Map(ring.nodes.map(n => [n.id, n]));
    const one = id => thing('entity', id, own.get(id).name, color(own.get(id).type));
    return { head: ['Entity', 'and entity', 'Articles naming both'], rows: ring.links.toSorted((a, b) => b.articles.length - a.articles.length).map(l => [one(l.a), one(l.b), l.articles.length]) };
  }
};
