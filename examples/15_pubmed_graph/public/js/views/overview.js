// The landing view: the karyogram, and a way into each of the other views.
import { get } from '../api.js';
import { state, select, focus } from '../bus.js';
import { draw } from '../charts.js';
import { h, s, thing, mark, loading, day, count, plural, typeName, ENTITY_TYPES } from '../ui.js';
import { karyogram } from '../components/karyogram.js';

export const title = 'Overview';

const month = iso => new Date(`${iso}T12:00`).toLocaleDateString('en-US', { year: 'numeric', month: 'long' });
const first = name => name.split(', ')[0];
const capital = text => text[0].toUpperCase() + text.slice(1);
const year = article => Number(article.date?.slice(0, 4)) || null;
const more = (href, text) => h('a.more', { href }, text);

export async function mount(root, ctx) {
  const page = h('div.page');
  root.append(page);
  const data = await loading(page, get('/api/overview', { signal: ctx.signal })); // main.js shows an error, with a way to try again
  const byId = new Map(data.articles.map(article => [article.id, article]));
  const topics = data.topics.map((topic, i) => ({ ...topic, number: i + 1, articles: data.articles.filter(article => article.topic === topic.id) }));

  // A chromosome lights its articles in every view; a band opens its article
  const choose = (kind, id) => {
    if (kind === 'topic') focus(topics[id].articles.map(article => article.id), capital(topics[id].name));
    select(kind, id);
  };
  const picture = karyogram(topics, { split: data.split, onselect: choose });
  const net = network(topics, data.lines);
  const years = yearly(data);
  const probes = probePicker(data.probes, probe => { picture.probe(probe); years.probe(probe); });

  page.append(
    h('header', h('div', h('h1', headline(data)), h('p', ...summary(data, topics))), key(data)),
    probes, h('div.plate', picture),
    h('div.below', years.el, net.el, questions(data.questions, topics), newest(data.newest.map(id => byId.get(id)), topics)),
    entities(data.entities), h('p.kept', `HTM keeps ${plural(data.counts.propositions, 'proposition')}, ${plural(data.counts.entities, 'entity', 'entities')} and ${plural(data.counts.tags, 'tag')} from these articles. `,
      more('#/memory', 'See how the memory works')));

  const light = now => { picture.light(now?.ids); net.light(now?.ids); years.light(now); };
  light(state.focus);
  ctx.on('focus', light);
  ctx.after(() => { picture.stop(); years.stop(); });
  await years.start(ctx.signal);
}

// ── words ──

const total = probe => new Set([...probe.found, ...probe.mesh]).size;

function headline({ probes: [probe], articles }) {
  return probe ? `${capital(probe.name)} runs through ${total(probe)} of ${count(articles.length)} articles` : `${plural(articles.length, 'article')} from PubMed`;
}

function summary({ articles, growing, split }, topics) {
  const dated = articles.filter(article => article.date), said = [];
  if (dated.length) said.push(`They appeared between ${month(dated[0].date)} and ${month(dated.at(-1).date)}. `);
  if (topics[0]) said.push(`The largest of ${plural(topics.length, 'topic')} is ${first(topics[0].name)}, with ${plural(topics[0].articles.length, 'article')}. `);
  if (growing && growing.since * 2 > growing.of) said.push(`The youngest is ${first(growing.name)}: ${growing.since} of its ${growing.of} articles are from ${split} or later.`);
  return said;
}

/** The legend: a pair drawn with the parts it names. */
function key({ split }) {
  const swatch = color => s('svg', { viewBox: '0 0 14 14', 'aria-hidden': 'true' }, s('circle', { cx: 7, cy: 7, r: 7, fill: color, opacity: .3 }), s('circle', { cx: 7, cy: 7, r: 3.4, fill: color }));
  const ramp = s('svg', { viewBox: '0 0 14 14', 'aria-hidden': 'true' }, ['#0f4a96', '#257de0', '#84b9f3', '#cce3fd'].map((fill, i) => s('rect', { x: 1, y: i * 3.6, width: 12, height: 2.8, rx: .8, fill })));
  const pair = s('svg', { viewBox: '0 0 14 14', 'aria-hidden': 'true' }, [3.5, 10.5].map(cx => s('rect', { x: cx - 2.2, y: 0, width: 4.4, height: 14, rx: 2.2, fill: '#338ced' })));
  const waist = s('svg', { viewBox: '0 0 14 14', 'aria-hidden': 'true' }, s('path', { d: 'M4.500 0Q4.500 5 6 7Q4.500 9 4.500 14H9.500Q9.500 9 8 7Q9.500 5 9.500 0Z', fill: '#338ced' }));
  const row = (sign, term, text) => h('div', h('dt', sign, term), h('dd', text));
  return h('dl.key', { 'aria-label': 'How to read the karyogram' },
    row(pair, 'Pair', 'a topic, the largest first'),
    row(ramp, 'Band', 'an article, brighter when it names more entities'),
    split && row(waist, 'Waist', `January ${split}: older above, newer below`),
    row(swatch('#ff8a47'), 'Left spot', 'the text names the probe'),
    row(swatch('#17d6ae'), 'Right spot', 'MeSH lists the probe'));
}

function probePicker(probes, change) {
  if (!probes.length) return null;
  const said = h('p', { 'aria-live': 'polite' });
  const choices = h('div.choices', { role: 'group', 'aria-label': 'Probe' }, probes.map(probe => h('button', { type: 'button', onclick: event => pick(probe, event.currentTarget) }, capital(probe.name))));
  function pick(probe, button) {
    for (const other of choices.children) other.setAttribute('aria-pressed', String(other === button));
    const both = probe.mesh.filter(id => probe.found.includes(id)).length;
    said.replaceChildren(`Named in the text of ${probe.found.length}, listed by MeSH for ${probe.mesh.length}, both in ${both}.`);
    change(probe);
  }
  pick(probes[0], choices.children[0]);
  return h('div.probes', h('span', 'Probe for'), choices, said);
}

// ── articles by year ──

function yearly({ articles, split }) {
  const dated = articles.filter(year), span = dated.length ? [Math.min(...dated.map(year)), Math.max(...dated.map(year))] : [];
  const all = Array.from({ length: span.length ? span[1] - span[0] + 1 : 0 }, (_, i) => span[0] + i);
  const plot = h('div'), legend = h('p.legend');
  const options = () => all.map(value => h('option', { value }, String(value)));
  const from = h('select', { 'aria-label': 'First year', onchange: () => reach() }, options()), to = h('select', { 'aria-label': 'Last year', onchange: () => reach() }, options());
  if (all.length) { from.value = all[0]; to.value = all.at(-1); }
  let chart = null, probe = null, now = null, mine = null, brush = null, waiting;

  const reach = (byMouse = false) => {
    const [low, high] = [Number(from.value), Number(to.value)].sort((a, b) => a - b);
    [from.value, to.value] = [low, high];
    mine = low === high ? String(low) : `${low} to ${high}`;
    if (byMouse) brush = mine;
    focus(low === all[0] && high === all.at(-1) ? null : dated.filter(article => year(article) >= low && year(article) <= high).map(article => article.id), mine);
  };
  // While the mouse draws, the chart says so many times a second
  const brushed = value => {
    clearTimeout(waiting);
    waiting = setTimeout(() => {
      const chosen = value?.year;
      if (chosen?.length) { from.value = Math.min(...chosen); to.value = Math.max(...chosen); reach(true); }
      else if (brush && now?.label === brush) { brush = null; focus(null); }
    }, 120);
  };
  const marked = () => now?.ids || (probe ? new Set([...probe.found, ...probe.mesh]) : new Set());
  const rows = () => all.flatMap(value => {
    const those = dated.filter(article => year(article) === value), on = those.filter(article => marked().has(article.id)).length;
    return [{ year: value, part: 'on', order: 0, articles: on, of: those.length }, { year: value, part: 'off', order: 1, articles: those.length - on, of: those.length }];
  });
  const redraw = () => {
    legend.replaceChildren(h('i.on'), now ? `Lit${now.label ? `: ${now.label}` : ''}` : probe ? capital(probe.name) : 'Marked', h('i.off'), 'Other articles');
    chart?.view.data('years', rows()).runAsync();
  };
  // Fixed scales: Vega drops what was drawn over the bars when a scale is worked out anew
  const tallest = Math.max(1, ...rows().map(row => row.of));
  const spec = () => ({
    width: 'container', height: 250, data: { name: 'years', values: rows() },
    params: [{ name: 'span', select: { type: 'interval', encodings: ['x'], mark: { fill: '#cce3fd', fillOpacity: .1, stroke: '#84b9f3', strokeOpacity: .8 } } }],
    // No round corners: Vega-Lite then puts each stack in a group, and the brush measures from there
    mark: { type: 'bar', cursor: 'crosshair', cornerRadiusEnd: 0 },
    encoding: {
      x: { field: 'year', type: 'ordinal', title: null, scale: { domain: all, paddingInner: .22 }, axis: { labelAngle: 0, labelOverlap: true, labelSeparation: 6 } },
      y: { field: 'articles', type: 'quantitative', title: null, scale: { domain: [0, tallest], nice: true }, axis: { tickCount: 4, domain: false, ticks: false } },
      order: { field: 'order' },
      color: { field: 'part', type: 'nominal', legend: null, scale: { domain: ['on', 'off'], range: ['#338ced', '#33455f'] } },
      tooltip: [{ field: 'year', type: 'ordinal', title: 'Year' }, { field: 'articles', title: 'Articles here' }, { field: 'of', title: 'All that year' }]
    }
  });
  return {
    el: h('section.years', h('h2', 'When they appeared'), legend, plot,
      h('p.reach', 'Drag over the bars, or light up ', from, ' to ', to), more('#/observatory', 'All charts')),
    probe(next) { probe = next; redraw(); },
    light(next) {
      now = next;
      if (all.length && next?.label !== mine) { from.value = all[0]; to.value = all.at(-1); }
      // What was drawn over the bars goes when something else is lit
      if (brush && next?.label !== brush) { brush = null; chart?.view.data('span_store', []); }
      redraw();
    },
    async start(signal) {
      if (!all.length) { plot.replaceChildren(h('p.quiet', 'No article has a date.')); return; }
      const drawn = await draw(plot, spec(), { signals: { span: brushed } });
      if (signal.aborted) drawn.stop(); else { chart = drawn; redraw(); }
    },
    stop() { clearTimeout(waiting); chart?.stop(); chart = null; }
  };
}

// ── the small graph ──

/** Places for circles so that related ones are near and none overlap. Always the same for the same data. */
export function arrange(circles, ties, { wide = 1.7, rounds = 420 } = {}) {
  const at = circles.map((_, i) => { const angle = i * 2.39996, far = 26 * Math.sqrt(i); return { x: Math.cos(angle) * far * wide, y: Math.sin(angle) * far }; });
  for (let round = 0; round < rounds; round++) {
    const cool = 1 - round / rounds;
    for (const { a, b, weight } of ties) {
      const dx = at[b].x - at[a].x, dy = at[b].y - at[a].y, pull = .006 * Math.min(weight, 8) * cool;
      at[a].x += dx * pull; at[a].y += dy * pull; at[b].x -= dx * pull; at[b].y -= dy * pull;
    }
    for (const place of at) { place.x *= 1 - .004 * cool; place.y *= 1 - .03 * wide * cool; }
    for (let a = 0; a < at.length; a++) for (let b = a + 1; b < at.length; b++) {
      const dx = at[b].x - at[a].x || .01, dy = at[b].y - at[a].y || .01, gap = Math.hypot(dx, dy), short = circles[a] + circles[b] + 19 - gap;
      if (short > 0) { const push = short / gap / 2; at[a].x -= dx * push; at[a].y -= dy * push; at[b].x += dx * push; at[b].y += dy * push; }
    }
  }
  return at;
}

function network(topics, lines) {
  const radius = size => 5.4 * Math.sqrt(size) + 3, topicOf = new Map(topics.flatMap((topic, i) => topic.articles.map(article => [article.id, i])));
  const known = lines.filter(line => line.every(id => topicOf.has(id))), tied = new Map();
  for (const [one, other] of known) {
    const [a, b] = [topicOf.get(one), topicOf.get(other)].sort((x, y) => x - y);
    if (a !== b) tied.set(`${a}-${b}`, { a, b, weight: (tied.get(`${a}-${b}`)?.weight || 0) + 1 });
  }
  const at = arrange(topics.map(topic => radius(topic.articles.length)), [...tied.values()]), dots = new Map();
  topics.forEach((topic, i) => topic.articles.forEach((article, n) => {
    const angle = n * 2.39996, far = 5.4 * Math.sqrt(n + .4);
    dots.set(article.id, { x: at[i].x + Math.cos(angle) * far, y: at[i].y + Math.sin(angle) * far });
  }));
  const reach = topics.map((topic, i) => ({ ...at[i], r: radius(topic.articles.length) })), pad = 16;
  const left = Math.min(...reach.map(it => it.x - it.r)) - pad, top = Math.min(...reach.map(it => it.y - it.r)) - pad;
  const right = Math.max(...reach.map(it => it.x + it.r)) + pad, bottom = Math.max(...reach.map(it => it.y + it.r)) + pad;

  const wires = known.map(([one, other]) => {
    const a = dots.get(one), b = dots.get(other), bend = topicOf.get(one) === topicOf.get(other) ? 0 : .12;
    const d = `M${a.x.toFixed(1)} ${a.y.toFixed(1)}Q${((a.x + b.x) / 2 - (b.y - a.y) * bend).toFixed(1)} ${((a.y + b.y) / 2 + (b.x - a.x) * bend).toFixed(1)} ${b.x.toFixed(1)} ${b.y.toFixed(1)}`;
    return { ends: [one, other], el: s('path', { d, class: bend ? 'wire' : 'wire near' }) };
  });
  const points = new Map();
  const groups = topics.map((topic, i) => s('a', { href: `#/graph?topic=${topic.id}`, 'aria-label': `${topic.name}, ${plural(topic.articles.length, 'article')}, in the graph` },
    s('title', {}, `${topic.number}. ${topic.name}`), s('circle', { class: 'hull', cx: at[i].x, cy: at[i].y, r: radius(topic.articles.length) + 3 }),
    topic.articles.map(article => { const dot = s('circle', { class: 'dot', cx: dots.get(article.id).x, cy: dots.get(article.id).y, r: 2.5 }); points.set(article.id, dot); return dot; }),
    s('text', { x: at[i].x + (radius(topic.articles.length) + 3) * .74 + 3, y: at[i].y - (radius(topic.articles.length) + 3) * .74 }, topic.number)));
  const svg = s('svg', { class: 'net', viewBox: `${left} ${top} ${right - left} ${bottom - top}`, role: 'group', 'aria-label': 'Topics and the articles in them, joined by similar text' }, wires.map(wire => wire.el), groups);
  return {
    el: h('section.graph', h('h2', 'How they hang together'), h('p.quiet', 'Lines join articles with similar text. The numbers are those of the karyogram; each cluster opens in the graph.'), topics.length ? svg : null, more('#/graph', 'Open the whole graph')),
    light(ids) {
      svg.classList.toggle('focused', !!ids);
      points.forEach((dot, id) => dot.classList.toggle('lit', !!ids?.has(id)));
      for (const wire of wires) wire.el.classList.toggle('lit', !!ids && wire.ends.every(id => ids.has(id)));
    }
  };
}

// ── lists ──

const topicLink = topic => topic && h('button.topic-link', { type: 'button', title: topic.name, onclick: () => select('topic', topic.id) }, capital(first(topic.name)));

function questions(list, topics) {
  if (!list.length) return null;
  return h('section.questions', h('h2', 'Questions it can answer'),
    h('ul', list.map(({ text, topic, articles }) => h('li', h('a', { href: `#/ask?q=${encodeURIComponent(text)}` }, text), h('span', `${plural(articles, 'article')} in topic ${topics[topic].number}`)))),
    more('#/ask', 'Ask your own'));
}

function newest(list, topics) {
  return h('section.newest', h('h2', 'Newest articles'),
    h('ol', list.map(article => h('li', h('time', { dateTime: article.date }, day(article.date)), h('div', thing('article', article.id, article.title), h('p', article.journal, topicLink(topics[article.topic])))))),
    more('#/search', 'Search all articles'));
}

function entities(types) {
  const most = Math.max(1, ...types.flatMap(type => type.top.map(entity => entity.articles)));
  return h('section.entities', h('div.head', h('h2', 'Named most often'), h('p.quiet', 'The entities in the most articles, by type. A bar is as long as its number of articles.'), more('#/knowledge', 'Open the knowledge graph')),
    h('div.types', types.map(({ type, of, top }) => h('div', h('h3', mark('entity', ENTITY_TYPES[type]), capital(typeName(type)), h('span', count(of))),
      h('ul', top.map(entity => h('li', h('a', { href: `#/knowledge?entity=${entity.id}` }, h('span', entity.name), h('span.num', { 'aria-label': plural(entity.articles, 'article') }, entity.articles)),
        h('i', { style: { width: `${entity.articles / most * 100}%`, background: ENTITY_TYPES[type] } }))))))));
}
