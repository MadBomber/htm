// The panel, the tools above the graph and the card with a chain. They only
// show the settings and say what was asked for; views/graph.js acts on it.
import { h, s, mark, thing, count, plural, segmented, shorten, KINDS } from '../ui.js';
import { LAYERS, RAMP, caption, reading } from './model.js';

const stroke = color => s('svg', { class: 'kind', viewBox: '0 0 10 10', 'aria-hidden': 'true' }, s('path', { d: 'M0 5h10', stroke: color, 'stroke-width': 2 }));
const section = (title, open, ...content) => h('details.part', { open }, h('summary', title), content);

/** Marks one button of a segmented() as chosen, without telling anyone. */
export const press = (group, at) => [...group.children].forEach((button, i) => button.setAttribute('aria-pressed', String(i === at)));

function toggle(label, on, sign, number, change) {
  const amount = h('b.num', number == null ? '' : count(number));
  const box = h('input', { type: 'checkbox', checked: on, onchange: () => change(box.checked) });
  return { row: h('label.row', box, sign, h('span', label), amount), box, amount };
}

function slider(label, { value, min, max, step, disabled }, show, change) {
  const shown = h('output', show(value));
  const input = h('input', { type: 'range', min, max, step, disabled, oninput: () => { shown.textContent = show(Number(input.value)); change(Number(input.value)); } });
  input.value = value;
  return h('label.slide', h('span', label, shown), input);
}

/** Finds points by words in their label or aliases. order: positions, best first. */
export function finder(model, order) {
  const low = order.map(i => [model.labels[i], ...(model.aliases.get(i) || [])].join('\n').toLowerCase());
  return words => {
    const wanted = words.trim().toLowerCase().split(/\s+/).filter(Boolean), whole = wanted.join(' ');
    if (whole.length < 2) return [];
    const found = order.map((i, k) => [i, low[k]]).filter(([, text]) => wanted.every(word => text.includes(word)));
    // What is called exactly that goes first
    return found.sort(([, a], [, b]) => b.split('\n').includes(whole) - a.split('\n').includes(whole)).map(([i]) => i);
  };
}

const LISTED = 8;
function search(model, find, settings, choose) {
  const results = h('ul.results'), note = h('p.quiet.note', { 'aria-live': 'polite', hidden: true });
  const input = h('input.field', { type: 'search', placeholder: 'Title, entity, tag, fact…', 'aria-label': 'Find a point in the graph', autocomplete: 'off', spellcheck: false });
  let found = [];
  input.addEventListener('input', () => {
    found = find(input.value).filter(i => settings.kinds[model.kindOf[i]]);
    results.replaceChildren(...found.slice(0, LISTED).map(i =>
      h('li', h('button', { type: 'button', onclick: () => choose(i) }, mark(model.kindOf[i]), h('span', shorten(model.labels[i], 110))))));
    note.hidden = input.value.trim().length < 2;
    note.textContent = found.length > LISTED ? `${count(found.length)} found, ${LISTED} listed` : `${found.length} found`;
  });
  input.addEventListener('keydown', event => { if (event.key === 'Enter' && found.length) choose(found[0]); });
  return h('div.find', input, results, note);
}

/**
 * settings: { kinds: {name: on}, layers: {name: { on, count }}, threshold, thickness, grouped, colour, running }
 * act: { choose, topic, fit, run, shake, group, kind, layer, threshold, thickness, colour }
 */
export function panel(model, find, settings, act) {
  const run = h('button.btn', { type: 'button', onclick: () => act.run(!settings.running) });
  const legend = h('div.legend');
  const colour = segmented({ kind: 'Kind', year: 'Year', evidence: 'Evidence' }, settings.colour, act.colour, 'Colour the articles by');
  const group = toggle('Keep topics together', settings.grouped, null, null, act.group);
  const topics = model.clusters.map(({ name, articles }, c) =>
    h('button', { type: 'button', title: name, 'aria-pressed': 'false', onclick: () => act.topic(c) }, h('span', name), h('b.num', articles)));
  const kinds = Object.fromEntries(Object.keys(KINDS).filter(kind => model.kinds[kind]).map(kind =>
    [kind, toggle(KINDS[kind].many, settings.kinds[kind], mark(kind), model.kinds[kind].size, on => act.kind(kind, on))]));
  const layers = Object.fromEntries(Object.entries(LAYERS).map(([name, { title, color }]) =>
    [name, toggle(title, settings.layers[name].on, stroke(color), settings.layers[name].count, on => act.layer(name, on))]));
  const { weights } = model, least = weights.length ? Math.floor(weights.at(-1) * 100) / 100 : 0;

  const el = h('div.controls', { role: 'region', 'aria-label': 'Graph controls' },
    search(model, find, settings, act.choose),
    h('div.buttons', h('button.btn', { type: 'button', onclick: act.fit }, 'Fit'), run, h('button.btn', { type: 'button', onclick: act.shake }, 'Shake up')),
    section('Colour articles by', true, colour, legend),
    section('Topics', innerHeight > 760, group.row, h('div.topics', topics)),
    section('Points', true, Object.values(kinds).map(({ row }) => row)),
    section('Lines', true, Object.values(layers).map(({ row }) => row),
      slider('Similar text, at least', { value: settings.threshold || least, min: least, max: 1, step: 0.01, disabled: !weights.length }, value => value.toFixed(2), act.threshold),
      slider('Line thickness', { value: settings.thickness, min: 0.25, max: 6, step: 0.25 }, value => `${value} px`, act.thickness)),
    h('a.save', { href: '/export/graph.html', download: '' }, 'Save as a page of its own'));

  return {
    el,
    running: on => { run.textContent = on ? 'Pause' : 'Resume'; },
    kind: name => { kinds[name].box.checked = true; },
    topic: chosen => topics.forEach((button, c) => button.setAttribute('aria-pressed', String(c === chosen))),
    lines: (name, number) => { layers[name].amount.textContent = count(number); },
    legend: (by, measure) => legend.replaceChildren(...(measure ? scale(by, measure) : []))
  };
}

const scale = (by, { low, high, open }) => [
  h('div.ramp', { style: { background: `linear-gradient(90deg, ${RAMP.join(', ')})` } }),
  h('div.ends', h('span.num', low), h('span', by === 'year' ? 'published' : 'propositions'), h('span.num', open ? `${high} or more` : high))];

/** What a click does, and what is drawn around the picked point. */
export function tools(settings, act) {
  const choice = segmented({ select: 'Select', lasso: 'Lasso', path: 'Path' }, settings.tool, act.tool, 'What the pointer does');
  const around = segmented({ 0: 'Everything', 1: '1 step', 2: '2 steps' }, '0', key => act.isolate(Number(key)), 'Draw only what is near the selection');
  const note = h('span.hint', { 'aria-live': 'polite' });
  const context = h('div.around', { hidden: true }, h('span', 'Show'), around);
  const open = h('button.btn.toggle', { type: 'button', 'aria-expanded': String(settings.open), onclick: () => act.open(!settings.open) }, 'Controls');
  return {
    el: h('div.tools', open, choice, context, note),
    open: on => open.setAttribute('aria-expanded', String(on)),
    tool: name => press(choice, ['select', 'lasso', 'path'].indexOf(name)),
    isolate: (steps, available) => { context.hidden = !available; press(around, steps); },
    hint: text => { note.textContent = text; note.hidden = !text; }
  };
}

/** How is A connected to B? path: { from, to, chain, mode } */
export function chainCard(model, path, act) {
  const { from, to, chain, mode } = path, name = i => thing(model.kindOf[i], model.ids[i], caption(model, i));
  const steps = chain?.map(({ point, layer }, k) => h('li',
    layer && h('small', { style: { color: LAYERS[layer].color } }, stroke(LAYERS[layer].color), h('span', reading(model, chain[k - 1].point, point, layer))), name(point)));
  return h('section.chain', { 'aria-label': 'How two points are connected' },
    h('header', h('h2', chain ? `Connected in ${plural(chain.length - 1, 'step')}` : 'Not connected'),
      h('button.btn.bare.icon', { type: 'button', 'aria-label': 'Close the chain', onclick: act.close }, '×')),
    segmented({ telling: 'Most telling', short: 'Fewest steps' }, mode, act.mode, 'Which chain'),
    h('p.quiet', mode === 'telling' ? 'Avoids points that everything is connected to, such as “Down syndrome”.' : 'Any line counts the same.'),
    chain ? h('ol', steps) : [h('p', 'No chain of the points and lines that are shown joins these two. Switch more of them on.'), h('ol', h('li', name(from)), h('li', name(to)))]);
}
