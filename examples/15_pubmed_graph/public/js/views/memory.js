// Memory: how the memory itself is doing, and the robots that look after it.
import { h, count } from '../ui.js';
import { caretakers } from '../memory/caretakers.js';
import { health } from '../memory/health.js';
import { life } from '../memory/life.js';
import { notes } from '../memory/notes.js';

export const title = 'Memory';

export async function mount(root, ctx) {
  const lead = h('p', 'HTM has six robot teams that keep a memory tidy. Left alone they act at once. Here each one only proposes, and nothing changes until you apply it.');
  const section = (id, name, text) => { const body = h('div'); return { made: h(`section.part-${id}`, { id: `memory-${id}`, tabIndex: -1 }, h('header', h('h2', name), text && h('p.quiet', text)), body), body }; };
  const parts = {
    caretakers: section('caretakers', 'Caretakers'),
    health: section('health', 'Health', 'What an inspection found, what it means, and what you could do.'),
    life: section('life', 'Life so far', 'What was stored when. Each row has its own scale, and pauses are cut out.'),
    notes: section('notes', 'What the robots wrote', 'Conclusions, kept in a namespace of their own. They never mix with what the articles say.')
  };
  const names = { caretakers: 'Caretakers', health: 'Health', life: 'Life so far', notes: 'Robot notes' };
  const go = id => { parts[id].made.scrollIntoView({ behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth', block: 'start' }); parts[id].made.focus({ preventScroll: true }); };
  root.append(h('div.page', h('header', h('div', h('h1', 'Memory'), lead), h('nav.jump', { 'aria-label': 'On this page' }, Object.entries(names).map(([id, name]) => h('button.btn.bare', { type: 'button', onclick: () => go(id) }, name)))),
    Object.values(parts).map(part => part.made)));

  const text = h('p.quiet');
  parts.caretakers.made.querySelector('header').append(text);
  const crew = caretakers(parts.caretakers.body, ctx, { told({ teams, ready, model }) {
    const waiting = teams.reduce((sum, team) => sum + team.waiting, 0);
    text.textContent = ready ? `${count(waiting)} cases wait. Finding them took no model; deciding one takes ${model} about ten seconds.` : 'Looking for cases. This uses the database only, no model.';
  } });
  ctx.after(crew.stop);
  const quietly = work => work.catch(error => { if (error.name !== 'AbortError') console.error(error); });
  quietly(health(parts.health.body, ctx)); quietly(life(parts.life.body, ctx)); quietly(notes(parts.notes.body, ctx));
}
