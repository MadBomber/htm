// What the robots wrote down, and the runs of the question crew.
import { get, post } from '../api.js';
import { h, loading, thing, toast, day, plural } from '../ui.js';

export async function notes(root, ctx) {
  const { notes: all } = await loading(root, get('/api/memory/notes', { signal: ctx.signal }), () => notes(root, ctx));
  root.replaceChildren(h('div.written', all.length ? h('ol.notes', all.map(note)) : h('div.empty', h('p', 'The robots have written nothing down yet. When you keep an answer in Ask, it is stored here, apart from the articles.'), h('a.btn', { href: '#/ask' }, 'Ask a question')), await runs(ctx)));
}

function note(it) {
  const made = h('li.note'), fill = () => {
    made.classList.toggle('forgotten', it.forgotten);
    made.replaceChildren(...[
      h('div.head', it.question ? h('h3', h('a', { href: `#/ask?q=${encodeURIComponent(it.question)}` }, it.question)) : h('h3', 'A note'),
        h('button.btn.bare', { type: 'button', onclick: event => turn(event.currentTarget) }, it.forgotten ? 'Restore' : 'Forget')),
      it.forgotten ? h('p.quiet', 'Forgotten. No search finds it, but it is still stored.') : h('p.text', it.text),
      !it.forgotten && it.why ? h('p.reasoning', it.why) : null,
      h('p.quiet', [it.status[0].toUpperCase() + it.status.slice(1), it.confidence != null && `${Math.round(it.confidence * 100)}% sure`, day(it.at)].filter(Boolean).join(' · ')),
      !it.forgotten && it.evidence.length ? h('details', h('summary', `Rests on ${plural(it.evidence.length, 'memory', 'memories')}`), h('ul', it.evidence.map(memory => h('li', thing(memory.kind, memory.id, memory.name))))) : null].filter(Boolean));
  };
  async function turn(button) {
    button.disabled = true;
    try {
      await post(`/api/memory/notes/${it.id}/${it.forgotten ? 'restore' : 'forget'}`);
      it.forgotten = !it.forgotten;
      fill();
      made.querySelector('button').focus();
      toast(it.forgotten ? 'Forgotten. You can restore it here.' : 'Restored.');
    } catch (error) { toast(error.message, true); button.disabled = false; }
  }
  fill();
  return made;
}

// The log has the message to the crew as it was: text, or an object with it
const question = run => typeof run.question === 'string' ? run.question : run.question?.message || run.question?.question || '';

/** Nothing when the crew is not part of this app */
async function runs(ctx) {
  let answer;
  try { answer = await get('/api/ask/runs', { signal: ctx.signal }); } catch { return null; }
  const all = Array.isArray(answer) ? answer : answer.runs || [];
  if (!all.length) return null;
  const about = run => [run.error ? 'failed' : plural(run.robots?.length || 0, 'robot'), run.tools?.length ? plural(run.tools.length, 'look into the memory', 'looks into the memory') : null,
    run.ms && `${Math.round(run.ms / 1000)} s`, run.started_at && day(String(run.started_at))].filter(Boolean).join(' · ');
  return h('section.runs', h('h3', 'Questions the crew worked on'), h('ul', all.slice(0, 12).map(run =>
    h('li', h('a', { href: `#/ask?q=${encodeURIComponent(question(run))}` }, question(run) || 'A question'), h('span.quiet', about(run))))));
}
