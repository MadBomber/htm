// What the newer half of the articles names more, or less, than the older half.
import { segmented, thing } from '../ui.js';
import { ARTICLE, GREY, INK, INK2, FIELD, DIM, lighten, open, fit, capital, count, month } from './parts.js';

let kind = 'mesh';
const KIND = { mesh: 'MeSH headings', entities: 'Entities' };
const signed = number => number > 0 ? `+${number}` : `−${-number}`;

const rows = ({ change }) => ({ rows: change[kind].rows.map((r, at) => ({ ...r, at, sign: signed(r.change), odds: r.chance < .001 ? 'under 0.1%' : `${(r.chance * 100).toFixed(1)}%` })) });

export default {
  name: 'change', index: 'Rise and fall', source: 'charts',
  title: 'What has come up, and what has faded?',
  about: 'The articles are split by date into two halves of equal size, so counts can be compared. How often chance alone would give a change as large is worked out with Fisher’s exact test, for each term by itself.',
  empty: ({ change }) => !change.halves || !(change.mesh.rows.length + change.entities.rows.length),
  says({ change }) {
    const { compared, unlikely, rows } = change[kind], sure = rows.filter(r => r.unlikely), up = sure.filter(r => r.change > 0), down = sure.filter(r => r.change < 0);
    const what = kind === 'mesh' ? 'headings' : 'entities', luck = Math.round(compared * .05) || 'fewer than one';
    const say = (list, word) => list.length ? `${list.slice(0, 3).map(r => `${r.name} (${r.early} to ${r.late})`).join(', ')} ${word}. ` : '';
    return [capital(say(up, 'rose')), capital(say(down, 'fell')),
      `The numbers are small: ${unlikely ? count(unlikely) : 'none'} of the ${count(compared)} ${what} compared changed more than chance usually does, and luck alone would give ${typeof luck === 'number' ? `about ${luck}` : luck}.`,
      kind === 'mesh' && Math.abs(change.headings_each[0] - change.headings_each[1]) > 1 ? ` Newer articles also carry ${change.headings_each[1] < change.headings_each[0] ? 'fewer' : 'more'} headings each (${change.headings_each[1]} against ${change.headings_each[0]}), so part of every ${change.headings_each[1] < change.headings_each[0] ? 'fall' : 'rise'} is only that.` : ''];
  },
  controls: (_data, { redraw }) => segmented(KIND, kind, key => { kind = key; redraw(); }, 'What to compare'),
  spec({ data, width }) {
    const all = rows(data).rows, [older, newer] = data.change.halves, room = Math.min(290, width * .44), tail = 44, wide = Math.min(width, 980) - room - tail;
    const most = Math.max(...all.flatMap(r => [r.early, r.late])), keys = [`Older ${older.size}, to ${month(older.to)}`, `Newer ${newer.size}, from ${month(newer.from)}`];
    const parts = [{ sure: true, title: 'More than chance usually does' }, { sure: false, title: 'Could be chance' }].filter(p => all.some(r => r.unlikely === p.sure));
    const names = Object.fromEntries(all.map(r => [r.at, fit(capital(r.name), room - 14)]));
    const x = field => ({ field, type: 'quantitative', title: null, scale: { domain: [0, most], nice: true } });
    const block = ({ sure, title }, i) => {
      const own = all.filter(r => r.unlikely === sure).map(r => r.at);
      const y = { field: 'at', type: 'ordinal', title: null, scale: { domain: own }, axis: { labelExpr: `(${JSON.stringify(names)})[datum.value]`, labelColor: INK, labelLimit: room, minExtent: room, maxExtent: room, labelPadding: 14 } };
      const axis = { grid: true, tickCount: width < 560 ? 4 : 8, tickMinStep: 1, title: i === parts.length - 1 ? 'Articles naming it' : null, labels: i === parts.length - 1, ticks: false, domain: false };
      const tooltip = [{ field: 'name', title: 'title' }, { field: 'early', title: 'Older half' }, { field: 'late', title: 'Newer half' }, { field: 'odds', title: 'By chance alone' }];
      const seen = { condition: { test: 'datum.on', value: 1 }, value: DIM };
      const dot = (field, key, color) => ({ mark: { type: 'circle', size: 120, stroke: FIELD, strokeWidth: 2, cursor: 'pointer', opacity: 1 }, encoding: { x: x(field), y, opacity: seen, tooltip,
        color: { datum: key, type: 'nominal', scale: { domain: keys, range: [GREY, ARTICLE] }, legend: i ? null : { title: null, orient: 'top', direction: width < 560 ? 'vertical' : 'horizontal', offset: 14 } } } });
      return {
        title: { text: title, fontSize: 13, color: INK2, fontWeight: 560, offset: 8, anchor: 'start', frame: 'group' },
        width: wide, height: { step: 25 }, data: { name: 'rows' }, transform: [{ filter: `datum.unlikely === ${sure}` }],
        layer: [
          { mark: { type: 'rule', strokeWidth: 3, color: '#3a4d6d', cursor: 'pointer' }, encoding: { x: { ...x('early'), axis }, x2: { field: 'late' }, y, opacity: seen, tooltip } },
          dot('early', keys[0]), dot('late', keys[1]),
          { transform: [{ calculate: 'max(datum.early, datum.late)', as: 'end' }], mark: { type: 'text', align: 'left', dx: 12, fontSize: 12, color: sure ? INK : INK2 }, encoding: { x: x('end'), y, text: { field: 'sign' }, opacity: seen } }
        ]
      };
    };
    return { datasets: { rows: lighten(all) }, spacing: 22, vconcat: parts.map(block), resolve: { scale: { color: 'shared' } } };
  },
  datasets: ({ data }) => rows(data),
  click: d => d.name && open(kind === 'mesh' ? 'tag' : 'entity', d.id, d.articles, d.name),
  table: ({ change }) => ({ head: [KIND[kind], 'Older half', 'Newer half', 'Change', 'By chance alone'], rows: rows({ change }).rows
    .map(r => [thing(kind === 'mesh' ? 'tag' : 'entity', r.id, r.name), r.early, r.late, r.sign, r.odds]) })
};
