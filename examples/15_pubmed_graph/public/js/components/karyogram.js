// The karyogram: topics drawn as pairs of chromosomes, lined up at the waist.
//
//   const svg = karyogram(topics, { split: 2022, onselect: (kind, id) => …, compact: false });
//   svg.probe({ name, found: [ids], mesh: [ids] })   light its spots; null: none
//   svg.light(set)                                   these articles stand out; null: all alike
//   svg.stop()                                       when it is taken off the page
//
// topics: [{ id, name, articles: [{ id, title, date, entities }] }], largest first.
//
// Both chromosomes of a pair have the same bands: one for each article, oldest
// at the top. The waist is the first day of the year `split`, so what is above
// it is older. A band is brighter the more entities its article names. A probe
// marks the left one where the text names a subject and the right one where
// MeSH lists it. compact leaves out names and spots, for a small picture.
//
// Keys: left and right go from topic to topic, down and up through its bands.
import { s, h, day, plural } from '../ui.js';
import { RAMP } from '../charts.js';

const BAND = 9.5, HALF = 8.4, APART = 14.5, NECK = 8, CAP = 5.5, LABEL = 12, LINE = 15;
const BRIGHTEST = 16; // entities: only a few articles name more
let made = 0;

const STYLE = `
.karyogram { display: block; width: 100%; overflow: visible; font-family: var(--sans); -webkit-tap-highlight-color: transparent; }
.karyogram [role=button] { cursor: pointer; outline: none; }
.karyogram .waist { stroke: var(--line-strong); stroke-width: 1; stroke-dasharray: 1 5; stroke-linecap: round; }
.karyogram .when { fill: var(--ink-3); font-size: 11.5px; font-variant-numeric: tabular-nums; }
.karyogram .number { fill: var(--ink-3); font-size: 12px; font-variant-numeric: tabular-nums; }
.karyogram .name { fill: var(--ink); font-size: 12.5px; }
.karyogram .narrow { font-stretch: 80%; letter-spacing: -.01em; }
.karyogram .rest { fill: var(--ink-3); font-size: 12px; }
.karyogram .glow { opacity: .55; transition: opacity .3s; }
.karyogram .topic-hit { fill: transparent; }
.karyogram .label:is(:hover, :focus-visible) .name { text-decoration: underline; text-underline-offset: 3px; }
.karyogram .label:focus-visible .ring { stroke: var(--link); }
.karyogram .ring { fill: transparent; stroke: transparent; stroke-width: 2; }
.karyogram .topic:has(.label:hover, .label:focus-visible) .glow { opacity: 1; }
.karyogram .band { transition: opacity .3s; }
.karyogram .band .stripe { stroke: transparent; stroke-width: 1.5; stroke-linejoin: round; }
.karyogram .band:is(:hover, :focus-visible) .stripe { stroke: #fff; }
.karyogram .band .leader { stroke: transparent; stroke-width: 1; }
.karyogram .band:is(:hover, :focus-visible) .leader { stroke: var(--ink-2); }
.karyogram.focused .band:not(.lit) { opacity: .16; }
.karyogram.focused .glow { opacity: .1; }
.karyogram.focused .topic.some .glow { opacity: .42; }
.karyogram .body { transition: opacity .3s; }
.karyogram.focused .body { opacity: .5; }
.karyogram.focused .some .body { opacity: .8; }
.karyogram .spot { opacity: 0; transform: scale(.2); transform-box: fill-box; transform-origin: center; transition: opacity .35s, transform .45s var(--ease); }
.karyogram .spot.on { opacity: 1; transform: none; }
.karyogram .pair { transform-origin: 0 0; }
.karyogram.entering .pair { animation: condense .9s var(--ease) both; animation-delay: calc(var(--at) * 38ms); }
.karyogram.entering .label { animation: appear .5s both; animation-delay: calc(var(--at) * 38ms + .35s); }
@keyframes condense { from { opacity: 0; transform: scale(.12, 1.45); } 45% { opacity: 1; } to { opacity: 1; transform: none; } }
@keyframes appear { from { opacity: 0; } }
@media (prefers-reduced-motion: reduce) { .karyogram.entering :is(.pair, .label) { animation: none; } }
.karyogram-tip { position: fixed; left: 0; top: 0; z-index: 40; max-width: min(320px, calc(100vw - 24px)); padding: 9px 12px; pointer-events: none; background: var(--raised);
  border: 1px solid var(--line-strong); border-radius: var(--radius); box-shadow: 0 8px 24px #0008; font-size: 13px; line-height: 1.4; }
.karyogram-tip p { color: var(--ink-2); margin-top: 3px; }`;

// ── shape ──

/** Half the width of a chromosome at y, which runs from top to bottom with the waist at 0. */
export function halfWidth(y, top, bottom) {
  const end = Math.min(y - top, bottom - y);
  const round = end >= HALF ? 1 : Math.sqrt(Math.max(0, 1 - ((HALF - end) / HALF) ** 2));
  return HALF * round * (1 - .45 * Math.exp(-((y / 4.2) ** 2)));
}

/** Where its middle is at y: the two of a pair bend away from each other, each a little differently. */
export function middle(y, side, seed) {
  const bend = 3 + (seed * 7 % 5) * .5, sway = ((seed * 13 + side) % 3) * .7;
  return side * (APART + bend * (y / 80) ** 2) + sway * Math.sin(y / 26);
}

/** An outline of the part from y0 to y1. sag bows its ends, as bands are. */
export function outline(y0, y1, { top, bottom, side, seed, sag = 0 }) {
  const left = [], right = [], steps = Math.max(2, Math.ceil((y1 - y0) / 1.5));
  for (let i = 0; i <= steps; i++) {
    const y = y0 + (y1 - y0) * i / steps, x = middle(y, side, seed), w = halfWidth(y, top, bottom);
    left.push([x - w, y]); right.unshift([x + w, y]);
  }
  const f = ([x, y]) => `${x.toFixed(2)} ${y.toFixed(2)}`, line = points => points.map(f).join('L');
  const bow = y => `Q${f([middle(y, side, seed), y + sag * 2])} `;
  return `M${f(left[0])}${bow(y0)}${line(right.slice().reverse().slice(0, 1))}L${line(right.slice().reverse())}${bow(y1)}${f(left.at(-1))}L${line(left.slice().reverse())}Z`;
}

/** How many columns suit so many topics in this width: rows are full where that is possible. */
export const columns = (width, total, compact) => Math.min(total || 1,
  compact ? Math.max(1, Math.floor(width / 48)) : width >= 1900 ? 18 : width >= 820 ? 9 : width >= 520 ? 6 : 4);

/** Splits the articles, oldest first, at the first day of a year. */
export function arms(articles, split) {
  const sorted = [...articles].sort((a, b) => String(a.date).localeCompare(String(b.date)));
  const older = split ? sorted.filter(article => (article.date || '') < String(split)) : [];
  return { older, newer: sorted.slice(older.length) };
}

function brightness(entities) {
  const at = Math.min(1, entities / BRIGHTEST) * (RAMP.length - 2) + 1, low = Math.min(RAMP.length - 2, Math.floor(at));
  const part = (hex, i) => parseInt(hex.slice(1 + i * 2, 3 + i * 2), 16);
  return `rgb(${[0, 1, 2].map(i => Math.round(part(RAMP[low], i) + (part(RAMP[low + 1], i) - part(RAMP[low], i)) * (at - low))).join(' ')})`;
}

const pen = document.createElement('canvas').getContext('2d');
/** Lines of text no wider than width; what does not fit in `most` lines ends in an ellipsis. */
export function wrap(text, width, most, size) {
  pen.font = `${size}px Archivo, sans-serif`;
  const fits = line => pen.measureText(line).width <= width, lines = [];
  for (const word of text.split(/\s+/)) {
    const longer = lines.length && `${lines.at(-1)} ${word}`;
    if (longer && fits(longer)) lines[lines.length - 1] = longer; else lines.push(word);
  }
  const kept = lines.slice(0, most).map(line => { let cut = line; while (!fits(cut) && cut.length > 2) cut = cut.slice(0, -2) + '…'; return cut; });
  if (lines.length > most) { let last = kept[most - 1]; while (!fits(`${last}…`) && last.length > 1) last = last.slice(0, -1); kept[most - 1] = `${last.replace(/…$/, '')}…`; }
  return kept;
}
const capital = text => text[0].toUpperCase() + text.slice(1);

// ── parts ──

function drawTopic(topic, number, { split, compact, id, choose }) {
  const { older, newer } = arms(topic.articles, split);
  const reach = count => (count ? NECK / 2 + count * BAND + CAP : NECK);
  const top = -reach(older.length), bottom = reach(newer.length), shape = side => ({ top, bottom, side, seed: number });
  const bodies = [-1, 1].map(side => outline(top, bottom, shape(side)));

  const bands = [...older.map((article, i) => [article, -NECK / 2 - (older.length - i) * BAND]), ...newer.map((article, i) => [article, NECK / 2 + i * BAND])].map(([article, y]) => {
    const said = `${article.title}, ${day(article.date)}`, center = y + BAND / 2;
    return s('g', { class: 'band', role: 'button', tabindex: -1, 'aria-label': said, 'data-id': article.id, onclick: () => choose('article', article.id) },
      s('rect', { x: -APART - 14, y, width: 2 * (APART + 14), height: BAND, fill: 'transparent' }),
      s('path', { class: 'leader', d: `M${-APART + HALF + 2} ${center}H${APART - HALF - 2}` }),
      [-1, 1].map(side => s('path', { class: 'stripe', fill: brightness(article.entities), d: outline(y + .55, y + BAND - .55, { ...shape(side), sag: y < 0 ? -.8 : .8 }) })),
      compact ? [] : [-1, 1].map(side => s('g', { class: `spot ${side < 0 ? 'found' : 'mesh'}` },
        s('circle', { cx: middle(center, side, number), cy: center, r: 7.5, fill: `url(#${id}-${side < 0 ? 'found' : 'mesh'})` }),
        s('circle', { cx: middle(center, side, number), cy: center, r: 3, fill: side < 0 ? '#ff8a47' : '#17d6ae', stroke: '#070b13', 'stroke-width': .9 }))));
  });
  const pair = s('g', { class: 'pair' },
    s('g', { class: 'glow', filter: `url(#${id}-glow)` }, bodies.map(d => s('path', { d, fill: '#257de0' }))),
    bodies.map(d => s('path', { class: 'body', d, fill: '#123a78' })), bands,
    // Darker at the edges, as a thing with depth is under the microscope
    bodies.map(d => s('path', { d, fill: 'none', stroke: '#070b13', 'stroke-opacity': .5, 'stroke-width': 1.6, 'pointer-events': 'none' })));
  const label = s('g', { class: 'label', role: 'button', tabindex: -1, 'aria-label': `Topic ${number}: ${topic.name}, ${plural(topic.articles.length, 'article')}`,
    onclick: event => { event.stopPropagation(); choose('topic', topic.id); } });
  const hit = s('rect', { class: 'topic-hit' });
  const group = s('g', { class: 'topic', role: 'group', 'aria-label': topic.name, style: `--at:${number - 1}` }, hit, pair, label);
  hit.addEventListener('click', () => choose('topic', topic.id));
  return { topic, number, group, pair, label, hit, top, bottom, bands };
}

function writeLabel({ topic, number, label }, width, y, compact) {
  if (compact) { label.replaceChildren(s('text', { class: 'number', 'text-anchor': 'middle', y: y + 10 }, number)); return LABEL; }
  const [first, ...rest] = topic.name.split(', ');
  const text = (kind, lines, from) => s('text', { class: kind, 'text-anchor': 'middle' }, lines.map((line, i) => s('tspan', { x: 0, y: from + i * LINE }, line)));
  const narrow = width < 110; // then the letters are narrower too
  const name = wrap(capital(first), narrow ? (width - 4) / .87 : width - 10, narrow ? 4 : 3, 12.5), more = rest.length && width >= 125 ? wrap(rest.join(', '), width - 14, 2, 12) : [];
  const height = (1 + name.length + more.length) * LINE;
  label.replaceChildren(s('rect', { class: 'ring', x: -width / 2 + 2, y: y - 3, width: width - 4, height: height + 8, rx: 5 }),
    text('number', [number], y + LABEL), text(narrow ? 'name narrow' : 'name', name, y + LABEL + LINE), text('rest', more, y + LABEL + LINE * (1 + name.length)));
  return height;
}

const halo = (id, color) => s('radialGradient', { id }, s('stop', { offset: 0, 'stop-color': color, 'stop-opacity': .8 }), s('stop', { offset: .45, 'stop-color': color, 'stop-opacity': .2 }), s('stop', { offset: 1, 'stop-color': color, 'stop-opacity': 0 }));

// ── the whole ──

export function karyogram(topics, { split = null, onselect = () => {}, compact = false } = {}) {
  const id = `karyogram-${++made}`, tip = h('div.karyogram-tip', { hidden: true, role: 'tooltip' });
  const drawn = topics.filter(topic => topic.articles.length).map((topic, i) => drawTopic(topic, i + 1, { split, compact, id, choose: onselect }));
  const lines = s('g', { 'aria-hidden': 'true' });
  const svg = s('svg', { class: 'karyogram entering', role: 'group', 'aria-label': 'Karyogram: each pair of chromosomes is a topic, each band an article. Arrow keys go from topic to topic and through the articles.' },
    s('style', {}, STYLE),
    s('defs', {}, s('filter', { id: `${id}-glow`, x: '-80%', y: '-20%', width: '260%', height: '140%' }, s('feGaussianBlur', { stdDeviation: 7 })),
      halo(`${id}-found`, '#e76624'), halo(`${id}-mesh`, '#00a888')),
    lines, drawn.map(it => it.group));

  let width = 0;
  function fit(now) {
    if (!now || Math.abs(now - width) < 1) return;
    width = now;
    const across = columns(width, drawn.length, compact), margin = compact || !split ? 0 : 30, cell = (width - margin) / across;
    let y = 2;
    lines.replaceChildren();
    for (let from = 0; from < drawn.length; from += across) {
      const row = drawn.slice(from, from + across), waist = y - Math.min(...row.map(it => it.top)), low = waist + Math.max(...row.map(it => it.bottom)) + 8;
      const deep = Math.max(...row.map(it => writeLabel(it, cell, low - waist, compact)));
      row.forEach((it, i) => {
        it.group.setAttribute('transform', `translate(${(margin + cell * (i + .5)).toFixed(1)} ${waist.toFixed(1)})`);
        for (const [name, value] of Object.entries({ x: -cell / 2, y: y - waist, width: cell, height: low - y + deep })) it.hit.setAttribute(name, value);
      });
      if (split) {
        lines.append(s('path', { class: 'waist', d: `M${margin} ${waist}H${width}` }));
        if (!compact) lines.append(s('text', { class: 'when', x: 0, y: waist + 4 }, split));
      }
      y = low + deep + (compact ? 8 : 24);
    }
    svg.setAttribute('height', Math.ceil(y - (compact ? 8 : 18)));
  }
  const watcher = new ResizeObserver(([entry]) => fit(entry.contentRect.width));
  watcher.observe(svg);
  document.fonts?.load('12px Archivo').then(() => { const now = width; width = 0; fit(now); });
  const entered = setTimeout(() => svg.classList.remove('entering'), 900 + 38 * drawn.length + 200);

  // ── tooltip ──
  const articles = new Map(topics.flatMap(topic => topic.articles.map(article => [article.id, article])));
  let probe = null;
  function describe(target) {
    const band = target.closest?.('.band'), at = band ? null : drawn.find(it => it.label.contains(target));
    if (band) {
      const article = articles.get(Number(band.dataset.id)), found = probe?.found.has(article.id), mesh = probe?.mesh.has(article.id);
      return [article.title, `${day(article.date)}. ${article.entities ? `Names ${plural(article.entities, 'entity', 'entities')}.` : 'Names no entity.'}`,
        !compact && (found || mesh) && `${capital(probe.name)}: ${found && mesh ? 'in the text and in MeSH' : found ? 'in the text, not in MeSH' : 'in MeSH, not in the text'}.`];
    }
    return at && [capital(at.topic.name), plural(at.topic.articles.length, 'article')];
  }
  function tell(target, x, y) {
    const [head, ...more] = describe(target) || [];
    tip.hidden = !head;
    if (!head) return;
    if (!tip.isConnected) svg.after(tip);
    tip.replaceChildren(h('strong', head), ...more.filter(Boolean).map(line => h('p', line)));
    const box = tip.getBoundingClientRect();
    const left = x + 18 + box.width > innerWidth - 8 ? x - 18 - box.width : x + 18;
    tip.style.transform = `translate(${Math.max(8, left)}px, ${Math.max(8, Math.min(y + 14, innerHeight - box.height - 8))}px)`;
  }
  svg.addEventListener('pointermove', event => { if (event.pointerType !== 'touch') tell(event.target, event.clientX, event.clientY); });
  svg.addEventListener('pointerleave', () => { tip.hidden = true; });
  svg.addEventListener('focusin', event => { if (!event.target.matches(':focus-visible')) return; const box = event.target.getBoundingClientRect(); tell(event.target, box.right, box.top); });
  svg.addEventListener('focusout', () => { tip.hidden = true; });

  // ── keys: one stop for Tab, arrows inside ──
  drawn[0]?.label.setAttribute('tabindex', 0);
  function go(target) {
    svg.querySelectorAll('[tabindex="0"]').forEach(old => old.setAttribute('tabindex', -1));
    target.setAttribute('tabindex', 0);
    target.focus();
  }
  svg.addEventListener('keydown', event => {
    const at = drawn.findIndex(it => it.group.contains(event.target));
    if (at < 0) return;
    const { bands, label } = drawn[at], band = bands.indexOf(event.target), beside = step => drawn[(at + step + drawn.length) % drawn.length].label;
    const next = { ArrowRight: () => beside(1), ArrowLeft: () => beside(-1), Home: () => drawn[0].label, End: () => drawn.at(-1).label,
      ArrowDown: () => bands[Math.min(band + 1, bands.length - 1)], ArrowUp: () => (band < 0 ? bands.at(-1) : bands[band - 1] || label) }[event.key];
    if (next) { event.preventDefault(); go(next()); }
    else if (event.key === 'Enter' || event.key === ' ') { event.preventDefault(); event.target.dispatchEvent(new MouseEvent('click', { bubbles: true })); }
    else if (event.key === 'Escape') tip.hidden = true;
  });

  // ── what the page may change ──
  svg.probe = now => {
    probe = now && { name: now.name, found: new Set(now.found), mesh: new Set(now.mesh) };
    for (const { bands } of drawn) for (const band of bands) for (const kind of ['found', 'mesh'])
      band.querySelector(`.${kind}`)?.classList.toggle('on', !!probe?.[kind].has(Number(band.dataset.id)));
  };
  svg.light = ids => {
    svg.classList.toggle('focused', !!ids);
    for (const { bands, group } of drawn) {
      for (const band of bands) band.classList.toggle('lit', !!ids?.has(Number(band.dataset.id)));
      group.classList.toggle('some', !!ids && bands.some(band => band.classList.contains('lit')));
    }
  };
  svg.stop = () => { watcher.disconnect(); clearTimeout(entered); tip.remove(); };
  return svg;
}
