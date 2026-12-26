// What the kinds of things in the drawer have in common.
import { select, focus, state, on } from '../bus.js';
import { h, s, mark, thing, count, plural, typeName, ENTITY_TYPES } from '../ui.js';

export const typeColor = type => ENTITY_TYPES[type] || 'var(--ink-2)';
export const upper = text => text ? text[0].toUpperCase() + text.slice(1) : '';
export const entityThing = entity => thing('entity', entity.id, entity.name, typeColor(entity.type));

/** A part with a heading; nothing when there is nothing in it. */
export function section(title, note, ...content) {
  const kept = content.flat(Infinity).filter(Boolean);
  return kept.length ? h('section.part', h('h3', title, note != null && h('span.note', note)), kept) : null;
}

/** The first few of a long list, and a button for the others. make(item) gives a list item's content. */
export function list(items, make, { first = 6, className = 'plain', what = '' } = {}) {
  if (!items.length) return null;
  const ul = h(`ul.${className}`, items.slice(0, first).map(item => h('li', make(item))));
  if (items.length <= first + 1) { ul.append(...items.slice(first).map(item => h('li', make(item)))); return ul; }
  const all = h('button.btn.bare.all', { type: 'button', onclick: () => {
    const rest = items.slice(first).map(item => h('li', make(item)));
    ul.append(...rest);
    all.remove();
    rest[0].querySelector('button')?.focus({ preventScroll: true });
  } }, `Show all ${count(items.length)}${what && ` ${what}`}`);
  return [ul, all];
}

export const articleList = (articles, first = 6) => list(articles, article =>
  [thing('article', article.id, article.name), h('small', [article.journal, article.year].filter(Boolean).join(', '))], { first, className: 'things', what: 'articles' });

/** Text whose entity names the server found: [[text], [text, entity id], …].
 *  live makes the names buttons; inside a button they are only coloured. */
export function marked(pieces, types, live = true) {
  return pieces.map(([text, id]) => {
    if (id == null) return text;
    const type = types.get(id), props = { style: { '--of': typeColor(type) }, title: typeName(type) };
    return live ? name(id, text, type) : h('span.name', props, text);
  });
}
/** An entity's name in running text. A real button would not break over two lines. */
export function name(id, text, type) {
  const open = () => select('entity', id);
  return h('span.name.live', { role: 'button', tabIndex: 0, title: typeName(type), style: { '--of': typeColor(type) }, onclick: open,
    onkeydown: event => { if (event.key === 'Enter' || event.key === ' ') { event.preventDefault(); open(); } } }, text);
}
export const typesOf = entities => new Map(entities.map(entity => [entity.id, entity.type]));

/** An abstract in paragraphs. Its headings ("RESULTS:") become plain ones. */
export function paragraphs(pieces, types) {
  const made = [[]];
  for (const [text, id] of pieces) {
    if (id != null) { made.at(-1).push([text, id]); continue; }
    text.split(/\n\s*\n/).forEach((part, i) => { if (i) made.push([]); if (part) made.at(-1).push([part]); });
  }
  return made.filter(parts => parts.length).map(parts => {
    const heading = parts[0].length === 1 && parts[0][0].match(/^\s*([A-Z][A-Z ,/&-]{3,60}):\s*/);
    if (!heading) return h('p', marked(parts, types));
    return h('p', h('strong', upper(heading[1].toLowerCase()), ' '), marked([[parts[0][0].slice(heading[0].length)], ...parts.slice(1)], types));
  });
}

/** Articles over the years, one bar a year. The line below says what the pointer is on. */
export function years(pairs, color = 'var(--article)') {
  const total = pairs.reduce((sum, [, n]) => sum + n, 0);
  if (!total) return null;
  const most = Math.max(...pairs.map(([, n]) => n)), W = 372, H = 44, step = W / pairs.length;
  const rest = `${pairs[0][0]} to ${pairs.at(-1)[0]}, at most ${most} a year`;
  const says = h('small', rest);
  const chart = s('svg', { viewBox: `0 0 ${W} ${H + 1}`, role: 'img', 'aria-label': `Articles by year: ${pairs.map(pair => pair.join(': ')).join(', ')}` },
    pairs.map(([year, n], i) => {
      const height = n ? Math.max(3, n / most * H) : 1;
      return s('g', { onpointerenter: () => { says.textContent = `${year}: ${plural(n, 'article')}`; }, onpointerleave: () => { says.textContent = rest; } },
        s('rect', { x: i * step, y: 0, width: step, height: H + 1, fill: 'transparent' }),
        s('rect', { class: 'bar', x: i * step + 1, y: H + 1 - height, width: step - 2, height, rx: n ? 1.5 : 0, fill: n ? color : 'var(--line-strong)' }));
    }));
  return h('figure.years', chart, h('figcaption', says));
}

/** Term and value pairs. A value that is missing is left out. */
export const facts = pairs => h('dl.facts', pairs.filter(([, value]) => value != null && value !== '').map(([term, value]) => h('div', h('dt', term), h('dd', value))));

/** Lights these articles up in every view, and stops it when they are lit already. */
export function lightUp(ids, label, words = ids.length === 1 ? 'Light up' : `Light up ${plural(ids.length, 'article')}`) {
  const mine = new Set(ids);
  const lit = () => state.focus?.ids.size === mine.size && [...mine].every(id => state.focus.ids.has(id));
  const button = h('button.btn', { type: 'button', onclick: () => lit() ? focus(null) : focus(ids, label) });
  const paint = () => {
    button.setAttribute('aria-pressed', String(lit()));
    button.replaceChildren(mark('article'), lit() ? 'Lit up' : words);
  };
  const stop = on('focus', () => button.isConnected ? paint() : stop());
  paint();
  return button;
}
export const go = (address, text) => h('a.btn', { href: address }, text);

/** How HTM knows a memory and what it did with it. */
export function memoryPart(memory, day) {
  if (!memory?.id) return null;
  const known = { stated: 'Stated by its source', extracted: 'Extracted from the article', inferred: 'Inferred', hypothesis: 'A hypothesis' }[memory.known] || memory.known;
  return section('In HTM', null, facts([
    ['How it is known', known],
    ['Confidence', memory.confidence == null ? 'Not rated' : `${Math.round(memory.confidence * 100)}%`],
    ['State', upper(memory.status)],
    ['Recalled', memory.access_count ? plural(memory.access_count, 'time') : 'Never'],
    ['Stored', memory.restated_count > 1 ? `${day(memory.created_at)}, stated ${memory.restated_count} times` : day(memory.created_at)],
    ['Length', plural(memory.token_count, 'token')],
    ['Embedding', memory.model ? h('span', h('span.mono', memory.model.replace(/^text-embedding-/, '')), memory.embedding_dimension && `, ${memory.embedding_dimension} numbers`) : 'None'],
    ['Memory', h('span.mono', `#${memory.id}`)]
  ]));
}
