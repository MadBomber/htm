// One question and what was found about it: the middle and the right column.
// It is filled by the events of a run, or at once from a page made earlier.
import { draw } from '../charts.js';
import { focus } from '../bus.js';
import { h, count, plural, toast, day } from '../ui.js';
import { post } from '../api.js';
import { diagram, ROLES } from './diagram.js';
import { trace } from './trace.js';
import { answerBody, citation, draft, numbering, open, tally } from './answer.js';

const SAYS = { planner: 'The planner turns the question into searches.', librarian: 'The librarian looks for texts.', cataloguer: 'The cataloguer looks up names.',
               analyst: 'The analyst picks a chart.', writer: 'The writer reads what was found.', skeptic: 'The skeptic holds each statement against its source.' };

/** desk: { pop, stop(), followUp(question, page), changed() } */
export function sheet(question, desk) {
  const sources = new Map(), numbers = numbering(sources), picture = diagram(), told = trace(), charts = [], working = new Set();
  let written = '', frame = 0, page = null, litUp = '', gone = false, checked = 0;

  const title = h('h1', question), readAs = h('p.read-as', { hidden: true }), byline = h('p.byline', { role: 'status' }, 'The crew starts.');
  const findings = h('ul.arriving', { 'aria-label': 'Found so far' }), body = h('div.answer'), figures = h('div.figures'), after = h('div.after');
  const stop = h('button.btn', { type: 'button', onclick: () => { stop.disabled = true; stop.textContent = 'Stopping'; desk.stop(); } }, 'Stop');
  const evidence = h('div.evidence'), earlier = h('div.earlier-answers', { hidden: true });
  const middle = h('article.findings', { 'aria-busy': 'true' }, h('header', title, readAs, h('div.state', byline, stop)), body, findings, figures, after);
  const side = h('aside.crew', { 'aria-label': 'The crew at work' }, picture.el, told.el, earlier, evidence);

  const context = extra => ({ numbers, sources, pop: desk.pop, many: charts.length > 1, chart: number => figure(number)?.scrollIntoView({ block: 'center', behavior: 'smooth' }), ...extra });
  const figure = number => figures.querySelector(`[data-chart="${number}"]`);
  const know = cards => { for (const card of cards) sources.set(card.id, card); };

  // ── while it runs ──

  function say() {
    const last = [...working].at(-1);
    if (last && !page) byline.textContent = SAYS[last];
  }
  function robot(event) {
    picture.set(event.robot, event.state, event.seconds);
    if (event.robot === 'writer' && event.state === 'working') written = ''; // it may start over
    if (event.state === 'working') { working.delete(event.robot); working.add(event.robot); } else working.delete(event.robot);
    told.on('robot', event);
    say();
  }
  // The newest sentences found, for as long as there is no answer to read
  function arrive(items) {
    know(items);
    if (written) return;
    for (const item of items.slice(0, 5)) findings.append(h('li', { 'data-kind': item.kind }, item.sentence));
    while (findings.children.length > 7) findings.firstChild.remove();
    byline.textContent = `${count(sources.size)} memories on the desk.`;
  }
  function delta({ text }) {
    if (!written) { findings.remove(); body.classList.add('writing'); byline.textContent = 'The writer answers. The skeptic checks it next.'; }
    written += text;
    frame ||= requestAnimationFrame(() => { frame = 0; body.replaceChildren(...answerBody(draft(written), context({ draft: true }))); light(); });
  }
  // Articles light up in every view as soon as they are cited
  function light() {
    const ids = [...sources.values()].filter(source => numbers.known(source.id) && source.article_id).map(source => source.article_id);
    const now = [...new Set(ids)].sort().join();
    if (now && now !== litUp) { litUp = now; focus(ids, question); }
  }
  function answer(event) {
    cancelAnimationFrame(frame); frame = 0;
    know(event.sources);
    findings.remove();
    numbers.use(event.numbers);
    body.classList.toggle('checking', !event.final);
    body.classList.remove('writing');
    body.replaceChildren(...answerBody(event.blocks, context({ checking: !event.final })));
    if (event.article_ids.length && !page) { if (event.sources.length) light(); else focus(event.article_ids, question); }
  }

  async function chart(card) {
    // The cataloguer draws for the writer; the page shows such a chart only when the answer uses it
    if (figure(card.number) || (card.by !== 'analyst' && !page)) return;
    const el = h('div.plot'), box = h('figure', { 'data-chart': card.number }, h('figcaption', h('strong', card.title), h('span', card.caption)), el);
    figures.append(box);
    try {
      const drawn = await draw(el, card.spec, { click: datum => datum.ids?.length && focus(datum.ids, `${card.title}, ${datum.year ?? datum.name}`) });
      if (gone) drawn.stop(); else charts.push(drawn);
    } catch (error) { el.replaceChildren(h('p.quiet', `The chart could not be drawn: ${error.message}`)); }
  }

  // ── when it is done ──

  function finish(made, live) {
    page = made;
    stop.remove();
    middle.removeAttribute('aria-busy');
    working.clear();
    know(page.evidence);
    if (page.plan && page.asked !== page.question) { readAs.hidden = false; readAs.textContent = `Read as: ${page.asked}`; }
    if (page.answer) answer({ ...page.answer, final: true });
    else body.replaceChildren();
    findings.remove();
    for (const card of page.charts) chart(card);
    for (const box of figures.children) if (!page.charts.some(card => card.number === Number(box.dataset.chart))) box.remove();
    byline.replaceChildren(...result(page));
    middle.dataset.state = page.state;
    for (const name of Object.keys(ROLES)) picture.set(name, 'waiting');
    for (const one of page.crew) picture.set(one.robot, one.state, one.seconds);
    if (live) told.done(page); else told.replay(page);
    after.replaceChildren(...[page.message && h('p.message', { role: 'alert' }, page.message), notes(page), actions(), followUp()].filter(Boolean));
    before(page.earlier || []);
    list();
    desk.changed();
  }

  function result({ state, answer: given, at }) {
    if (state === 'stopped' || state === 'offline') return [state === 'stopped' ? 'Stopped before it was done.' : 'There is no answer: the model is out of reach.'];
    const by = `Written by a language model from ${plural(given.article_ids.length, 'article')}. ${given.counts.stated ? `${tally(given)}. ` : ''}${day(at)}.`;
    return state === 'unknown' ? [given.counts.stated ? `The memory has no answer to this. What comes nearest is below. ${tally(given)}.` : 'The memory has no answer to this.'] : [by];
  }

  // What the checks threw out. The reader should know that they did.
  function notes({ answer: given }) {
    if (!given || !(given.removed.length || given.dropped.length)) return null;
    return h('details.removed', h('summary', given.removed.length ? `The skeptic removed ${plural(given.removed.length, 'statement')}` : 'A citation was dropped'),
      h('ul', given.removed.map(claim => h('li', h('s', claim.text.replace(/\[[^\]]*\d\]/g, '').replaceAll('**', '')), claim.why && h('p', claim.why)))),
      given.dropped.length > 0 && h('p', `The writer cited ${given.dropped.map(id => typeof id === 'number' ? `memory ${id}` : id).join(', ')}, which the crew had not found. ${given.dropped.length === 1 ? 'That citation was' : 'Those citations were'} dropped.`));
  }

  function actions() {
    const ids = page.answer?.article_ids || [];
    const row = h('div.actions');
    if (page.kept || (page.state === 'answered' && page.answer.counts.supported + page.answer.counts.corrected > 0)) row.append(keeping());
    if (page.markdown) row.append(h('button.btn', { type: 'button', onclick: copy }, 'Copy as Markdown'));
    if (ids.length) row.append(h('a.btn', { href: '#/graph', onclick: () => focus(ids, page.asked) }, `See ${ids.length === 1 ? 'the article' : `the ${ids.length} articles`} in the graph`));
    if (page.state === 'offline' || page.state === 'stopped') row.prepend(h('button.btn.primary', { type: 'button', onclick: () => desk.ask(page.question, page.parent?.id) }, 'Ask again'));
    return row;
  }

  function keeping() {
    const { supported, corrected, stated } = page.answer.counts, sound = supported + corrected;
    const button = h('button.btn', { type: 'button', 'aria-pressed': String(Boolean(page.kept)), onclick: async () => {
      button.disabled = true;
      try {
        page.kept = (await post(`/api/ask/pages/${page.id}/keep`, { keep: !page.kept })).kept;
        toast(!page.kept ? 'The crew has forgotten this answer.' : sound < stated ? `Kept the ${plural(sound, 'statement')} that held up, as an inferred memory. The rest is left out.` : 'Kept as an inferred memory. The crew shows it beside later questions about this.');
        desk.changed();
      } catch (error) { toast(error.message, true); }
      button.replaceWith(keeping());
    } }, page.kept ? 'Kept in memory. Let it go' : sound < stated ? `Keep the ${sound} supported statements` : 'Keep this answer');
    if (!page.kept) button.classList.add('primary');
    return button;
  }

  async function copy() {
    try { await navigator.clipboard.writeText(page.markdown); toast('Copied, with references.'); }
    catch { toast('The browser did not allow copying.', true); }
  }

  function followUp() {
    if (page.state === 'offline') return null;
    const input = h('input.field', { name: 'follow-up', placeholder: 'Ask more about this', 'aria-label': 'Follow-up question', autocomplete: 'off', maxLength: 500 });
    return h('form.follow-up', { onsubmit: event => { event.preventDefault(); if (input.value.trim()) desk.ask(input.value.trim(), page.id); } }, input, h('button.btn', 'Ask'));
  }

  // Cited articles first, by their numbers, each with what was used of it; the rest folded
  function list() {
    const quotes = new Map();
    for (const claim of page.answer?.blocks.flatMap(block => block.claims) || []) for (const id of claim.cites) {
      const number = numbers.of(id), said = claim.quotes?.[id];
      if (!quotes.has(number)) quotes.set(number, { source: sources.get(id), said: new Set() });
      if (said) quotes.get(number).said.add(said);
    }
    const cited = [...quotes.entries()].sort(([a], [b]) => a - b).map(([, group]) => group), rest = page.evidence.filter(item => !item.cited);
    const row = (item, sentences, chip) => h('li', chip || h('span'),
      h('button.memory', { type: 'button', onclick: () => open(item) }, sentences.map(sentence => h('span', sentence)), h('small', [item.journal, item.year].filter(Boolean).join(', '))));
    evidence.replaceChildren(...[cited.length > 0 && h('h2', 'What the answer rests on'),
      cited.length > 0 && h('ol', cited.map(({ source, said }) => row(source, said.size ? [...said] : [source.sentence], citation(source, { numbers, pop: desk.pop }, [...said])))),
      rest.length > 0 && h('details', { open: !cited.length }, h('summary', cited.length ? `${plural(rest.length, 'memory', 'memories')} found but not used` : `${plural(rest.length, 'memory', 'memories')} found`),
        h('ol', rest.map(item => row(item, [item.sentence]))))].filter(Boolean));
  }

  // The crew's own earlier words: worth a look, and no evidence
  function before(items) {
    earlier.hidden = !items.length;
    if (items.length) earlier.replaceChildren(h('h2', items.length === 1 ? 'An earlier answer you kept' : 'Earlier answers you kept'),
      ...items.map(item => h('a', { href: item.page ? `#/ask?page=${item.page}` : null }, h('strong', item.question), h('span', item.sentence))),
      h('p', 'The crew wrote this itself, so it is no source here. It read the sources again.'));
  }

  const HANDLERS = {
    robot, delta, answer, chart, evidence: ({ items }) => arrive(items), page: made => finish(made, true),
    plan: plan => { if (plan.question !== question) { readAs.hidden = false; readAs.textContent = `Read as: ${plan.question}`; } },
    earlier: ({ items }) => before(items),
    tool: event => told.on('tool', event),
    tool_result: event => {
      told.on('tool_result', event);
      if (event.tool === 'verdict') byline.textContent = `The skeptic holds each statement against its source: ${plural(++checked, 'check')} done.`;
    }
  };

  return {
    middle, side,
    on: (name, event) => HANDLERS[name]?.(event),
    fill: made => { for (const card of made.answer?.sources || []) sources.set(card.id, card); finish(made, false); },
    /** The connection broke, not the run */
    fail(message) { stop.remove(); middle.removeAttribute('aria-busy'); after.replaceChildren(h('p.message', { role: 'alert' }, message)); byline.textContent = 'The connection to the crew is gone.'; },
    get page() { return page; },
    stop() { gone = true; cancelAnimationFrame(frame); charts.forEach(one => one.stop()); }
  };
}
