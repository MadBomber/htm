// The entities most articles name, by topic.
import { thing, ENTITY_TYPES, typeName } from '../ui.js';
import { RAMP } from '../charts.js';
import { INK, DARK_INK, DIM, lighten, light, open, fit, capital, count, list } from './parts.js';

const BINS = ['1', '2', '3 to 4', '5 to 7', '8 or more'];
const bin = number => BINS[number > 7 ? 4 : number > 4 ? 3 : number > 2 ? 2 : number - 1];
const STEPS = [RAMP[1], RAMP[2], RAMP[3], RAMP[4], RAMP[6]];

function rows({ entities, topics }) {
  const own = new Map(topics.map(t => [t.id, t])), named = new Map(entities.rows.map(r => [r.id, r]));
  return {
    names: entities.rows.map(r => ({ id: r.id, name: r.name, type: r.type, kind: capital(typeName(r.type)), articles: r.articles, count: r.articles.length })),
    cells: entities.cells.map(c => ({ ...c, name: named.get(c.entity).name, topicName: own.get(c.topic).name, count: c.articles.length, of: own.get(c.topic).articles.length, bin: bin(c.articles.length) }))
  };
}

export default {
  name: 'entities', index: 'Entities by topic', source: 'charts',
  title: 'What is each topic about?',
  about: 'The entities that most articles name, and how many articles of each topic do. An entity stands beside the topic that names it most; those found in many topics come first.',
  empty: ({ entities }) => !entities.rows.length,
  says({ entities, topics }) {
    const wide = entities.rows.filter(r => topics.length > 3 && r.spread > topics.length / 3), one = entities.rows.filter(r => r.spread === 1);
    if (topics.length < 2) return [`${capital(list(entities.rows.toSorted((a, b) => b.articles.length - a.articles.length).slice(0, 3).map(r => `${r.name} (${r.articles.length})`)))} are in the most articles of this topic.`];
    return [wide.length ? `${capital(list(wide.map(r => `${r.name} (${r.spread} of ${topics.length} topics)`)))} ${wide.length > 1 ? 'run' : 'runs'} through the collection. ` : '',
      `${count(one.length)} of the ${count(entities.rows.length)} entities named most belong to a single topic.`];
  },
  spec({ data, width }) {
    const { names, cells } = rows(data), room = Math.min(270, width * .42), small = width < 640;
    const tail = small ? 4 : 96, wide = width - room - tail, order = data.topics.map(t => t.id);
    const tops = Object.fromEntries(data.topics.map(t => [t.id, fit(t.short, small ? 120 : 150)]));
    const sides = Object.fromEntries(names.map(n => [n.id, fit(n.name, room - 30)]));
    const y = { field: 'entity', type: 'ordinal', title: null, scale: { domain: names.map(n => n.id), paddingInner: .1, paddingOuter: 0 },
      axis: { labelExpr: `(${JSON.stringify(sides)})[datum.value]`, labelLimit: room, minExtent: room, maxExtent: room, labelColor: INK, labelPadding: 24 } };
    const x = { field: 'topic', type: 'ordinal', title: null, scale: { domain: order, paddingInner: small ? .1 : .06, paddingOuter: 0 },
      axis: { orient: 'top', labelExpr: `(${JSON.stringify(tops)})[datum.value]`, labelAngle: small ? -90 : -38, labelAlign: 'left', labelBaseline: small ? 'middle' : 'bottom', labelLimit: 170, labelPadding: 6 } };
    const types = Object.keys(ENTITY_TYPES).filter(type => names.some(n => n.type === type));
    return {
      width: wide, height: { step: 25 }, datasets: { names: lighten(names), cells: lighten(cells) },
      layer: [
        { data: { name: 'cells' }, mark: { type: 'rect', cursor: 'pointer', cornerRadius: 3 }, encoding: {
          x, y, opacity: { condition: { test: 'datum.on', value: 1 }, value: DIM },
          color: { field: 'bin', type: 'ordinal', scale: { domain: BINS, range: STEPS }, legend: { title: 'Articles', orient: 'bottom', direction: 'horizontal', symbolType: 'square', symbolSize: 150, columns: small ? 3 : 5 } },
          tooltip: [{ field: 'name', title: 'title' }, { field: 'topicName', title: 'Topic' }, { field: 'count', title: 'Articles' }, { field: 'of', title: 'of the topic’s' }] } },
        { data: { name: 'cells' }, transform: [{ filter: `datum.count > ${small ? 1e9 : 4}` }], mark: { type: 'text', fontWeight: 600, fontSize: 12, color: DARK_INK }, encoding: { x, y, text: { field: 'count' }, opacity: { condition: { test: 'datum.on', value: 1 }, value: DIM } } },
        { data: { name: 'names' }, mark: { type: 'point', shape: 'diamond', size: 70, filled: true, cursor: 'pointer' }, encoding: {
          x: { value: -13 }, y: { ...y, field: 'id' }, opacity: { condition: { test: 'datum.on', value: 1 }, value: DIM },
          fill: { field: 'kind', type: 'nominal', scale: { domain: types.map(t => capital(typeName(t))), range: types.map(t => ENTITY_TYPES[t]) }, legend: { title: 'Type of entity', orient: 'bottom', direction: 'horizontal', symbolType: 'diamond', columns: small ? 2 : 4 } },
          tooltip: [{ field: 'name', title: 'title' }, { field: 'kind', title: 'Type' }, { field: 'count', title: 'Articles' }] } }
      ],
      resolve: { scale: { color: 'independent', fill: 'independent' } },
      ...(small ? { config: { legend: { layout: { bottom: { direction: 'vertical', anchor: 'start', margin: 8 } } } } } : {})
    };
  },
  datasets: ({ data }) => rows(data),
  click: d => d.entity ? light(d.articles, `${d.name} in ${d.topicName.split(', ')[0]}`) : d.id && open('entity', d.id, d.articles, d.name),
  table({ entities, topics }) {
    const own = new Map(topics.map(t => [t.id, t]));
    return { head: ['Entity', 'Type', 'Articles', 'Topics', 'Named most in'], rows: entities.rows.toSorted((a, b) => b.articles.length - a.articles.length)
      .map(r => [thing('entity', r.id, r.name, ENTITY_TYPES[r.type]), typeName(r.type), r.articles.length, r.spread, thing('topic', r.home, own.get(r.home).short)]) };
  }
};
