// The time slider: how many articles came out in each month, and a moment
// that can be moved or played.
import { h, s, plural } from '../ui.js';

const STEP = 110; // ms for a month while it plays
export const monthName = month => new Date(Math.floor(month / 12), month % 12, 15).toLocaleDateString('en-US', { year: 'numeric', month: 'short' });

/** Months since year 0 of an ISO date, or null. */
export const monthOf = date => date ? Number(date.slice(0, 4)) * 12 + Number(date.slice(5, 7)) - 1 : null;

/** dates: Map of article => ISO date. Gives { first, last, bins: articles in each month } or null. */
export function months(dates) {
  const all = [...dates].map(([article, date]) => [article, monthOf(date)]).filter(([, month]) => month != null);
  if (!all.length) return null;
  const first = Math.min(...all.map(([, month]) => month)), last = Math.max(...all.map(([, month]) => month));
  const bins = Array.from({ length: last - first + 1 }, () => []);
  for (const [article, month] of all) bins[month - first].push(article);
  return { first, last, bins };
}

/** The articles out by month k, and those of the last few months before it. */
export const upTo = ({ bins }, k, recent = 3) => ({ out: new Set(bins.slice(0, k + 1).flat()), recent: new Set(bins.slice(Math.max(0, k + 1 - recent), k + 1).flat()) });

/** moved(k): the month shown, or null when it is off. keep(k): light its articles up in every view. */
export function timeline(range, moved, keep) {
  const { first, bins } = range, end = bins.length - 1, top = Math.max(...bins.map(bin => bin.length)), total = bins.flat().length;
  let at = null, timer = null;
  const bars = bins.map((bin, k) => bin.length ? s('rect', { x: k + 0.12, width: 0.76, y: 1 - bin.length / top, height: bin.length / top }) : null);
  const years = bins.map((_, k) => k).filter(k => (first + k) % 12 === 0);
  const input = h('input', { type: 'range', min: 0, max: end, step: 1, 'aria-label': 'Show the articles published up to this month', oninput: () => { halt(); go(Number(input.value)); } });
  input.value = end;
  const label = h('div.when', { role: 'status' }), play = h('button.btn.icon', { type: 'button', onclick: () => timer ? halt() : start() });
  const keeper = h('button.btn', { type: 'button', onclick: () => { halt(); keep(at); }, title: 'Light these articles up in every view' }, 'Light up');
  const off = h('button.btn.bare.icon', { type: 'button', 'aria-label': 'Show all times', onclick: () => { halt(); go(null); } }, '×');

  function go(k) {
    at = k;
    input.value = k ?? end;
    bars.forEach((bar, i) => bar?.classList.toggle('out', k == null || i <= k));
    const out = k == null ? total : bins.slice(0, k + 1).reduce((sum, bin) => sum + bin.length, 0);
    label.replaceChildren(h('b', k == null ? `${monthName(first).slice(-4)} to ${monthName(first + end).slice(-4)}` : `Up to ${monthName(first + k)}`), h('span.num', k == null ? plural(total, 'article') : `${out} of ${total} articles`));
    input.setAttribute('aria-valuetext', monthName(first + (k ?? end)));
    keeper.hidden = off.hidden = k == null;
    el.classList.toggle('on', k != null);
    moved(k);
  }
  function start() {
    if (at == null || at >= end) go(0);
    timer = setInterval(() => at >= end ? halt() : go(at + 1), STEP);
    dress();
  }
  function halt() { clearInterval(timer); timer = null; dress(); }
  function dress() {
    play.setAttribute('aria-label', timer ? 'Stop' : 'Play the years');
    play.replaceChildren(s('svg', { viewBox: '0 0 12 12', width: 12, height: 12, fill: 'currentColor', 'aria-hidden': 'true' }, s('path', { d: timer ? 'M2 1h3v10H2zM7 1h3v10H7z' : 'M2 0.500l9 5.500-9 5.500z' })));
  }
  const el = h('div.timeline', { role: 'group', 'aria-label': 'Time' }, play,
    h('div.track', s('svg', { viewBox: `0 0 ${bins.length} 1`, preserveAspectRatio: 'none', 'aria-hidden': 'true' }, bars), input,
      h('div.years', { 'aria-hidden': 'true' }, years.map(k => h('span', { style: { left: `${100 * k / bins.length}%` } }, (first + k) / 12)))),
    label, keeper, off);
  dress();
  go(null);
  return { el, stop: halt, off: () => { halt(); go(null); } };
}
