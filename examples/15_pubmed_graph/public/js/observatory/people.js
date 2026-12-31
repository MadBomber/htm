// Who writes, and where it is published.
import { h, thing } from '../ui.js';
import { select } from '../bus.js';
import { ARTICLE, INK, FIELD, LINE, DIM, lighten, light, fit, capital, count, plural, list, day } from './parts.js';

const teamRows = ({ teams }) => ({
  spans: teams.rows.map(t => ({ name: t.name, authors: t.authors, from: t.articles[0].date, to: t.articles.at(-1).date, articles: t.articles.map(a => a.id) })),
  dots: teams.rows.flatMap(t => t.articles.map(a => ({ team: t.name, article: a.id, title: a.title, date: a.date, when: day(a.date), articles: [a.id] })))
});

export const teams = {
  name: 'teams', index: 'Teams', source: 'charts',
  title: 'Who keeps coming back?',
  about: 'Articles that share an author, directly or through another article, belong to one team, named after its most frequent authors. Two spellings of a name count as one person when they fit together and share a co-author; two people with the same name cannot be told apart.',
  empty: ({ teams }) => !teams.rows.length,
  none: ({ teams }) => teams.dated && `No three of these articles are linked by a shared author. ${count(teams.alone)} of ${count(teams.dated)} share none with any other.`,
  says({ teams }) {
    const top = teams.rows[0];
    return [`${count(teams.alone)} of the ${count(teams.dated)} articles share no author with another. The largest team, around ${list(top.name.split(', '))}, wrote ${count(top.articles.length)}.`];
  },
  spec({ data, width }) {
    const { spans, dots } = teamRows(data), room = Math.min(250, width * .44), names = Object.fromEntries(spans.map(s => [s.name, fit(s.name, room - 14)]));
    const y = field => ({ field, type: 'nominal', title: null, scale: { domain: spans.map(s => s.name) }, axis: { labelExpr: `(${JSON.stringify(names)})[datum.value]`, labelColor: INK, labelLimit: room, minExtent: room, maxExtent: room, labelPadding: 14 } });
    const x = field => ({ field, type: 'temporal', title: null, axis: { format: '%Y', grid: true, ticks: false, domain: false, tickCount: { interval: 'year', step: width < 640 ? 2 : 1 }, labelOverlap: true } });
    return {
      width: width - room - 12, height: { step: 38 }, datasets: { spans: lighten(spans), dots: lighten(dots) },
      layer: [
        { data: { name: 'spans' }, mark: { type: 'rule', strokeWidth: 3, color: '#3a4d6d', cursor: 'pointer' }, encoding: { x: x('from'), x2: { field: 'to' }, y: y('name'), opacity: { condition: { test: 'datum.on', value: 1 }, value: DIM },
          tooltip: [{ field: 'name', title: 'title' }, { field: 'authors', title: 'Authors' }] } },
        { data: { name: 'dots' }, mark: { type: 'circle', size: 170, color: ARTICLE, stroke: FIELD, strokeWidth: 2, cursor: 'pointer', opacity: 1 }, encoding: { x: x('date'), y: y('team'), opacity: { condition: { test: 'datum.on', value: 1 }, value: DIM + .06 },
          tooltip: [{ field: 'title', title: 'title' }, { field: 'when', title: 'Published' }] } }
      ]
    };
  },
  datasets: ({ data }) => teamRows(data),
  click: d => d.article ? select('article', d.article) : d.articles && light(d.articles, `written around ${d.name}`),
  table: ({ teams }) => ({ head: ['Team', 'Articles', 'Authors', 'Most frequent authors'], rows: teams.rows.map(t =>
    [h('button.link', { type: 'button', onclick: () => light(t.articles.map(a => a.id), `written around ${t.name}`) }, t.name), t.articles.length, t.authors, t.people.map(p => `${p.name} (${p.count})`).join(', ')]) })
};

const journalRows = ({ journals }) => ({ rows: journals.rows.map(j => ({ ...j, count: j.articles.length })) });

export const journals = {
  name: 'journals', index: 'Journals', source: 'charts',
  title: 'Where is it published?',
  about: 'The journals with the most articles here. When an article is lit elsewhere, the bright part of a bar is the lit share.',
  empty: ({ journals }) => !journals.rows.length,
  says: ({ journals }) => [journals.count === 1 ? 'All are in one journal.' : `The articles are spread over ${count(journals.count)} journals, and ${count(journals.once)} of those have just one article. ${capital(journals.rows[0].name)} has the most, ${count(journals.rows[0].articles.length)}.`],
  spec({ data, width }) {
    const { rows } = journalRows(data), room = Math.min(280, width * .55), names = Object.fromEntries(rows.map(r => [r.full, fit(r.name, room - 10)]));
    const y = { field: 'full', type: 'nominal', title: null, scale: { domain: rows.map(r => r.full), paddingInner: .35, paddingOuter: .1 }, axis: { labelExpr: `(${JSON.stringify(names)})[datum.value]`, labelColor: INK, labelLimit: room, minExtent: room, maxExtent: room, labelPadding: 10 } };
    const x = field => ({ field, type: 'quantitative', axis: null, scale: { domain: [0, Math.max(...rows.map(r => r.count))], nice: false } });
    const tooltip = [{ field: 'full', title: 'title' }, { field: 'count', title: 'Articles' }, { field: 'lit', title: 'of them lit' }];
    return {
      width: width - room - 28, height: { step: 26 }, data: { name: 'rows' }, datasets: { rows: lighten(rows) },
      layer: [
        { mark: { type: 'bar', color: ARTICLE, opacity: .28, cursor: 'pointer' }, encoding: { x: x('count'), y, tooltip } },
        { mark: { type: 'bar', color: ARTICLE, cursor: 'pointer' }, encoding: { x: x('lit'), y, tooltip } },
        { mark: { type: 'text', align: 'left', dx: 7 }, encoding: { x: x('count'), y, text: { field: 'count' } } }
      ]
    };
  },
  datasets: ({ data }) => journalRows(data),
  click: d => d.articles && light(d.articles, `in ${d.name}`),
  table: ({ journals }) => ({ head: ['Journal', 'Articles'], rows: journals.rows.map(j =>
    [h('button.link', { type: 'button', onclick: () => light(j.articles, `in ${j.name}`) }, j.full), j.articles.length]), note: `The ${journals.rows.length} journals with the most articles, of ${plural(journals.count, 'journal')}.` })
};
