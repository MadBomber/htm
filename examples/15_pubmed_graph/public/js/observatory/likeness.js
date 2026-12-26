// How alike the topics are: half a square, with each name at its corner.
import { h, thing } from '../ui.js';
import { RAMP } from '../charts.js';
import { INK, DIM, lighten, light, open, fit, measure, list, middled } from './parts.js';

const between = ({ likeness }) => likeness.cells.filter(cell => cell.a !== cell.b).toSorted((a, b) => b.value - a.value);
const names = ({ topics }) => new Map(topics.map(t => [t.id, t]));

function sizes({ likeness, topics }, width) {
  const own = names({ topics }), size = likeness.topics.length;
  const last = own.get(likeness.topics.at(-1))?.short || '', room = Math.min(measure(last, 12) + 12, width * .36);
  const cell = Math.min(30, Math.floor((width - room) / size));
  return { cell, side: cell * size };
}

function rows(data, width) {
  const own = names(data), order = data.likeness.topics, { cell, side } = sizes(data, width);
  const cells = data.likeness.cells.map(({ a, b, value, shared }) => {
    const [row, column] = [order.indexOf(a), order.indexOf(b)].toSorted((x, y) => y - x);
    const one = own.get(order[column]), other = own.get(order[row]);
    return { row, column, value, one: one.name, other: a === b ? 'its own articles' : other.name, shared: shared.join(', ') || 'none',
             a, b, articles: a === b ? one.articles : [...one.articles, ...other.articles] };
  });
  return { cells, labels: order.map((id, at) => ({ id, at, name: own.get(id).name, articles: own.get(id).articles,
    text: fit(own.get(id).short, width - (at + 1) * cell - 8), side })) };
}

export default {
  name: 'likeness', index: 'What topics share', source: 'meaning', aside: true,
  title: 'Which topics are close to each other?',
  about: 'Each square compares two topics: the mean cosine of the embeddings of an article of one and an article of the other. The square at a name compares the articles of that topic with each other. Topics that are alike stand next to each other.',
  empty: ({ likeness }) => likeness.topics.length < 2,
  says(data) {
    const pairs = between(data), own = names(data), far = new Map();
    for (const { a, b, value } of pairs) for (const id of [a, b]) far.set(id, (far.get(id) || 0) + value);
    const alone = [...far].toSorted((x, y) => x[1] - y[1])[0][0];
    const short = id => own.get(id).short;
    return [`${short(pairs[0].a)} and ${middled(short(pairs[0].b))} have the most in common. ${short(alone)} is furthest from all the others.`];
  },
  spec({ data, width }) {
    const { cell, side } = sizes(data, width), { cells, labels } = rows(data, width);
    const at = field => ({ field, type: 'ordinal', axis: null, scale: { domain: labels.map(l => l.at), paddingInner: .07, paddingOuter: 0 } });
    return {
      width: side, height: side, padding: { right: Math.max(0, width - side - 1), left: 0, top: 0, bottom: width < 560 ? 52 : 0 }, autosize: 'none',
      datasets: { cells: lighten(cells), labels: lighten(labels) },
      layer: [
        { data: { name: 'cells' }, mark: { type: 'rect', cursor: 'pointer', cornerRadius: 2 },
          encoding: { x: at('column'), y: at('row'), opacity: { condition: { test: 'datum.on', value: 1 }, value: DIM },
            color: { field: 'value', type: 'quantitative', scale: { range: RAMP, zero: false, nice: false }, legend: { title: 'Mean cosine', ...(width < 560 ? { orient: 'none', legendX: 14, legendY: side + 14 } : { orient: 'none', legendX: Math.max(0, side - 150), legendY: 0 }), direction: 'horizontal', gradientLength: 150, gradientThickness: 8, format: '.2f', tickCount: 3 } },
            tooltip: [{ field: 'one', title: 'title' }, { field: 'other', title: 'and' }, { field: 'value', title: 'Mean cosine', format: '.2f' }, { field: 'shared', title: 'Entities in both' }] } },
        { data: { name: 'labels' }, mark: { type: 'text', align: 'left', baseline: 'middle', dx: cell / 2 + 7, fontSize: width < 500 ? 11 : 12.5, color: INK, cursor: 'pointer' },
          encoding: { x: at('at'), y: at('at'), text: { field: 'text' }, opacity: { condition: { test: 'datum.on', value: 1 }, value: .35 }, tooltip: [{ field: 'name', title: 'title' }] } }
      ]
    };
  },
  datasets: ({ data, width }) => rows(data, width),
  click: datum => datum.id != null ? open('topic', datum.id, datum.articles, datum.name)
    : datum.articles && light(datum.articles, datum.a === datum.b ? datum.one : `${datum.one.split(', ')[0]} and ${datum.other.split(', ')[0]}`),
  beside(data) {
    const own = names(data), pairs = between(data);
    const pair = ({ a, b, value, shared }) => h('li', h('div.pair', thing('topic', a, own.get(a).short), thing('topic', b, own.get(b).short)),
      h('p', `${value.toFixed(2)}${shared.length ? `. Both name ${list(shared)}.` : '. Apart from the ones in most articles, they share no entity.'}`));
    return [h('h3', 'Closest pairs'), h('ol.pairs', pairs.slice(0, 5).map(pair))];
  },
  table(data) {
    const own = names(data);
    return { head: ['Topic', 'and topic', 'Mean cosine', 'Entities in both'],
      rows: between(data).map(({ a, b, value, shared }) => [thing('topic', a, own.get(a).short), thing('topic', b, own.get(b).short), value.toFixed(3), shared.join(', ')]) };
  }
};
