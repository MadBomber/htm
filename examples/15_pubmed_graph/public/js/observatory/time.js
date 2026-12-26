// Topics by year, those with the oldest articles on top.
import { thing } from '../ui.js';
import { RAMP } from '../charts.js';
import { INK, DARK_INK, ARTICLE, DIM, lighten, light, fit, count, middled, capital } from './parts.js';

const STEPS = [RAMP[1], RAMP[2], RAMP[3], RAMP[4], RAMP[6]];

function rows({ time, topics }) {
  const own = new Map(topics.map(t => [t.id, t]));
  return {
    years: time.years.map(y => ({ ...y, count: y.articles.length })),
    cells: time.cells.map(c => ({ ...c, name: own.get(c.topic).name, count: c.articles.length, step: Math.min(c.articles.length, 5) }))
  };
}

export default {
  name: 'time', index: 'Through the years', source: 'charts',
  title: 'What was written about when?',
  about: 'Topics are in order of the mean year of their articles, the oldest first. The years are those of publication. The collection is a set of search results, so the counts say what is in this memory and not how much a field publishes.',
  empty: ({ time }) => !time.cells.length,
  says({ time, topics }) {
    const own = new Map(topics.map(t => [t.id, t])), large = time.topics.filter(t => own.get(t.topic).articles.length > 4), known = large.length > 1 ? large : time.topics;
    const first = known[0], last = known.at(-1), year = t => Math.floor(t.mean);
    const most = time.years.reduce((a, b) => b.articles.length > a.articles.length ? b : a);
    if (time.topics.length < 2) return [`The articles are on average from ${year(first)}. ${most.year} has the most articles, ${count(most.articles.length)}.`];
    const about = t => `${middled(own.get(t.topic).short)} (${count(own.get(t.topic).articles.length)} articles, on average from ${year(t)})`;
    return [`${known === large ? 'Of the topics with five articles or more, the' : 'The'} oldest is ${about(first)} and the newest ${about(last)}. ${most.year} has the most articles, ${count(most.articles.length)}.`];
  },
  spec({ data, width }) {
    const { years, cells } = rows(data), own = new Map(data.topics.map(t => [t.id, t]));
    const names = Math.min(290, width * .4), wide = width - names - 4;
    const x = { field: 'year', type: 'ordinal', scale: { domain: years.map(y => y.year), paddingInner: wide < 400 ? .1 : .05, paddingOuter: 0 } };
    const labels = Object.fromEntries(data.topics.map(t => [t.id, fit(own.get(t.id).short, names - 14)]));
    const y = { field: 'topic', type: 'ordinal', title: null, scale: { domain: data.time.topics.map(t => t.topic), paddingInner: .1, paddingOuter: 0 },
      axis: { labelExpr: `(${JSON.stringify(labels)})[datum.value]`, labelLimit: names, minExtent: names, maxExtent: names, labelColor: INK, labelPadding: 10 } };
    const tick = wide < 400 ? { labelExpr: "'’' + slice('' + datum.value, 2)" } : {};
    // Both layers name the axis: where one of them has none, neither gets one
    const below = { ...x, axis: { title: null, labelAngle: 0, ...tick } };
    return {
      datasets: { years: lighten(years), cells: lighten(cells) }, spacing: 10,
      vconcat: [
        { width: wide, height: 74, data: { name: 'years' }, layer: [
          { mark: { type: 'bar', width: { band: .5 }, color: ARTICLE, opacity: .3, cornerRadiusEnd: 3, cursor: 'pointer' }, encoding: { x, y: { field: 'count', type: 'quantitative', axis: null } } },
          { mark: { type: 'bar', width: { band: .5 }, color: ARTICLE, cornerRadiusEnd: 3, cursor: 'pointer' }, encoding: { x, y: { field: 'lit', type: 'quantitative', axis: null },
            tooltip: [{ field: 'year', title: 'title' }, { field: 'count', title: 'Articles' }, { field: 'lit', title: 'of them lit' }] } },
          { mark: { type: 'text', dy: -8, fontSize: 12 }, encoding: { x: { ...x, axis: null }, y: { field: 'count', type: 'quantitative' }, text: { field: 'count' } } }
        ], encoding: { x: { ...x, axis: null } } },
        { width: wide, height: { step: 27 }, data: { name: 'cells' }, layer: [
          { mark: { type: 'rect', cursor: 'pointer', cornerRadius: 3 }, encoding: {
            x: below, y, opacity: { condition: { test: 'datum.on', value: 1 }, value: DIM },
            color: { field: 'step', type: 'ordinal', scale: { domain: [1, 2, 3, 4, 5], range: STEPS }, legend: { title: 'Articles', orient: 'bottom', direction: 'horizontal', symbolType: 'square', symbolSize: 150, labelExpr: "datum.value == 5 ? '5 or more' : datum.label", offset: 14 } },
            tooltip: [{ field: 'name', title: 'title' }, { field: 'year', title: 'Year' }, { field: 'count', title: 'Articles' }] } },
          { transform: [{ filter: 'datum.count > 2' }], mark: { type: 'text', fontSize: 12, fontWeight: 600 }, encoding: { x: below, y, text: { field: 'count' },
            color: { condition: { test: 'datum.count > 2', value: DARK_INK }, value: INK }, opacity: { condition: { test: 'datum.on', value: 1 }, value: DIM } } }
        ] }
      ]
    };
  },
  datasets: ({ data }) => rows(data),
  click: d => d.articles && light(d.articles, d.name ? `${capital(d.name.split(', ')[0])}, ${d.year}` : `published in ${d.year}`),
  table({ time, topics }) {
    const own = new Map(topics.map(t => [t.id, t])), found = new Map(time.cells.map(c => [`${c.topic} ${c.year}`, c.articles.length]));
    return { head: ['Topic', ...time.years.map(y => y.year), 'Mean year'], rows: time.topics.map(({ topic, mean }) =>
      [thing('topic', topic, own.get(topic).short), ...time.years.map(y => found.get(`${topic} ${y.year}`) || ''), Math.floor(mean)])
      .concat([['All', ...time.years.map(y => y.articles.length), '']]) };
  }
};
