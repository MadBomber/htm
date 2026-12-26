// A case of the caretakers: the things side by side, and how alike they are.
import { h, s, thing, KINDS, ENTITY_TYPES } from '../ui.js';
import { wordDiff } from './diff.js';

export const LETTERS = 'ABCDEFGHIJKL';
const colour = side => ENTITY_TYPES[side.type] || KINDS[side.kind].color;

/** Two probes under the microscope: the more alike, the more they cover each
 *  other. Without a number they stand apart with a line between them. */
function overlap(kase) {
  const [a, b] = kase.sides, r = 14, known = kase.alike != null;
  const apart = known ? 2 * r * (1 - Math.min(1, Math.max(0, kase.alike))) * 1.6 + 7 : 2 * r + 10;
  const spot = (side, x, name) => s('circle', { class: `spot ${name}`, cx: x, cy: 18, r, fill: colour(side) });
  return s('svg', { class: 'overlap', viewBox: '0 0 72 36', role: 'img', 'aria-label': kase.why },
    !known && s('path', { d: `M${36 - apart / 2 + r} 18H${36 + apart / 2 - r}`, class: 'tie' }), spot(a, 36 - apart / 2, 'one'), spot(b || a, 36 + apart / 2, 'two'));
}

const length = pieces => pieces.reduce((sum, { text }) => sum + text.length, 0);
/** Marks only help where most is the same: two different sentences would be all marks */
const marked = pieces => {
  const most = length(pieces.filter(piece => !piece.own)) >= length(pieces) * .45;
  return pieces.map(({ text, own }) => own && most ? h('mark', text) : text);
};

/** The case: its sides, with the words marked that the other side lacks. In a
 *  group, each of the others is compared with the first. */
export function pair(kase) {
  const [first, ...others] = kase.sides;
  const group = others.length > 1;
  const texts = group ? [[first.text], ...others.map(other => marked(wordDiff(first.text, other.text)[1]))]
                      : others.length ? wordDiff(first.text, others[0].text).map(marked) : [[first.text]];
  const made = kase.sides.map((side, at) => sideOf(side, texts[at], kase.sides.length > 1 ? LETTERS[at] : null));
  if (!group) return h('div.pair', made[0], overlap(kase), made.slice(1));
  return h('div.pair.group', made[0], overlap(kase), h('div.others', made.slice(1)));
}

function sideOf(side, text, letter) {
  const long = side.text.length > 420;
  const body = h(`p.words.${side.kind}${long ? '.long' : ''}`, text);
  const open = long && h('button.more', { type: 'button', 'aria-expanded': 'false', onclick: event => {
    const all = body.classList.toggle('all');
    event.currentTarget.textContent = all ? 'Show less' : 'Show all';
    event.currentTarget.setAttribute('aria-expanded', String(all));
  } }, 'Show all');
  const named = ['tag', 'entity'].includes(side.kind);
  return h('div.side', { 'data-id': side.id },
    h('div.head', letter && h('b.letter', letter), thing(side.kind, side.id, named ? side.facts[0] : side.name, colour(side))),
    body, open,
    side.also?.length ? h('p.also', `Also called ${side.also.slice(0, 4).join(', ')}`) : null,
    h('p.facts', (named ? side.facts.slice(1) : side.facts).join(' · ')),
    side.examples?.length ? h('ul.examples', { 'aria-label': 'Found in' }, side.examples.map(text => h('li', text))) : null);
}

/** Shows what was decided on the pair itself: { id: keep | go | note } */
export function decide(row, marks = {}, verdict = '') {
  row.dataset.verdict = verdict;
  for (const side of row.querySelectorAll('.side')) {
    side.dataset.fate = marks[side.dataset.id] || '';
    side.querySelector('.fate')?.remove();
    const words = { keep: 'stays', go: 'goes', note: 'noted' }[marks[side.dataset.id]];
    if (words) side.querySelector('.head').append(h('span.fate', words));
  }
  const first = row.querySelector('.side');
  row.dataset.goes = Object.values(marks).includes('go') ? (first?.dataset.fate === 'go' ? 'one' : 'two') : '';
}

/** Text of a robot, with "memory 4100" made into the letter of that side */
export function withLetters(text, sides) {
  const parts = text.split(/((?:\b(?:[Mm]emor(?:y|ies)|[Ee]ntity|[Rr]ecord|[Nn]ode|id)\s+)?#?\b\d+\b)/);
  return parts.map(part => {
    const id = part.match(/\d+$/)?.[0], at = id ? sides.findIndex(side => String(side.id) === id) : -1;
    return at < 0 ? part : h('b.letter', { title: sides[at].name }, LETTERS[at]);
  });
}
