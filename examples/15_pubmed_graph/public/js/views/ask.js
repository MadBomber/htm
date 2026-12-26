// A research desk: one question is one page of findings, written by a crew of
// robots that work where the reader can see them. Earlier pages are in a list.
//
// #/ask            a new question        #/ask?q=text   asks it at once
// #/ask?page=id    a page made earlier
import { events, get, post } from '../api.js';
import { h, day, plural, toast } from '../ui.js';
import { diagram, ROLES } from '../ask/diagram.js';
import { popover } from '../ask/popover.js';
import { sheet } from '../ask/sheet.js';

export const title = 'Ask';

// Questions of different kinds that the memory can answer, and one that it cannot
const EXAMPLES = [
  ['What does the immune system look like in people with Down syndrome?', 'Explains'],
  ['Which drugs are studied in leukemia?', 'Lists'],
  ['How did the number of articles about exercise change over the years?', 'Counts'],
  ['What is known about Alzheimer disease in adults with Down syndrome?', 'Explains'],
  ['Does exercise help balance in people with Down syndrome?', 'Weighs'],
  ['Which genes on chromosome 21 are linked to disease?', 'Lists']
];

export async function mount(root, ctx) {
  const pop = popover(root);
  const earlier = h('nav.earlier', { 'aria-label': 'Earlier questions' }), desk = h('div.desk'), layout = h('div.layout', earlier, desk);
  root.append(layout);
  let current = null, streaming = null;

  // Beside the page the list is open; above it, where it would push the page down, it is folded
  let wide = null;
  const measure = new ResizeObserver(([{ contentRect }]) => {
    if (wide === (wide = contentRect.width > 1180)) return;
    const details = earlier.querySelector('details');
    if (details) details.open = wide;
  });
  measure.observe(layout);
  ctx.after(() => measure.disconnect());

  const show = made => { pop.hide(); current?.stop(); current = made; desk.replaceChildren(made.middle, made.side); root.closest('#stage').scrollTop = 0; };
  const address = id => history.replaceState(null, '', id ? `#/ask?page=${id}` : '#/ask');
  const tools = { pop, stop: () => post('/api/ask/stop').catch(error => toast(error.message, true)), ask, changed: () => list().catch(() => {}) };
  ctx.after(() => { streaming?.abort(); current?.stop(); });

  // Leaving the view closes the stream but not the run: the crew goes on, and watch() finds it again
  async function follow(url, body, question) {
    streaming?.abort();
    const mine = streaming = new AbortController(), made = sheet(question, tools);
    let begun = false;
    try {
      await events(url, body, (name, event) => {
        if (name === 'start') { begun = true; show(made); address(event.id); mark(event.id); }
        made.on(name, event);
      }, { signal: mine.signal });
    } catch (error) {
      if (error.name === 'AbortError') return;
      if (begun) made.fail(`${error.message} The crew may still be working: open this view again to see.`);
      else throw error;
    }
  }

  async function ask(question, after) {
    try { await follow('/api/ask', { question, after }, question); } catch (error) { await refused(question, after, error); }
  }
  const watch = question => follow('/api/ask/follow', {}, question);

  async function refused(question, after, error) {
    const busy = await get('/api/ask/current').catch(() => ({}));
    if (!busy.id) { fresh(question); toast(error.message, true); return; }
    const change = async () => { await post('/api/ask/stop'); while ((await get('/api/ask/current')).id) await new Promise(done => setTimeout(done, 300)); if (!ctx.signal.aborted) ask(question, after); };
    empty(h('div.empty', { role: 'alert' }, h('h2', 'The crew takes one question at a time'), h('p', `It is working on “${busy.question}”.`),
      h('div.choice', h('button.btn.primary', { type: 'button', onclick: () => watch(busy.question) }, 'Watch it'), h('button.btn', { type: 'button', onclick: () => change().catch(problem => { if (!ctx.signal.aborted) toast(problem.message, true); }) }, 'Stop it and ask mine'))));
  }

  // ── a new question ──

  function empty(...content) { pop.hide(); current?.stop(); current = null; desk.replaceChildren(...content); }

  function fresh(text = '') {
    const input = h('textarea', { id: 'question', rows: 2, maxLength: 500, placeholder: 'What do you want to know?', value: text, 'aria-label': 'Your question' });
    const form = h('form.question', { onsubmit: event => { event.preventDefault(); if (input.value.trim()) ask(input.value.trim()); else input.focus(); } },
      input, h('div', h('p', 'Enter asks. Shift and Enter begins a new line.'), h('button.btn.primary', 'Ask the crew')));
    input.addEventListener('keydown', event => { if (event.key === 'Enter' && !event.shiftKey && !event.isComposing) { event.preventDefault(); form.requestSubmit(); } });
    empty(h('div.findings.new', form,
      h('h2', 'Questions to start from'),
      h('ul.examples', EXAMPLES.map(([question, kind]) => h('li', h('button', { type: 'button', onclick: () => ask(question) }, h('span', question), h('small', kind)))))),
    h('aside.crew', diagram().el, h('p.about', 'Six robots share the work. They know only what is in the memory, cite it, and check each statement against its source.'),
      h('dl.roles', Object.values(ROLES).map(([name, does]) => [h('dt', name), h('dd', does)]))));
    mark(null);
    if (matchMedia('(hover: hover)').matches) input.focus({ preventScroll: true });
  }

  // ── earlier pages ──

  let chosen = null;
  function mark(id) {
    chosen = id;
    for (const link of earlier.querySelectorAll('a[data-page]')) link.toggleAttribute('aria-current', link.dataset.page === id);
  }

  async function list() {
    const pages = await get('/api/ask/pages', { signal: ctx.signal });
    const open = earlier.querySelector('details')?.open;
    const words = page => page.state === 'answered' ? plural(page.articles, 'article') : { unknown: 'no answer in memory', stopped: 'stopped', offline: 'no model' }[page.state];
    const items = threads(pages).map(page => h('li', { class: page.follows ? 'follows' : null },
      h('a', { href: `#/ask?page=${page.id}`, 'data-page': page.id }, h('span', page.question), h('small', [day(page.at), words(page), page.kept && 'kept'].filter(Boolean).join(', '))),
      h('button.btn.bare.icon', { type: 'button', 'aria-label': `Remove “${page.question}”`, title: page.kept ? 'Remove this page, and the memory made of it' : 'Remove this page', onclick: event => remove(page, event.currentTarget) }, '×')));
    earlier.replaceChildren(h('a.btn.new', { href: '#/ask', onclick: event => { event.preventDefault(); address(null); fresh(); } }, 'New question'),
      h('details', { open: open ?? wide }, h('summary', pages.length ? `Earlier questions` : 'No earlier questions'), h('ul', items)));
    mark(chosen);
  }

  async function remove(page, button) {
    if (!button.dataset.sure) {
      button.dataset.sure = '1'; button.textContent = page.kept ? 'Remove and forget' : 'Remove'; button.classList.remove('icon');
      setTimeout(() => { if (button.isConnected) { delete button.dataset.sure; button.textContent = '×'; button.classList.add('icon'); } }, 3000);
      return;
    }
    try {
      await fetchRemove(page.id);
      if (chosen === page.id) { address(null); fresh(); }
      await list();
    } catch (error) { toast(error.message, true); }
  }

  // ── where to begin ──

  list().catch(error => { if (error.name !== 'AbortError') toast(error.message, true); });
  const wanted = ctx.params.get('page'), question = ctx.params.get('q')?.trim();
  const busy = await get('/api/ask/current', { signal: ctx.signal });
  if (busy.id && (wanted === busy.id || question === busy.question || (!wanted && !question))) watch(busy.question);
  else if (question) ask(question);
  else if (wanted) {
    desk.classList.add('loading');
    try {
      const page = await get(`/api/ask/pages/${wanted}`, { signal: ctx.signal }), made = sheet(page.question, tools);
      show(made); made.fill(page); mark(page.id);
    } catch (error) {
      if (error.name === 'AbortError') throw error;
      address(null); fresh(); toast(error.message, true);
    } finally { desk.classList.remove('loading'); }
  } else fresh();
}

/** The newest first, each followed by the pages that ask more about it, in the order they were asked */
function threads(pages) {
  const ids = new Set(pages.map(page => page.id)), under = Map.groupBy(pages.filter(page => ids.has(page.parent?.id)), page => page.parent.id);
  const follow = page => (under.get(page.id) || []).reverse().flatMap(next => [{ ...next, follows: true }, ...follow(next)]);
  return pages.filter(page => !ids.has(page.parent?.id)).flatMap(page => [page, ...follow(page)]);
}

const fetchRemove = id => fetch(`/api/ask/pages/${id}`, { method: 'DELETE' }).then(response => { if (!response.ok) throw new Error('The page could not be removed.'); });
