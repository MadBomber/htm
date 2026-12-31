// Search: one question, HTM's three ways to look, side by side. Words are on
// the left, meaning on the right, and the hybrid search that joins them is
// between, so the lines run towards what they become.
import { get, events } from '../api.js';
import { focus, select, state } from '../bus.js';
import { h, s, mark, count, day, plural, typeName } from '../ui.js';

export const title = 'Search';

// In the order they stand on the page
const COLUMNS = {
  fulltext: { name: 'By words', how: 'Memories with the words you typed, then ones spelled alike.' },
  hybrid: { name: 'Both together', how: 'Adds up the places from every search.' },
  vector: { name: 'By meaning', how: 'Memories whose embedding is close to your question’s.' }
};
const SOURCES = {
  fulltext: { name: 'words', color: 'var(--c4)' }, vector: { name: 'meaning', color: 'var(--c7)' }, tags: { name: 'tags', color: 'var(--tag)' },
  entities: { name: 'entities', color: 'var(--entity)' }, relationships: { name: 'links', color: 'var(--c5)' }
};
const EXAMPLES = [
  ['obstructive sleep apnea in children', 'Words and meaning agree on most of it.'],
  ['does exercise help people think more clearly', 'No memory has all of these words, so meaning has to help.'],
  ['myeloid leukemia of Down syndrome', 'Words find whole articles, meaning finds single sentences.'],
  ['caregivers under stress', 'Each puts something else first.'],
  ['muscle strength in the last 5 years', 'HTM reads the years from the question.', { timeframe: 'auto' }]
];
const FILTERS = ['scope', 'timeframe', 'now', 'entity', 'entity_type', 'branch', 'branch_mode', 'status', 'min_confidence', 'rerank', 'limit'];
const NARROW = 700;
const place = rank => `${rank}${rank % 100 > 10 && rank % 100 < 14 ? 'th' : { 1: 'st', 2: 'nd', 3: 'rd' }[rank % 10] || 'th'}`;
const seconds = ms => ms == null ? '' : ms < 1000 ? `${ms} ms` : `${(ms / 1000).toFixed(1)} s`;

// How the When field says timeframe: :auto
const FROM_QUESTION = 'from the question';
const typed = (name, value) => name === 'timeframe' && value.toLowerCase() === FROM_QUESTION ? 'auto' : value;
const written = (name, value) => name === 'timeframe' && value === 'auto' ? FROM_QUESTION : value || '';

let last = null; // the last answer, so that coming back to it does not ask HTM again

export async function mount(root, ctx) {
  const asked = Object.fromEntries([...ctx.params].filter(([, value]) => value));
  const board = h('div.board'), plan = h('div.plan', { 'aria-live': 'polite' });
  const form = searchForm(asked, ask);
  let stop = null, wires = null;
  root.append(h('div.page', h('header', h('h1', 'Search'), h('p', 'One question to the memory (HTM), looked up by words, by meaning, and by both together.')), form.element, plan, board));
  ctx.after(() => { stop?.abort(); wires?.stop(); });
  ctx.on('selection', () => markSelected(board));
  get('/api/search/choices', { keep: true }).then(form.offer, () => {});

  if (asked.q) ask(asked, { again: false, entry: 'replaceState' }); else { board.replaceWith(suggestions(example => { form.set(example); ask(example); })); form.input.focus({ preventScroll: true }); }

  // again: false takes the last answer when it was to the same question
  async function ask(request, { again = true, entry = 'pushState' } = {}) {
    stop?.abort();
    wires?.stop();
    const mine = stop = new AbortController(), key = address(request);
    if (location.hash !== key) history[entry](null, '', key);
    root.querySelector('.suggest')?.replaceWith(board);
    const answer = !again && last?.key === key ? last : { key, request, plan: null, columns: {}, done: false };
    const drawn = columns(board, answer);
    wires = connect(board);
    form.busy(true);
    try {
      if (!answer.done) {
        plan.replaceChildren();
        await events('/api/search', request, (name, payload) => {
          if (mine !== stop) return;
          if (name === 'plan') { answer.plan = payload; showPlan(plan, answer); }
          if (name === 'column') { answer.columns[payload.strategy] = payload; drawn.fill(payload); showPlan(plan, answer); wires.draw(); }
        }, { signal: mine.signal });
        answer.done = true;
        if (!Object.values(answer.columns).some(column => column.error)) last = answer;
      } else {
        Object.values(answer.columns).forEach(drawn.fill);
        showPlan(plan, answer);
      }
      wires.draw();
      markSelected(board);
    } catch (error) {
      if (error.name === 'AbortError' || mine !== stop) return;
      wires.stop();
      plan.replaceChildren();
      board.replaceChildren(h('div.empty.wide', { role: 'alert' }, h('p', error.message), h('button.btn', { onclick: () => ask(request) }, 'Try again')));
    } finally { if (mine === stop) form.busy(false); }
  }
}

const address = request => `#/search?${new URLSearchParams(Object.entries(request).filter(([, value]) => value))}`;

// ── the question ──
function searchForm(asked, ask) {
  const input = h('input.field.question', { type: 'search', name: 'q', value: asked.q || '', placeholder: 'What do you want to find?', 'aria-label': 'Question', autocomplete: 'off', maxLength: 1000 });
  const go = h('button.btn.primary', { type: 'submit' }, 'Search');
  const option = (value, text) => h('option', { value }, text);
  const pick = (name, label, choices, note) => h('label', h('span', label), h('select.field', { name }, choices.map(([value, text]) => option(value, text))), note && h('small', note));
  const write = (name, label, props, note) => h('label', h('span', label), h('input.field', { name, autocomplete: 'off', ...props }), note && h('small', note));
  const names = h('datalist', { id: 'search-entities' });
  const times = h('datalist', { id: 'search-times' }, [FROM_QUESTION, 'last year', 'this year', 'last 5 years', 'last 6 months', '2020-01-01..2021-12-31'].map(text => option(text)));
  const more = h('details.more', h('summary', 'More filters', h('span.set')), h('div.filters',
    write('now', 'As if asked on', { type: 'date' }, 'Moves “last year”, and leaves out what came later.'),
    pick('status', 'How it is known', [['', 'Any way'], ['asserted', 'Stated (articles)'], ['extracted', 'Extracted (propositions)'], ['inferred', 'Inferred'], ['hypothesis', 'Hypothesis']]),
    write('min_confidence', 'Confidence at least', { type: 'number', min: 0, max: 1, step: .05, placeholder: 'Any' }, 'HTM takes a memory without a rating as sure. Here none has one.'),
    pick('rerank', 'Adjust the joined order', [['', 'As configured'], ['on', 'Yes'], ['off', 'No']]),
    pick('limit', 'Results in each', [['5', '5'], ['', '10'], ['15', '15'], ['25', '25']])));
  const element = h('form.ask', { role: 'search', onsubmit: event => { event.preventDefault(); if (read().q) ask(read()); else input.focus(); } },
    h('div.line', input, go),
    h('div.filters',
      pick('scope', 'Look in', [['', 'Everything'], ['articles', 'Articles only'], ['propositions', 'Propositions only']]),
      write('timeframe', 'When', { list: 'search-times', placeholder: 'Any time', title: 'Such as “last year”, “2024-01-01..2024-06-30”, or “from the question” to have HTM find it there' }),
      write('entity', 'Mentions', { list: 'search-entities', placeholder: 'Any entity' }),
      pick('entity_type', 'Mentions any', [['', 'No matter']]),
      h('div.branch', pick('branch', 'MeSH branch', [['', 'All of the tree']]), h('label.mode', h('span.sr', 'What the branch does'), h('select.field', { name: 'branch_mode' }, option('', 'only it'), option('prefer', 'prefer it'))))),
    names, times, more);
  const fields = FILTERS.map(name => element.elements.namedItem(name));
  // datalist is read-only as a property, so h() does not set it
  element.elements.namedItem('timeframe').setAttribute('list', 'search-times');
  element.elements.namedItem('entity').setAttribute('list', 'search-entities');
  const read = () => Object.fromEntries([['q', input.value.trim()], ...fields.map(field => [field.name, typed(field.name, field.value.trim())])].filter(([name, value]) => value && (name !== 'branch_mode' || element.elements.namedItem('branch').value)));
  const paint = () => {
    const set = [...more.querySelectorAll('[name]')].filter(field => field.value).length;
    more.querySelector('.set').textContent = set ? `${set} set` : '';
    element.querySelector('.mode').hidden = !element.elements.namedItem('branch').value;
    const only = element.elements.namedItem('scope').value === 'propositions', status = element.elements.namedItem('status');
    status.disabled = only; // propositions are the extracted ones
    if (only) status.value = '';
    for (const field of fields) field.classList.toggle('on', Boolean(field.value));
  };
  const set = request => { input.value = request.q || ''; for (const field of fields) field.value = written(field.name, request[field.name]); paint(); };
  // A changed filter searches again, but only when there is a question
  for (const field of fields) field.addEventListener('change', () => { paint(); if (read().q) ask(read()); });
  set(asked);
  if ([...more.querySelectorAll('[name]')].some(field => field.value)) more.open = true;

  return {
    element, input, set, busy: on => { go.textContent = on ? 'Searching' : 'Search'; element.classList.toggle('busy', on); },
    offer(choices) {
      const now = { entity_type: asked.entity_type, branch: asked.branch };
      names.append(...choices.entities.map(name => option(name)));
      element.elements.namedItem('entity_type').append(...choices.entity_types.map(([type, n]) => option(type, `${typeName(type)} (${n})`)));
      const branch = element.elements.namedItem('branch');
      branch.append(...choices.branches.map(one => option(one.path, `${' '.repeat((one.level - 1) * 4)}${one.label} (${one.articles})`)));
      if (now.branch && !choices.branches.some(one => one.path === now.branch)) branch.append(option(now.branch, now.branch.split(':').at(-1).replaceAll('-', ' ')));
      for (const [name, value] of Object.entries(now)) if (value) element.elements.namedItem(name).value = value;
      const rerank = element.elements.namedItem('rerank');
      rerank.options[0].text = `As configured (${choices.rerank.on ? 'yes' : 'no'})`;
      rerank.after(h('small', choices.rerank.scorer ? 'A model scores the best again.' : `By age and repetition, up to ${Math.round(choices.rerank.bound * 100)}%. Shows an article and its propositions once.`));
      paint();
    }
  };
}

const suggestions = choose => h('section.suggest', h('h2', 'Try one of these'), h('ul', EXAMPLES.map(([q, why, more]) =>
  h('li', h('button', { type: 'button', onclick: () => choose({ q, ...more }) }, h('strong', q), h('span', why))))));

// ── what was asked and found ──
function showPlan(el, { plan, columns: got }) {
  const all = Object.values(got).flatMap(column => column.found), articles = [...new Set(all.map(one => one.article_id))];
  const both = got.fulltext && got.vector && !got.fulltext.error && !got.vector.error ? got.fulltext.found.filter(one => got.vector.found.some(other => other.id === one.id)).length : null;
  const span = plan.from && `${day(plan.from)} to ${day(plan.to)}`;
  const label = `search “${plan.query}”`;
  el.replaceChildren(
    h('p', span && [plan.searched !== plan.query ? ['HTM searched for ', h('strong', plan.searched), ' from '] : 'From ', h('strong', span), '. '],
      plan.unknown_entity && [h('strong', `No entity here is called “${plan.unknown_entity}”`), ', so nothing can match. '],
      both != null && all.length > 0 && (both ? `Words and meaning share ${plural(both, 'memory', 'memories')} of their first ${plan.limit}. ` : `Words and meaning have none of their first ${plan.limit} in common. `),
      plan.narrowed && 'HTM has no filter for tags, so the first 100 are read and those outside the branch are left out. ',
      plan.relevance && 'With a preferred branch HTM orders by relevance (meaning, tags, age and use). The hybrid search then starts from the same memories as meaning and joins nothing.'),
    h('div.do', articles.length > 0 && [
      h('button.btn', { type: 'button', onclick: () => focus(articles, label) }, mark('article'), `Light up ${plural(articles.length, 'article')}`),
      h('a.btn', { href: '#/graph?focus=1', onclick: () => { select(null); focus(articles, label); } }, 'See them in the graph')],
      h('details.call', h('summary', 'As Ruby code'), h('code.mono', plan.call))));
}

// ── the three answers ──
function columns(board, answer) {
  const made = {}, waits = { fulltext: 'Looking for the words', vector: 'Comparing meanings', hybrid: 'A model reads your question for tags first. This takes some seconds.' };
  const pick = h('div.pick', { role: 'group', 'aria-label': 'Which search to show' });
  const show = name => { board.dataset.show = name; for (const button of pick.children) button.setAttribute('aria-pressed', String(button.dataset.name === name)); };
  for (const [name, column] of Object.entries(COLUMNS)) {
    pick.append(h('button.btn.bare', { type: 'button', 'data-name': name, onclick: () => show(name) }, column.name));
    const time = h('span.num.quiet'), body = h('div.body');
    const wait = h('div.wait', h('p', waits[name]), Array.from({ length: 5 }, () => h('i')));
    body.append(wait);
    made[name] = { time, body, element: h(`section.answer.${name}`, h('header', h('h2', column.name, time), h('p', column.how), name === 'hybrid' && legend()), body) };
  }
  board.replaceChildren(pick, ...Object.values(made).map(column => column.element));
  show(board.dataset.show || 'hybrid');
  const fill = payload => {
    const { time, body } = made[payload.strategy];
    // The tag model alone takes longer than this, so HTM had the answer already
    time.textContent = payload.strategy === 'hybrid' && payload.ms != null && payload.ms < 60 && !answer.plan?.relevance ? `${seconds(payload.ms)}, kept from before` : seconds(payload.ms);
    if (payload.error) { body.replaceChildren(h('div.empty', { role: 'alert' }, h('p', payload.error))); return; }
    if (!payload.found.length) { body.replaceChildren(h('div.empty', h('p', 'Nothing found. Use fewer filters or other words.'))); return; }
    const top = Math.max(...payload.found.map(one => strength(one, payload.strategy)));
    const alike = payload.strategy === 'fulltext' && payload.found.every(one => one.match === 'trigram');
    body.replaceChildren(...[alike && h('p.remark', 'None of these has all of the words. They are the ones spelled most alike.'),
      h('ol', payload.found.map((one, i) => h('li', result(one, i + 1, payload.strategy, top))))].filter(Boolean));
  };
  return { fill };
}

const strength = (one, strategy) => one.relevance ?? (strategy === 'hybrid' ? one.points : one.searches[strategy]?.score) ?? 0;

const legend = () => h('details.points', h('summary', Object.entries(SOURCES).slice(0, 4).map(([, source]) => h('span', h('i', { style: { background: source.color } }), source.name))),
  h('p', 'Each search ranks on its own. A first place is worth 16.4 points, a tenth 14.3, a hundredth 6.3. A memory that several searches find collects from each, so it rises. Tags are those a model reads in your question; entities are those your question names. This is called reciprocal rank fusion (RRF).'));

function result(one, rank, strategy, top) {
  const sources = Object.entries(one.searches);
  const why = one.relevance != null ? [meter(one.relevance / 10, 'var(--ink-2)'), h('span', `relevance ${one.relevance.toFixed(1)} of 10`)]
    : strategy === 'hybrid' ? null
    : strategy === 'vector' ? [meter(one.searches.vector?.score, SOURCES.vector.color), h('span', `${(one.searches.vector?.score ?? 0).toFixed(2)} alike`)]
    : one.match === 'trigram' ? [h('span', 'spelled alike')] : [meter(strength(one, strategy) / top, SOURCES.fulltext.color), h('span', 'has every word')];
  const also = one.stands_for.length;
  return h('button.result', { type: 'button', 'data-id': one.id, 'data-kind': one.kind, 'data-article': one.article_id, 'data-stands': one.stands_for.join(' '), onclick: () => select(one.kind, one.id) },
    h('span.rank.num', rank),
    mark(one.kind),
    h('span.text', one.text),
    strategy === 'hybrid' && one.points != null && h('span.fused', { title: `${one.points} points${one.adjusted ? `, then ${one.adjusted > 0 ? '+' : ''}${one.adjusted}% for age and repetition` : ''}` },
      h('span.stack', { style: { width: `${one.points / top * 100}%` } }, sources.map(([name, by]) => h('i', { style: { 'flex-grow': by.points, background: SOURCES[name]?.color } })))),
    h('span.foot', h('span.score', why || sources.map(([name, by]) => h('span.place', { title: `${place(by.rank)} by ${SOURCES[name]?.name}, ${by.points} points` }, h('i', { style: { background: SOURCES[name]?.color } }), h('span.sr', `${SOURCES[name]?.name} `), place(by.rank)))), h('span.from', { title: also > 0 && `Stands for ${plural(also, 'more memory', 'more memories')} of the same article` }, h('span.journal', one.journal), h('span', one.year, also > 0 && `, +${count(also)}`))));
}
const meter = (part, color) => h('span.meter', h('i', { style: { width: `${Math.max(0, Math.min(1, part || 0)) * 100}%`, background: color } }));

function markSelected(board) {
  const now = state.selection;
  for (const one of board.querySelectorAll('.result')) one.toggleAttribute('data-open', Boolean(now) && now.kind === one.dataset.kind && now.id === Number(one.dataset.id));
}

// ── the lines between the columns ──
/** From each memory on the sides to where the hybrid search put it; dashed when it stands there within its article's place. */
function connect(board) {
  const svg = s('svg', { class: 'wires', 'aria-hidden': 'true' });
  let known = new Set(), frame = 0;
  const rows = name => [...board.querySelectorAll(`.${name} .result`)];
  function draw() {
    svg.remove();
    svg.replaceChildren();
    if (board.clientWidth < NARROW) return;
    const origin = board.getBoundingClientRect(), middle = rows('hybrid');
    const next = new Set();
    for (const [name, source] of [['fulltext', SOURCES.fulltext], ['vector', SOURCES.vector]]) {
      for (const from of rows(name)) {
        const same = middle.find(row => row.dataset.id === from.dataset.id), to = same || middle.find(row => row.dataset.stands.split(' ').includes(from.dataset.id));
        if (!to) continue;
        const a = from.getBoundingClientRect(), b = to.getBoundingClientRect(), left = name === 'fulltext';
        const x1 = (left ? a.right : a.left) - origin.left, x2 = (left ? b.left : b.right) - origin.left, y1 = a.top + 20 - origin.top, y2 = b.top + 20 - origin.top, bend = (x2 - x1) * .5;
        const key = `${name}-${from.dataset.id}`;
        next.add(key);
        svg.append(s('g', { class: known.has(key) ? '' : 'new', 'data-from': from.dataset.id, 'data-to': to.dataset.id, stroke: source.color, fill: source.color },
          s('path', { d: `M${x1} ${y1}C${x1 + bend} ${y1} ${x2 - bend} ${y2} ${x2} ${y2}`, pathLength: same ? 1 : null, class: same ? 'same' : 'within' }),
          s('circle', { cx: x1, cy: y1, r: 3 }), s('circle', { cx: x2, cy: y2, r: 3 })));
      }
    }
    known = next;
    board.append(svg);
  }
  // What the pointer or the keyboard is on, with its lines and the rest of its article
  const light = event => {
    const row = event.type === 'pointerleave' || (event.type === 'focusin' && !event.target.matches(':focus-visible')) ? null : event.target.closest?.('.result');
    board.classList.toggle('tracing', Boolean(row));
    if (!row) return;
    const linked = new Set([row.dataset.id]);
    for (const g of svg.children) if (g.dataset.from === row.dataset.id || g.dataset.to === row.dataset.id) { linked.add(g.dataset.from); linked.add(g.dataset.to); }
    for (const g of svg.children) g.classList.toggle('lit', linked.has(g.dataset.from) && linked.has(g.dataset.to));
    for (const other of board.querySelectorAll('.result')) other.classList.toggle('lit', linked.has(other.dataset.id) || other.dataset.article === row.dataset.article);
  };
  const soon = () => { cancelAnimationFrame(frame); frame = requestAnimationFrame(draw); };
  const watcher = new ResizeObserver(soon);
  watcher.observe(board);
  for (const name of ['pointerover', 'pointerleave', 'focusin']) board.addEventListener(name, light);
  const off = event => { if (!board.contains(event.relatedTarget)) board.classList.remove('tracing'); };
  board.addEventListener('focusout', off);
  return { draw: soon, stop() {
    cancelAnimationFrame(frame); watcher.disconnect(); svg.remove(); board.classList.remove('tracing');
    for (const name of ['pointerover', 'pointerleave', 'focusin']) board.removeEventListener(name, light);
    board.removeEventListener('focusout', off);
  } };
}
