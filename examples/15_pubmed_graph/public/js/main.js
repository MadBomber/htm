// The frame around the views: the rail, the address, ⌘K, the focus chip and
// the drawer. A view is a module in views/ with
//
//   export const title = 'Graph';
//   export async function mount(root, ctx) { … }   // ctx: { params, signal, on, after }
//   export function unmount() { … }                // optional
//
// ctx.params  the address's query (#/graph?topic=3)    ctx.signal  aborted when the view is left
// ctx.on      bus.on that stops by itself              ctx.after(fn)  run fn when the view is left
import { get, refresh } from './api.js';
import { state, on, focus, select } from './bus.js';
import { h, s, mark, plural, shorten } from './ui.js';
import { openPalette } from './components/palette.js';

const icon = (...paths) => s('svg', { viewBox: '0 0 24 24', 'aria-hidden': 'true' }, paths.map(d => s('path', { d })));
const VIEWS = {
  overview: { name: 'Overview', icon: () => icon('M8 3c0 5 3 6 3 9s-3 4-3 9', 'M16 3c0 5-3 6-3 9s3 4 3 9') },
  graph: { name: 'Graph', icon: () => icon('M6 6m-2.5 0a2.5 2.5 0 1 0 5 0a2.5 2.5 0 1 0-5 0', 'M18 8m-2.5 0a2.5 2.5 0 1 0 5 0a2.5 2.5 0 1 0-5 0', 'M10 18m-2.5 0a2.5 2.5 0 1 0 5 0a2.5 2.5 0 1 0-5 0', 'M8.4 6.6l7.2 1', 'M7 8.3l2.2 7.3', 'M16.5 10l-4.8 6.200') },
  knowledge: { name: 'Knowledge', icon: () => icon('M12 3l4 4-4 4-4-4z', 'M5 14l3 3-3 3-3-3z', 'M19 14l3 3-3 3-3-3z', 'M9.500 9.500l-3 5', 'M14.500 9.500l3 5', 'M8.500 17h7') },
  observatory: { name: 'Charts', icon: () => icon('M4 20V4', 'M4 20h16', 'M8 16v-4', 'M12.500 16V7', 'M17 16v-6') },
  search: { name: 'Search', icon: () => icon('M10.500 10.500m-6.500 0a6.500 6.500 0 1 0 13 0a6.500 6.500 0 1 0-13 0', 'M15.500 15.500L20 20') },
  ask: { name: 'Ask', icon: () => icon('M4 5h16v11H11l-5 4v-4H4z', 'M8 9.500h8', 'M8 12.500h5') },
  memory: { name: 'Memory', icon: () => icon('M4 6c0-1.700 3.600-3 8-3s8 1.300 8 3-3.600 3-8 3-8-1.300-8-3z', 'M4 6v12c0 1.700 3.600 3 8 3s8-1.300 8-3V6', 'M4 12c0 1.700 3.600 3 8 3s8-1.300 8-3') }
};

const $ = id => document.getElementById(id);
const stage = $('stage'), drawer = $('drawer');
let current = null;
// On a phone the drawer covers the view. It makes way when a view is opened, and
// stays away when that view selects the thing its own address names.
const covers = matchMedia('(max-width: 700px)');
let arriving = null;
stage.addEventListener('pointerdown', () => { arriving = null; }, { capture: true });

$('rail').append(h('div.mark', h('img', { src: '/icon.svg', alt: 'PubMed Atlas' })),
  ...Object.entries(VIEWS).map(([name, view]) => h('a.view', { href: `#/${name}`, id: `rail-${name}` }, view.icon(), view.name)));

function leave() {
  if (!current) return;
  current.controller.abort();
  current.left.forEach(run => run());
  current.module?.unmount?.();
  current = null;
}

async function show() {
  const [path, query] = location.hash.replace(/^#\//, '').split('?');
  const name = VIEWS[path] ? path : 'overview';
  leave();
  arriving = new URLSearchParams(query);
  if (covers.matches) drawer.hidden = true;
  const mine = current = { controller: new AbortController(), left: [] };
  for (const link of document.querySelectorAll('#rail a.view')) link.toggleAttribute('aria-current', link.id === `rail-${name}`);
  document.title = `${VIEWS[name].name} · PubMed Atlas`;
  const root = h(`div.view.view-${name}`);
  stage.replaceChildren(root);
  stage.scrollTop = 0;
  try {
    await style(name);
    const module = await import(`./views/${name}.js`);
    if (current !== mine) return;
    mine.module = module;
    await module.mount(root, {
      params: new URLSearchParams(query), signal: mine.controller.signal,
      on: (event, handler) => mine.left.push(on(event, handler)), after: run => mine.left.push(run)
    });
  } catch (error) {
    if (error.name === 'AbortError' || current !== mine) return;
    console.error(error);
    root.replaceChildren(h('div.empty', { role: 'alert' }, h('h2', `${VIEWS[name].name} did not open`), h('p', error.message), h('button.btn', { onclick: show }, 'Try again')));
  }
}

function style(name) {
  const id = `style-${name}`;
  if ($(id)) return undefined;
  return new Promise(done => document.head.append(Object.assign(document.createElement('link'), { id, rel: 'stylesheet', href: `/css/${name}.css`, onload: done, onerror: done })));
}

// ── focus ──
on('focus', now => $('focus').replaceChildren(...(now ? [h('div.focus-chip', mark('article'),
  h('span', `${plural(now.ids.size, 'article')} lit${now.label ? `: ${shorten(now.label, 60)}` : ''}`),
  h('button.btn.bare.icon', { 'aria-label': 'Stop lighting these up', onclick: () => focus(null) }, '×'))] : [])));

// ── drawer ──
on('selection', async now => {
  if (!now) { drawer.hidden = true; drawer.replaceChildren(); return; }
  const named = arriving?.get(now.kind) === String(now.id);
  arriving = null;
  if (named && covers.matches) return;
  drawer.hidden = false;
  await style('drawer');
  const { show: fill } = await import('./components/drawer.js');
  if (state.selection === now) fill(drawer, now);
});

// ── keys ──
$('palette-open').addEventListener('click', openPalette);
addEventListener('keydown', event => {
  if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === 'k') { event.preventDefault(); openPalette(); }
  else if (event.key === '/' && !event.target.closest('input, textarea, select, [contenteditable]')) { event.preventDefault(); openPalette(); }
  else if (event.key === 'Escape' && !document.querySelector('dialog[open]') && state.selection) select(null);
});

// ── links ──
// The address of the skip link is a place on the page, not a view. A link to
// where one already is changes no address, but still shows its thing again.
document.addEventListener('click', event => {
  const to = event.target.closest?.('a[href^="#"]')?.getAttribute('href');
  if (!to || event.defaultPrevented || event.metaKey || event.ctrlKey || event.shiftKey) return;
  if (to === '#stage') { event.preventDefault(); stage.focus(); } else if (to === location.hash && to.includes('?')) show();
});

addEventListener('hashchange', show);
export const status = get('/api/status', { keep: true });
export const reread = async () => { refresh(); await show(); };

// ── a reload in this tab brings back what was lit and what was open ──
const KEPT = 'atlas-kept';
function keep() {
  const { selection, focus: lit } = state;
  try { sessionStorage.setItem(KEPT, JSON.stringify({ selection, focus: lit && { ids: [...lit.ids], label: lit.label } })); } catch { /* private mode: nothing is kept */ }
}
function restore() {
  let kept = null;
  try { kept = JSON.parse(sessionStorage.getItem(KEPT)); } catch { /* nothing readable was kept */ }
  if (kept?.focus) focus(kept.focus.ids, kept.focus.label);
  // An address that names a thing chooses it itself
  if (kept?.selection && !covers.matches && !/[?&](article|entity|tag|topic|proposition|q)=/.test(location.hash)) select(kept.selection.kind, kept.selection.id);
}
restore();
on('focus', keep);
on('selection', keep);
show();
