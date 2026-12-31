// Charts, one below the other, all of the same slice of the articles and all
// lit by the same focus. Each chart is a module in js/observatory/ with
//
//   name, index, title, about   address, name in the index, question, how to read it
//   source                      "charts" or "meaning": which answer of the server it is drawn from
//   empty(data), says(data)     whether there is anything to draw; what it shows, in words
//   spec({ data, width })       the Vega or Vega-Lite spec
//   datasets({ data, width })   the rows in it, to light them again
//   click(datum), table(data), controls(data, tools), beside(data), drawn({ view, … })
import { get } from '../api.js';
import { state } from '../bus.js';
import { h, typeName, count, plural } from '../ui.js';
import { capital } from '../observatory/parts.js';
import { Figure } from '../observatory/figure.js';
import map from '../observatory/map.js';
import likeness from '../observatory/likeness.js';
import time from '../observatory/time.js';
import entities from '../observatory/entities.js';
import ring from '../observatory/ring.js';
import mesh from '../observatory/mesh.js';
import change from '../observatory/change.js';
import { teams, journals } from '../observatory/people.js';
import { facts, names } from '../observatory/extraction.js';

export const title = 'Charts';
const CHARTS = [map, likeness, time, entities, ring, mesh, change, teams, journals, facts, names];
const PAIRS = [[teams, journals], [facts, names]]; // side by side where there is room
const FILTERS = ['from', 'to', 'topic', 'type'];

const frame = () => new Promise(done => requestAnimationFrame(done));

export async function mount(root, ctx) {
  const filters = Object.fromEntries(FILTERS.map(name => [name, ctx.params.get(name) || '']));
  const figures = new Map(CHARTS.map(chart => [chart.name, new Figure(chart)]));
  const all = [...figures.values()];
  ctx.after(() => all.forEach(figure => figure.leave()));

  const summary = h('p.count', { role: 'status' }), clear = h('button.btn.bare', { type: 'button', onclick: () => { for (const name of FILTERS) { filters[name] = ''; selects[name].value = ''; } changed(); } }, 'Clear');
  const picker = (name, label) => h('select.field', { 'aria-label': label, onchange: event => { filters[name] = event.target.value; changed(name); } });
  const selects = { from: picker('from', 'First year'), to: picker('to', 'Last year'), topic: picker('topic', 'Topic'), type: picker('type', 'Type of entity') };
  const jump = h('select.field.jump', { 'aria-label': 'Go to a chart', onchange: event => go(event.target.value) }, CHARTS.map(c => h('option', { value: c.name }, c.index)));
  const bar = h('div.filters', { role: 'group', 'aria-label': 'Filters for all charts' }, jump, h('label', 'From', selects.from), h('label', 'to', selects.to), h('label', h('span', 'Topic'), selects.topic), h('label', h('span', 'Naming a'), selects.type), clear, summary);
  const links = new Map(CHARTS.map(c => [c.name, h('a', { href: `#/observatory?chart=${c.name}`, onclick: event => { event.preventDefault(); go(c.name); } }, c.index)]));

  const paired = new Set(PAIRS.flat());
  const sections = CHARTS.flatMap(chart => {
    if (!paired.has(chart)) return [figures.get(chart.name).root];
    const pair = PAIRS.find(([first]) => first === chart);
    return pair ? [h('div.pair-of', pair.map(c => figures.get(c.name).root))] : [];
  });
  const content = h('div.charts', sections);
  root.append(h('div.page', h('header', h('h1', 'Charts'), h('p', 'Every chart shows the same articles. Select something in one and its articles light up in all of them, and in the other views.')),
    bar, h('div.columns', h('nav.index', { 'aria-label': 'Charts on this page' }, [...links.values()]), content)));

  // ── address ──
  const query = extra => new URLSearchParams(Object.entries({ ...extra, ...filters }).filter(([, value]) => value)).toString();
  const address = chart => history.replaceState(null, '', `#/observatory${query({ chart }) ? `?${query({ chart })}` : ''}`);
  let asking = ctx.params.get('chart');
  function go(name) {
    asking = name;
    const smooth = !matchMedia('(prefers-reduced-motion: reduce)').matches;
    address(name);
    figures.get(name)?.root.scrollIntoView({ behavior: smooth ? 'smooth' : 'auto', block: 'start' });
  }

  // ── numbers ──
  let asked, round = 0;
  const settle = async list => { const mine = round; for (const figure of list) { if (mine !== round || ctx.signal.aborted) return; await figure.draw().catch(error => fail([figure], error)); await frame(); } };
  function fail(list, error) {
    if (error.name === 'AbortError' || ctx.signal.aborted) return;
    console.error(error);
    for (const figure of list) {
      figure.stop();
      figure.root.classList.remove('waiting');
      figure.el.style.minHeight = '';
      figure.el.replaceChildren(h('div.empty', { role: 'alert' }, h('p', error.message), h('button.btn', { type: 'button', onclick: load }, 'Try again')));
    }
  }
  function options({ slice }, { topics }) {
    const fill = (select, value, any, choices) => { select.replaceChildren(h('option', { value: '' }, any), ...choices.map(([key, text]) => h('option', { value: key }, text))); select.value = value; };
    const [first, last] = slice.years, years = Array.from({ length: last - first + 1 }, (_none, i) => [String(first + i), String(first + i)]);
    fill(selects.from, filters.from, String(first), years.slice(1));
    fill(selects.to, filters.to, String(last), years.slice(0, -1));
    fill(selects.topic, filters.topic, 'All topics', topics.map(t => [String(t.id), capital(t.name.split(', ')[0])]));
    fill(selects.type, filters.type, 'Any entity', slice.types.map(type => [type, capital(typeName(type))]));
  }
  // Charts that are all dim need a reason: none of what is lit passes the filters
  let within = null;
  function sum() {
    if (!within) return;
    const { articles, of, ids } = within, lit = state.focus && ids.filter(id => state.focus.ids.has(id)).length;
    summary.textContent = (articles === of ? `All ${count(of)} articles` : `${count(articles)} of ${count(of)} articles`) + (lit == null ? '' : `, ${lit ? count(lit) : 'none'} lit`);
  }
  async function load() {
    asked?.abort();
    asked = new AbortController();
    const { signal } = asked, mine = ++round, url = `?${query({})}`;
    all.forEach(figure => figure.root.classList.add('waiting'));
    const by = source => all.filter(figure => figure.chart.source === source);
    const status = get('/api/status', { keep: true });
    const first = Promise.all([get(`/api/observatory/charts${url}`, { signal }), status]).then(([data, known]) => {
      if (mine !== round || ctx.signal.aborted) return null;
      options(data, known);
      within = { ...data.slice, ids: data.time.years.flatMap(year => year.articles) };
      sum();
      clear.hidden = !FILTERS.some(name => filters[name]);
      by('charts').forEach(figure => figure.fill(data));
      return data;
    });
    const second = Promise.all([get(`/api/observatory/meaning${url}`, { signal }), first]).then(([meaning, data]) => {
      if (mine !== round || !data) return;
      by('meaning').forEach(figure => figure.fill({ ...meaning, topics: data.topics }));
    });
    first.catch(() => {}); second.catch(() => {});
    await first.catch(error => fail(all, error));
    await Promise.all([settle(by('charts')), second.then(() => settle(by('meaning')), error => fail(by('meaning'), error))]);
  }
  ctx.after(() => asked?.abort());
  function changed(name) {
    if (filters.from && filters.to && Number(filters.from) > Number(filters.to)) { const other = name === 'from' ? 'to' : 'from'; filters[other] = filters[name]; selects[other].value = filters[name]; }
    address();
    // The charts above change their height; the one that is looked at stays in place
    const stage = root.closest('#stage'), seen = figures.get(jump.value).root, from = seen.getBoundingClientRect().top, down = stage.scrollTop;
    return load().then(() => { if (down > 200 && stage.scrollTop > 0 && !ctx.signal.aborted) stage.scrollTop += seen.getBoundingClientRect().top - from; });
  }

  // ── focus ──
  let waiting;
  ctx.on('focus', () => { sum(); cancelAnimationFrame(waiting); waiting = requestAnimationFrame(() => all.forEach(figure => figure.relight())); });
  ctx.after(() => cancelAnimationFrame(waiting));

  // ── width: the drawer opens, the window changes ──
  let wait, wide = 0;
  const watcher = new ResizeObserver(([entry]) => {
    const now = Math.round(entry.contentRect.width);
    if (Math.abs(now - wide) < 3) return;
    const known = wide; wide = now;
    if (!known) return;
    clearTimeout(wait);
    wait = setTimeout(() => {
      // Those in sight first
      const near = figure => { const box = figure.root.getBoundingClientRect(); return box.bottom > 0 && box.top < innerHeight ? 0 : 1; };
      settle(all.toSorted((a, b) => near(a) - near(b)));
    }, 120);
  });
  watcher.observe(content);
  ctx.after(() => { clearTimeout(wait); watcher.disconnect(); });

  // ── the index follows the page ──
  const seen = new Set();
  const spy = new IntersectionObserver(entries => {
    for (const entry of entries) seen[entry.isIntersecting ? 'add' : 'delete'](entry.target);
    const first = all.find(figure => seen.has(figure.root));
    // Of two side by side, the one that was asked for
    const beside = first && seen.has(figures.get(asking)?.root) && figures.get(asking).root.offsetTop === first.root.offsetTop;
    const here = beside ? asking : first?.chart.name;
    if (!here) return;
    links.forEach((link, name) => link.toggleAttribute('aria-current', name === here));
    jump.value = here;
  }, { root: root.closest('#stage'), rootMargin: `-${Math.max(80, bar.offsetHeight + 40)}px 0px -55% 0px` });
  all.forEach(figure => spy.observe(figure.root));
  ctx.after(() => spy.disconnect());

  const away = event => root.querySelectorAll('details.menu[open]').forEach(menu => { if (!menu.contains(event.target)) menu.open = false; });
  document.addEventListener('pointerdown', away);
  ctx.after(() => document.removeEventListener('pointerdown', away));

  // The page grows while the charts are drawn, so a chart asked for is found again at the end
  const goal = ctx.params.get('chart'), stage = root.closest('#stage');
  let moved = false;
  const mark = () => { moved = true; };
  for (const name of ['wheel', 'pointerdown', 'keydown']) stage.addEventListener(name, mark, { once: true, passive: true });
  await load();
  if (figures.has(goal) && !moved && !ctx.signal.aborted) figures.get(goal).root.scrollIntoView({ block: 'start' });
}
