// ⌘K: find anything by name and open it. Works on names only; the Search view asks HTM.
import { get } from '../api.js';
import { select, focus } from '../bus.js';
import { h, mark, capital, KINDS } from '../ui.js';

let dialog;
export async function openPalette() {
  if (dialog) return;
  const input = h('input', { type: 'text', placeholder: 'Article, entity, tag or topic', 'aria-label': 'Find', role: 'combobox', 'aria-expanded': 'true', 'aria-controls': 'palette-list', autocomplete: 'off', spellcheck: false });
  const list = h('ul', { id: 'palette-list', role: 'listbox', 'aria-label': 'Found' });
  let found = [], at = 0;
  const open = item => {
    dialog.close();
    if (item.search) { location.hash = `#/search?q=${encodeURIComponent(item.search)}`; return; }
    select(item.kind, item.id);
    if (item.kind === 'topic') focus(item.articles, capital(item.name));
  };
  const paint = () => {
    list.replaceChildren(...found.map((item, i) => h('li', { id: `palette-${i}`, role: 'option', 'aria-selected': String(i === at), onclick: () => open(item), onmousemove: () => { if (at !== i) { at = i; paint(); } } },
      item.search ? mark('robot') : mark(item.kind), h('span', item.kind === 'topic' ? capital(item.name) : item.name), h('small', item.search ? 'Search' : item.note || KINDS[item.kind].one))));
    input.setAttribute('aria-activedescendant', found.length ? `palette-${at}` : '');
    list.children[at]?.scrollIntoView({ block: 'nearest' });
  };
  dialog = h('dialog.palette', { onclose: () => { dialog.remove(); dialog = null; }, onclick: event => { if (event.target === dialog) dialog.close(); } }, input, list);
  document.body.append(dialog);
  dialog.showModal();
  const all = await get('/api/names', { keep: true }).then(names => names.map(item => ({ ...item, low: [item.name, ...(item.also || [])].join('\n').toLowerCase() })), () => []);
  const filter = () => {
    const words = input.value.toLowerCase().split(/\s+/).filter(Boolean);
    const called = item => item.name.toLowerCase() === words.join(' '); // exactly that
    at = 0;
    found = words.length ? all.filter(item => words.every(word => item.low.includes(word)))
      .sort((a, b) => (called(b) - called(a)) || (b.low.startsWith(words[0]) - a.low.startsWith(words[0])) || b.weight - a.weight).slice(0, 12) : all.filter(item => item.kind === 'topic');
    if (words.length) found.push({ search: input.value.trim(), name: `Search memory for “${input.value.trim()}”` });
    paint();
  };
  input.addEventListener('input', filter);
  input.addEventListener('keydown', event => {
    if (event.key === 'ArrowDown') { at = Math.min(at + 1, found.length - 1); paint(); event.preventDefault(); }
    if (event.key === 'ArrowUp') { at = Math.max(at - 1, 0); paint(); event.preventDefault(); }
    if (event.key === 'Enter' && found[at]) { event.preventDefault(); open(found[at]); }
  });
  filter();
}
