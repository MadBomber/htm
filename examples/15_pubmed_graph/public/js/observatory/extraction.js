// What HTM drew from the articles: propositions and entities.
import { h, thing, ENTITY_TYPES, typeName } from '../ui.js';
import { select } from '../bus.js';
import { RAMP } from '../charts.js';
import { ARTICLE, INK, FIELD, DIM, lighten, light, capital, count, percent } from './parts.js';

const factRows = ({ facts }) => ({ rows: facts.rows.map(r => ({ ...r, articles: [r.article] })) });

export const facts = {
  name: 'facts', index: 'Propositions drawn', source: 'charts',
  title: 'Does a longer abstract give more propositions?',
  about: 'A proposition is one statement that a model took from an abstract. A dot far below the others marks an article from which little was taken: worth a look.',
  empty: ({ facts }) => !facts.rows.length,
  says({ facts }) {
    const { rows, correlation } = facts, sorted = rows.toSorted((a, b) => a.facts - b.facts), most = sorted.at(-1), least = sorted[0], middle = sorted[sorted.length >> 1];
    const how = correlation == null ? '' : `${correlation > .5 ? 'Mostly yes' : correlation > .25 ? 'Somewhat' : 'Hardly'}: the rank correlation is ${correlation.toFixed(2)}. `;
    return [how, `Half the articles gave ${count(middle.facts)} or more; the fewest is ${count(least.facts)}, from ${count(least.words)} words, and the most ${count(most.facts)}, from ${count(most.words)}.`];
  },
  spec({ data, width }) {
    const x = { field: 'words', type: 'quantitative', title: 'Words in the abstract', scale: { zero: true, nice: true }, axis: { tickCount: 6, domain: false, ticks: false } };
    const y = { field: 'facts', type: 'quantitative', title: 'Propositions', scale: { zero: true, nice: true }, axis: { tickCount: 5, domain: false, ticks: false, titleAngle: 0, titleAlign: 'left', titleAnchor: 'end', titleX: 0, titleY: -12 } };
    return {
      width: width - 40, height: 340, padding: { top: 24, left: 0, right: 4, bottom: 0 }, data: { name: 'rows' }, datasets: { rows: lighten(factRows(data).rows) },
      layer: [
        { mark: { type: 'circle', size: 74, color: ARTICLE, stroke: FIELD, strokeWidth: 1.5 }, encoding: { x, y, opacity: { condition: { test: 'datum.on', value: .9 }, value: DIM } } },
        { mark: { type: 'circle', size: 420, opacity: 0, cursor: 'pointer' }, encoding: { x, y, tooltip: [{ field: 'title', title: 'title' }, { field: 'facts', title: 'Propositions' }, { field: 'words', title: 'Words' }] } }
      ]
    };
  },
  datasets: ({ data }) => factRows(data),
  click: d => d.article && select('article', d.article),
  table: ({ facts }) => ({ head: ['Article', 'Words', 'Propositions'], rows: facts.rows.toSorted((a, b) => b.facts - a.facts).map(r => [thing('article', r.article, r.title), r.words, r.facts]) })
};

const nameRows = ({ names }) => ({ rows: names.map(n => ({ ...n, kind: capital(typeName(n.type)) })) });
const BANDS = ['1 article', '2 articles', '3 or more'];

export const names = {
  name: 'names', index: 'Entities that recur', source: 'charts',
  title: 'How many entities come up more than once?',
  about: 'Only an entity that several articles name links them. Those in one article are dead ends of the graph.',
  empty: ({ names }) => !names.length,
  says({ names }) {
    const all = names.reduce((sum, n) => sum + n.count, 0), once = names.filter(n => n.order === 0).reduce((sum, n) => sum + n.count, 0);
    return [`Few do: ${count(once)} of ${count(all)} entities (${percent(once / all)}) are in a single article. The links between articles rest on the other ${count(all - once)}.`];
  },
  spec({ data, width }) {
    const { rows } = nameRows(data), types = Object.keys(ENTITY_TYPES).filter(t => rows.some(r => r.type === t)).concat([...new Set(rows.map(r => r.type))].filter(t => !ENTITY_TYPES[t]));
    const total = new Map(rows.map(r => [r.type, r.of])), order = types.toSorted((a, b) => total.get(b) - total.get(a)), room = 136;
    const y = { field: 'type', type: 'nominal', title: null, scale: { domain: order, paddingInner: .4, paddingOuter: .1 }, axis: { labelExpr: "upper(slice(datum.value, 0, 1)) + slice(replace(datum.value, '_', ' '), 1)", labelColor: INK, minExtent: room, maxExtent: room, labelPadding: 10 } };
    const x = { field: 'count', type: 'quantitative', stack: 'zero', axis: null, scale: { domain: [0, Math.max(...total.values())], nice: false } };
    return {
      width: width - room - 36, height: { step: 34 }, data: { name: 'rows' }, datasets: { rows: lighten(rows) },
      layer: [
        { mark: { type: 'bar', cornerRadiusEnd: 0, stroke: FIELD, strokeWidth: 1, cursor: 'pointer' }, encoding: { y, x, order: { field: 'order' }, opacity: { condition: { test: 'datum.on', value: 1 }, value: DIM },
          color: { field: 'band', type: 'ordinal', scale: { domain: BANDS, range: [RAMP[1], RAMP[3], RAMP[6]] }, legend: { title: 'Named in', orient: 'top', direction: 'horizontal', symbolType: 'square', symbolSize: 130, offset: 12 } },
          tooltip: [{ field: 'kind', title: 'title' }, { field: 'band', title: 'Named in' }, { field: 'count', title: 'Entities' }, { field: 'of', title: 'of' }] } },
        { transform: [{ aggregate: [{ op: 'max', field: 'of', as: 'of' }], groupby: ['type'] }], mark: { type: 'text', align: 'left', dx: 7 }, encoding: { y, x: { field: 'of', type: 'quantitative' }, text: { field: 'of' } } }
      ]
    };
  },
  datasets: ({ data }) => nameRows(data),
  click: d => d.articles && light(d.articles, `with ${d.kind.toLowerCase()} entities in ${d.band}`),
  table({ names }) {
    const types = [...new Set(names.map(n => n.type))], found = new Map(names.map(n => [`${n.type} ${n.order}`, n.count]));
    return { head: ['Type', ...BANDS, 'All'], rows: types.map(t => [capital(typeName(t)), ...BANDS.map((_b, i) => found.get(`${t} ${i}`) || 0), names.find(n => n.type === t).of]) };
  }
};
