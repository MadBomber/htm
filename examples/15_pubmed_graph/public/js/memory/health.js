// Health: findings in sentences, and the few numbers that carry them.
import { get } from '../api.js';
import { draw } from '../charts.js';
import { h, loading, count } from '../ui.js';

const GROUPS = { act: 'Worth doing something about', know: 'Good to know', good: 'In order' };
const size = bytes => bytes < 1e6 ? `${Math.round(bytes / 1024)} KB` : `${Math.round(bytes / 1048576)} MB`;
/** Percent, never rounded up to 100 nor down to 0 */
export const share = ({ have, of }) => !of || !have ? 0 : Math.max(.1, Math.floor(1000 * have / of) / 10);

export async function health(root, ctx) {
  const { findings, coverage, storage, namespaces } = await loading(root, get('/api/memory/health', { signal: ctx.signal }), () => health(root, ctx));
  const near = h('div.near');
  root.replaceChildren(h('div.health',
    h('div.findings', Object.entries(GROUPS).map(([level, name]) => group(name, level, findings.filter(finding => finding.level === level)))),
    h('div.measures', covered(coverage), near, stored(storage, namespaces))));
  closeness(near, ctx).catch(error => { if (error.name !== 'AbortError') near.replaceChildren(h('p.quiet', error.message)); });
}

const group = (name, level, findings) => findings.length ? h(`section.${level}`, h('h3', name), findings.map(finding =>
  h('article.finding', h('h4', finding.title), finding.figure && bar(finding.figure), h('p', finding.meaning), finding.advice && h('p.advice', finding.advice)))) : null;

const bar = ({ part, whole }) => h('div.part', { role: 'img', 'aria-label': `${count(part)} of ${count(whole)}` },
  h('span', { style: { width: `${100 * part / whole}%` } }), h('small.num', `${count(part)} of ${count(whole)}`));

function covered(rows) {
  const cell = (row, kind) => row.id === 'mesh' && kind === 'propositions' ? h('td.quiet', 'their article has them')
    : h(`td.${kind}`, h('span.track', h('span', { style: { width: `${share(row[kind])}%` } })), h('span.num', share(row[kind]) === 100 ? 'all' : `${share(row[kind])}%`));
  return h('section', h('h3', 'What a memory has'),
    h('table.coverage', h('thead', h('tr', h('th', h('span.sr', 'Part')), h('th', { scope: 'col' }, `Articles`), h('th', { scope: 'col' }, 'Propositions'))),
      h('tbody', rows.map(row => h('tr', h('th', { scope: 'row' }, row.name), cell(row, 'articles'), cell(row, 'propositions'))))));
}

async function closeness(el, ctx) {
  const title = h('h3', 'How close each memory is to its nearest'), text = h('p.quiet', 'The consolidator is measuring this now.'), chart = h('div');
  el.replaceChildren(title, text, chart);
  let answer;
  for (;;) {
    answer = await get('/api/memory/closeness', { signal: ctx.signal });
    if (answer.state === 'ready') break;
    if (answer.state === 'failed') { text.textContent = 'This could not be measured.'; return; }
    await new Promise(done => setTimeout(done, 1500));
    if (ctx.signal.aborted) return;
  }
  const { limit, distances } = answer, step = .01, bins = new Map();
  for (const distance of distances) { const at = Math.floor(distance / step + 1e-9); bins.set(at, (bins.get(at) || 0) + 1); }
  const values = [...bins].map(([at, memories]) => ({ from: at * step, to: (at + 1) * step, memories, close: (at + 1) * step <= limit + 1e-9, range: `${(at * step).toFixed(2)} to ${((at + 1) * step).toFixed(2)}` }));
  const close = distances.filter(distance => distance <= limit).length;
  text.replaceChildren(h('b.close', `${count(close)} memories`), ` have one within ${limit}: near enough to be the same statement. The rest have neighbours, not doubles.`);
  const made = await draw(chart, {
    width: 'container', height: 150, data: { values },
    layer: [
      { mark: { type: 'bar', cornerRadiusEnd: 0, binSpacing: 1 }, encoding: {
        x: { field: 'from', type: 'quantitative', bin: { binned: true, step }, title: 'Distance in meaning (0 is the same)', axis: { grid: false, tickCount: 6, format: '.2~f' } }, x2: { field: 'to' },
        y: { field: 'memories', type: 'quantitative', title: 'Memories', axis: { tickCount: 3, domain: false, ticks: false } },
        color: { condition: { test: 'datum.close', value: '#d28e05' }, value: '#8a97ab' },
        tooltip: [{ field: 'range', title: 'Distance' }, { field: 'memories', title: 'Memories', format: ',' }] } },
      { data: { values: [{ limit }] }, mark: { type: 'rule', color: '#e9eef6', strokeDash: [3, 3] }, encoding: { x: { field: 'limit', type: 'quantitative' } } }
    ]
  });
  if (ctx.signal.aborted) made.stop(); else ctx.after(made.stop);
}

function stored(rows, namespaces) {
  const most = Math.max(...rows.map(row => row.bytes)), all = rows.reduce((sum, row) => sum + row.bytes, 0);
  const shown = rows.filter(row => row.bytes > all / 200);
  return h('section', h('h3', `${size(all)} on disk`), h('p.quiet', namespaces.map(({ name, memories }) =>
    name === 'atlas' ? `${count(memories)} memories are in the namespace atlas: what the robots wrote.` : `${count(memories)} memories are in the namespace ${name}: the articles and what was read in them.`).join(' ')),
    h('ul.disk', shown.map(row => h('li', h('span', row.name), h('span.track', h('span', { style: { width: `${100 * row.bytes / most}%` } })), h('span.num', size(row.bytes))))));
}
