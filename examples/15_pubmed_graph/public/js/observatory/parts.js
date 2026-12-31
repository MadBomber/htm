// What the charts share: which articles are lit, what a click does, and sizes.
//
// A row of a chart has `articles`, the ids it stands for. lighten() adds
//   on    whether any of them is lit (true for all when nothing is)
//   lit   how many are
//   chosen  on, because something is lit
import { state, focus, select } from '../bus.js';
import { count, plural } from '../ui.js';

export const VEGA = 'https://vega.github.io/schema/vega/v6.json';
export const INK = '#e9eef6', INK2 = '#a3b1c6', FIELD = '#070b13', LINE = '#24324a', ARTICLE = '#338ced', GREY = '#8a97ab';
export const DIM = .16;
// On the light end of the ramp text is dark
export const DARK_INK = '#070b13';

export function lighten(rows) {
  const lit = state.focus?.ids;
  return rows.map(row => {
    const found = lit ? row.articles.filter(id => lit.has(id)).length : row.articles.length;
    return { ...row, on: found > 0, lit: found, chosen: Boolean(lit) && found > 0 };
  });
}

/** Lights up articles, or stops when they are the ones already lit. */
export function light(articles, label) {
  const now = state.focus;
  const same = now && now.ids.size === articles.length && articles.every(id => now.ids.has(id));
  focus(same ? null : articles, label);
}

/** Opens a thing and lights up the articles it is in. */
export function open(kind, id, articles, label) {
  select(kind, id);
  if (articles) focus(articles, kind === 'topic' ? capital(label) : label);
}

export const opacity = (bright = 1) => ({ condition: { test: 'datum.on', value: bright }, value: DIM });
export const percent = part => `${Math.round(part * 100)}%`;
export const articles = number => plural(number, 'article');
export const capital = text => text.charAt(0).toUpperCase() + text.slice(1);
/** A topic's name inside a sentence; one that starts with an acronym or a name keeps its capital. */
export const middled = text => /^[A-Z][a-z]+ [A-Z]/.test(text) || /^[A-Z]{2}/.test(text) ? text : text.charAt(0).toLowerCase() + text.slice(1);
export const list = words => words.length < 2 ? words.join('') : `${words.slice(0, -1).join(', ')} and ${words.at(-1)}`;
export const month = iso => new Date(`${iso}T12:00`).toLocaleDateString('en-US', { year: 'numeric', month: 'short' });
export { count, plural };
export { day } from '../ui.js';

let pen;
/** @returns the width of text in the charts' font */
export function measure(text, size = 12, weight = 400) {
  pen ??= document.createElement('canvas').getContext('2d');
  pen.font = `${weight} ${size}px Archivo, system-ui, sans-serif`;
  return pen.measureText(text).width;
}

/** Cuts text to a width, at a word when it can. */
export function fit(text, width, size = 12, weight = 400) {
  if (measure(text, size, weight) <= width) return text;
  let cut = text;
  while (cut.length > 1 && measure(`${cut}…`, size, weight) > width) cut = cut.slice(0, -1);
  const word = cut.lastIndexOf(' ');
  return `${(word > cut.length * .6 ? cut.slice(0, word) : cut).trimEnd()}…`;
}
