// The memory's life so far: when it was filled, what was asked, what comes back.
import { get } from '../api.js';
import { state, focus } from '../bus.js';
import { draw } from '../charts.js';
import { h, KINDS, loading, thing, count, plural } from '../ui.js';

const LANE = 46;
const COLOR = { article: KINDS.article.color, proposition: KINDS.proposition.color, entity: KINDS.entity.color, tag: KINDS.tag.color, mesh: KINDS.tag.color, note: '#e9eef6', recall: '#84b9f3' };
const STRATEGIES = { vector: 'by meaning', fulltext: 'by words', hybrid: 'by meaning and words' };
const clock = seconds => new Date(seconds * 1000).toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit' });
const date = seconds => new Date(seconds * 1000).toLocaleDateString('en-US', { month: 'short', day: 'numeric' });
const when = iso => new Date(iso).toLocaleString('en-US', { month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' });

export async function life(root, ctx) {
  const answer = await loading(root, get('/api/memory/life', { signal: ctx.signal }), () => life(root, ctx));
  const chart = h('div.lanes');
  root.replaceChildren(chart, h('div.asked', recalls(answer), h('div', heat(answer.heat), returned(answer))));
  const light = () => { // what found none of the lit articles goes dark
    for (const asked of root.querySelectorAll('.recalls li')) asked.classList.toggle('dark', Boolean(state.focus) && !asked.dataset.articles.split(' ').some(id => state.focus.ids.has(Number(id))));
  };
  ctx.on('focus', light);
  light();
  await timeline(chart, answer.timeline, ctx);
}

/** Puts the stretches of time side by side, with a gap where nothing happened.
 *  Returns { width, spans: [{ from, until, start }], place(seconds) } in minutes. */
export function compress(stretches) {
  const minutes = stretches.map(it => (it.until - it.from) / 60), busy = minutes.reduce((sum, it) => sum + it, 0);
  const gap = busy * .035, least = busy * .02;
  let start = 0;
  const spans = stretches.map((it, at) => { const wide = Math.max(minutes[at], least), span = { ...it, start, scale: wide / minutes[at], end: start + wide }; start += wide + gap; return span; });
  const place = seconds => { const span = spans.find(it => seconds >= it.from && seconds <= it.until); return span && span.start + (seconds - span.from) / 60 * span.scale; };
  return { width: start - gap, gap, spans, place };
}

async function timeline(el, { bin, stretches, lanes }, ctx) {
  if (!lanes.length) return;
  const { width, spans, place } = compress(stretches);
  const values = lanes.flatMap((lane, at) => {
    const most = Math.max(...lane.bins.map(it => it.count));
    return lane.bins.map(it => ({ x: place(it.at), x2: place(it.at + bin) ?? place(it.at) + bin / 60, y: at + .92, y2: at + .92 - .8 * it.count / most, kind: lane.kind, name: lane.name, count: it.count, time: `${date(it.at)}, ${clock(it.at)}` }));
  });
  const wide = Math.max(200, el.clientWidth - (el.clientWidth < 700 ? 112 : 166)); // what the names leave for the drawing
  const free = [-Infinity, -Infinity]; // where the two rows of labels are taken up to
  const labels = spans.flatMap(span => {
    const range = `${date(span.from)}, ${clock(span.from)} to ${clock(span.until)}`, needs = text => width * (text.length * 6.4 + 12) / wide;
    const long = span.end - span.start > needs(range), text = long ? range : `${date(span.from)}, ${clock(span.from)}`, room = needs(text);
    const at = span.start + room > width && !long ? { x: span.end, align: 'right' } : { x: span.start, align: 'left' };
    const from = at.align === 'right' ? span.end - room : span.start;
    const row = free.findIndex(taken => from >= taken);
    if (row < 0) return [];
    free[row] = from + room;
    return [{ ...at, y: lanes.length + .28 + .4 * row, text }];
  });
  const tail = labels.some(label => label.y > lanes.length + .5) ? .9 : .5, plot = h('div');
  el.replaceChildren(h('ul', { style: { '--lane': `${LANE}px` } }, lanes.map(lane => h('li', h('b', { style: { '--kind': COLOR[lane.kind] } }, lane.name), h('span.num', count(lane.total))))), plot);
  const x = { field: 'x', type: 'quantitative', axis: null, scale: { domain: [0, width], nice: false } }, y = { field: 'y', type: 'quantitative', axis: null, scale: { domain: [lanes.length + tail, 0], nice: false } };
  const text = align => ({ transform: [{ filter: `datum.align === '${align}'` }], mark: { type: 'text', align, baseline: 'middle', color: '#a3b1c6' }, encoding: { x, y, text: { field: 'text' } } });
  const made = await draw(plot, {
    width: 'container', height: LANE * (lanes.length + tail), autosize: { type: 'fit', contains: 'padding' },
    layer: [
      { data: { values: spans.flatMap(span => lanes.map((_, at) => ({ x: span.start, x2: span.end, y: at + .92 }))) }, mark: { type: 'rule', color: '#24324a' }, encoding: { x, x2: { field: 'x2' }, y } },
      { data: { values }, mark: { type: 'rect', cornerRadius: 1 }, encoding: { x, x2: { field: 'x2' }, y, y2: { field: 'y2' },
        color: { field: 'kind', type: 'nominal', legend: null, scale: { domain: Object.keys(COLOR), range: Object.values(COLOR) } },
        tooltip: [{ field: 'time', title: 'From' }, { field: 'count', title: 'Stored in 5 minutes', format: ',' }, { field: 'name', title: 'Kind' }] } },
      ...['left', 'right'].map(align => ({ data: { values: labels }, ...text(align) }))
    ]
  });
  if (ctx.signal.aborted) made.stop(); else ctx.after(made.stop);
}

function recalls({ total, recalls: all }) {
  if (!total) return h('section', h('h3', 'What was asked'), h('div.empty', h('p', 'Nothing yet. Each search and each question you put to the memory is listed here.'), h('a.btn', { href: '#/search' }, 'Search the memory')));
  const list = h('ol.recalls', all.map(recall => h('li', { 'data-articles': recall.articles.join(' ') },
    h('div.asked-for', h('a', { href: `#/search?q=${encodeURIComponent(recall.query)}` }, recall.query),
      recall.articles.length ? h('button.btn.bare', { type: 'button', title: 'Light these articles up in every view', onclick: () => focus(recall.articles, `found by “${recall.query}”`) }, `Light up ${plural(recall.articles.length, 'article')}`) : null),
    h('p.quiet', `${recall.robot || 'A robot'} searched ${STRATEGIES[recall.strategy] || recall.strategy}, ${when(recall.at)}, and got ${plural(recall.count, 'memory', 'memories')}.`),
    recall.found.length ? h('p.first', thing(recall.found[0].kind, recall.found[0].id, recall.found[0].name)) : null)));
  return h('section', h('h3', 'What was asked'), list);
}

function heat({ groups, most, cold_after_days: days }) {
  const all = groups.reduce((sum, group) => sum + group.count, 0), [never] = groups;
  return h('section', h('h3', `${count(all - never.count)} of ${count(all)} memories have been recalled`),
    h('div.heat', { role: 'img', 'aria-label': groups.map(group => `${group.name}: ${group.count}`).join(', ') }, groups.map((group, at) => group.count ? h(`span.h${at}`, { style: { 'flex-grow': group.count } }) : null)),
    h('p.legend', groups.map((group, at) => h('span', h(`i.h${at}`), `${group.name} ${count(group.count)}`))),
    h('p.quiet', `An article nobody asks for in ${days} days is cold. The archivist then proposes a digest, unless propositions rest on it.`),
    most.length ? [h('h3', 'Recalled most'), h('ol.most', most.slice(0, 5).map(memory => h('li', h('span.num', `${memory.count}×`), thing(memory.kind, memory.id, memory.name))))] : null);
}

function returned({ returned: all }) {
  return all.length ? h('section', h('h3', 'Comes back most in the log'), h('ol.most', all.slice(0, 5).map(memory => h('li', h('span.num', `${memory.count}×`), thing(memory.kind, memory.id, memory.name))))) : null;
}
