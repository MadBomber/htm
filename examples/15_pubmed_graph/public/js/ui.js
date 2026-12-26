// Small parts the views are made of.
import { select } from './bus.js';

/** h('button.btn.primary', { onclick, disabled, 'aria-label': … }, 'Text', node, [nodes]) */
export function h(what, props, ...children) {
  const [tag, ...classes] = what.split('.');
  const made = document.createElement(tag || 'div');
  if (classes.length) made.className = classes.join(' ');
  if (props && (typeof props !== 'object' || props instanceof Node || Array.isArray(props))) { children.unshift(props); props = null; }
  for (const [name, value] of Object.entries(props || {})) {
    if (value == null || value === false) continue;
    if (name.startsWith('on')) made.addEventListener(name.slice(2), value);
    else if (name === 'style' && typeof value === 'object') for (const [rule, set] of Object.entries(value)) made.style.setProperty(rule, set);
    else if (name in made && !name.includes('-') && name !== 'list') made[name] = value;
    else made.setAttribute(name, value === true ? '' : value);
  }
  made.append(...children.flat(Infinity).filter(child => child != null && child !== false));
  return made;
}

/** SVG elements: s('circle', { cx: 5, cy: 5, r: 2 }) */
export function s(tag, attributes = {}, ...children) {
  const made = document.createElementNS('http://www.w3.org/2000/svg', tag);
  for (const [name, value] of Object.entries(attributes)) {
    if (value == null || value === false) continue;
    if (name.startsWith('on')) made.addEventListener(name.slice(2), value); else made.setAttribute(name, value);
  }
  made.append(...children.flat(Infinity).filter(child => child != null && child !== false));
  return made;
}

// ── Kinds: the same colour and shape everywhere ──
export const KINDS = {
  article: { one: 'Article', many: 'Articles', color: '#338ced' },
  proposition: { one: 'Proposition', many: 'Propositions', color: '#8a97ab' },
  entity: { one: 'Entity', many: 'Entities', color: '#e76624' },
  tag: { one: 'Tag', many: 'Tags', color: '#00a888' },
  topic: { one: 'Topic', many: 'Topics', color: '#e9eef6' },
  robot: { one: 'Robot', many: 'Robots', color: '#e9eef6' }
};
// Entity types in a fixed order; a type keeps its colour whatever is filtered
export const ENTITY_TYPES = {
  disease: '#338ced', chemical: '#e76624', gene: '#00a888', biological_process: '#d28e05',
  anatomy: '#e24d8b', cell_type: '#0aac23', variant: '#9887ef', species: '#eb6263'
};
export const typeName = type => String(type || 'other').replaceAll('_', ' ');

const SHAPES = {
  article: () => s('circle', { cx: 5, cy: 5, r: 4.5 }), proposition: () => s('circle', { cx: 5, cy: 5, r: 2.8 }),
  entity: () => s('path', { d: 'M5 0l5 5-5 5-5-5z' }), tag: () => s('rect', { x: .8, y: .8, width: 8.4, height: 8.4 }),
  topic: () => s('rect', { x: 2.5, y: 0, width: 5, height: 10, rx: 2.5 }), robot: () => s('circle', { cx: 5, cy: 5, r: 3.5, fill: 'none', stroke: '#e9eef6', 'stroke-width': 2 })
};
export const mark = (kind, color = KINDS[kind].color) => s('svg', { class: 'kind', viewBox: '0 0 10 10', fill: color, 'aria-hidden': 'true' }, SHAPES[kind]());

/** A button that opens the thing in the drawer. */
export const thing = (kind, id, label, color) =>
  h('button.thing', { type: 'button', onclick: () => select(kind, id) }, mark(kind, color), h('span', label));

// ── Words and numbers ──
export const count = number => Number(number).toLocaleString('en-US');
export const plural = (number, one, many = `${one}s`) => `${count(number)} ${Number(number) === 1 ? one : many}`;
export const capital = text => text ? text[0].toUpperCase() + text.slice(1) : '';
export const shorten = (text, max) => text.length > max ? text.slice(0, max - 1).trimEnd() + '…' : text;
export const day = iso => iso ? new Date(`${iso.slice(0, 10)}T12:00`).toLocaleDateString('en-US', { year: 'numeric', month: 'short', day: 'numeric' }) : '';

export function toast(message, bad = false) {
  const made = h('div.toast' + (bad ? '.bad' : ''), message);
  document.getElementById('toasts').append(made);
  setTimeout(() => made.remove(), bad ? 9000 : 4000);
}

/** Shows a glow in el while promise is open; an error is written there with a way to try again. */
export async function loading(el, work, retry) {
  el.classList.add('loading');
  try { return await work; } catch (error) {
    if (error.name !== 'AbortError') el.replaceChildren(h('div.empty', { role: 'alert' }, h('p', error.message), retry && h('button.btn', { onclick: retry }, 'Try again')));
    throw error;
  } finally { el.classList.remove('loading'); }
}

/** segmented({ all: 'All', mesh: 'MeSH' }, 'all', key => …) */
export function segmented(choices, chosen, change, label) {
  const group = h('div.segmented', { role: 'group', 'aria-label': label });
  for (const [key, text] of Object.entries(choices)) {
    group.append(h('button', { type: 'button', 'aria-pressed': String(key === chosen), onclick: event => {
      for (const button of group.children) button.setAttribute('aria-pressed', String(button === event.currentTarget));
      change(key);
    } }, text));
  }
  return group;
}
