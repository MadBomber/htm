// The drawer: everything about one thing. main.js calls show() for each
// selection. It keeps its own trail, so back and forward work inside it.
import { get } from '../api.js';
import { on, select } from '../bus.js';
import { h, s, mark, KINDS } from '../ui.js';
import { article } from '../drawer/article.js';
import { entity } from '../drawer/entity.js';
import { proposition } from '../drawer/proposition.js';
import { tag } from '../drawer/tag.js';
import { topic } from '../drawer/topic.js';

const MADE = { article, entity, proposition, tag, topic };
const PLURAL = { article: 'articles', entity: 'entities', proposition: 'propositions', tag: 'tags', topic: 'topics' };

let trail = [], at = -1;   // where the drawer has been: { kind, id, scroll }
let asked = null;          // stops the request a later selection replaces
let opener = null;         // what had the keyboard before the drawer opened
let watcher = null;

const same = (a, b) => a && b && a.kind === b.kind && a.id === b.id;
const arrow = d => s('svg', { viewBox: '0 0 16 16', 'aria-hidden': 'true' }, s('path', { d }));

/** Where the trail goes with this step: a step to where it already is keeps it, a new one cuts off what is ahead. */
export function follow(steps, position, next) {
  if (same(steps[position], next)) return { steps, position };
  if (same(steps[position - 1], next) && next.back) return { steps, position: position - 1 };
  if (same(steps[position + 1], next) && next.forward) return { steps, position: position + 1 };
  const kept = [...steps.slice(0, position + 1), { kind: next.kind, id: next.id, scroll: 0 }];
  return { steps: kept, position: kept.length - 1 };
}

let going = {}; // set by the two arrows, read by the show() they cause
function move(element, by) {
  const to = trail[at + by];
  if (!to) return;
  trail[at].scroll = element.scrollTop;
  going = by < 0 ? { back: true } : { forward: true };
  select(to.kind, to.id);
}

on('selection', now => {
  if (now) return;
  asked?.abort();
  watcher?.disconnect();
  trail = []; at = -1;
  if (opener?.isConnected) opener.focus({ preventScroll: true });
  opener = null;
});

/** @param element the drawer  @param thing { kind, id } */
export async function show(element, { kind, id }) {
  const first = !element.querySelector('.drawer-body'), active = document.activeElement;
  if (first) opener = active === document.body ? null : active;
  // The keyboard follows when it was used to get here, or when what had it goes away. A pointer on a map stays there.
  const take = element.contains(active) || active === document.body || active?.matches('button:focus-visible, a:focus-visible') || matchMedia('(max-width: 1100px)').matches;
  if (!first && trail[at] && !going.back && !going.forward) trail[at].scroll = element.scrollTop;
  ({ steps: trail, position: at } = follow(trail, at, { kind, id, ...going }));
  going = {};

  asked?.abort();
  const mine = asked = new AbortController();
  if (first) element.replaceChildren(frame(element, kind, {}), h('div.drawer-body.waiting', h('i'), h('i'), h('i'), h('i')));
  // What is shown stays until the next is here; it only dims when that takes long
  const dim = setTimeout(() => element.classList.add('busy'), 160);
  try {
    const it = await get(`/api/${PLURAL[kind]}/${id}`, { signal: mine.signal });
    if (mine !== asked) return;
    fill(element, kind, it, take);
  } catch (error) {
    if (error.name === 'AbortError' || mine !== asked) return;
    element.replaceChildren(frame(element, kind, {}), h('div.drawer-body', h('div.empty', { role: 'alert' }, h('p', error.message),
      h('button.btn', { onclick: () => { element.replaceChildren(); show(element, { kind, id }); } }, 'Try again'))));
  } finally {
    clearTimeout(dim);
    if (mine === asked) element.classList.remove('busy');
  }
}

function fill(element, kind, it, take) {
  const made = MADE[kind](it);
  const heading = h('h2', { tabIndex: -1 }, made.name || it.name);
  const body = h('div.drawer-body', h('div.lead', heading, made.before), h('div.actions', made.actions), made.parts);
  const top = frame(element, kind, { name: it.name, note: made.kindNote, color: made.color });
  element.replaceChildren(top, body);
  element.scrollTop = trail[at]?.scroll || 0;
  if (take) heading.focus({ preventScroll: true });
  // The name moves into the bar when its own line is scrolled away
  watcher?.disconnect();
  watcher = new IntersectionObserver(([seen]) => top.classList.toggle('named', !seen.isIntersecting), { root: element, rootMargin: '-52px 0px 0px 0px' });
  watcher.observe(heading);
}

function frame(element, kind, { name, note, color }) {
  const step = (by, label, d) => h('button.btn.bare.icon', { type: 'button', disabled: !trail[at + by], title: label, 'aria-label': label, onclick: () => move(element, by) }, arrow(d));
  return h('div.drawer-top',
    step(-1, 'Back', 'M10 3L5 8l5 5'), step(1, 'Forward', 'M6 3l5 5-5 5'),
    h('div.what', h('span.kind-name', mark(kind, color), KINDS[kind].one, note && h('span.quiet', note)), h('span.short', { 'aria-hidden': 'true' }, mark(kind, color), h('span', name))),
    h('button.btn.bare.icon', { type: 'button', title: 'Close (Esc)', 'aria-label': 'Close the details', onclick: () => select(null) }, arrow('M4 4l8 8M12 4l-8 8')));
}
