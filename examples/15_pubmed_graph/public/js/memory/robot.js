// Asking a team's robot about one case, its proposal, and what becomes of it.
import { events, post, refresh } from '../api.js';
import { h, toast } from '../ui.js';
import { decide, withLetters } from './pair.js';

const TOOLS = { pass: 'leave it as it is', merge_tags: 'merge the tags', merge_nodes: 'merge the memories', supersede_node: 'retire one memory',
  record_conflict: 'note a conflict', archive_nodes: 'write a digest', merge_entities: 'merge the entities', alias_entity: 'note another spelling',
  keep_entities_separate: 'keep them apart', add_profile_entry: 'add to the profile', edit_profile_entry: 'correct the profile', remove_profile_entry: 'remove from the profile' };
const toolName = name => TOOLS[name.split('--').at(-1)] || name;

/** Runs the robot on kase and fills el while it works. Resolves to the proposal or null. */
export async function ask(el, { team, kase, signal, stop }) {
  const thought = h('span.thought'), said = h('p.said', { 'aria-live': 'polite' }), steps = h('ul.steps');
  const clock = h('span.num', '0 s'), began = performance.now();
  const doing = h('span', 'Reads the case');
  const ticking = setInterval(() => { clock.textContent = `${Math.round((performance.now() - began) / 1000)} s`; }, 500);
  el.replaceChildren(h('div.working', h('div.now', h('span.pulse'), doing, clock, h('button.btn.bare', { type: 'button', onclick: stop }, 'Stop')), h('p.thoughts', { 'aria-hidden': 'true' }, thought), said, steps));
  reveal(el);
  let proposal = null, words = '', thoughts = '';
  try {
    await events('/api/memory/ask', { team, case: kase.key }, (name, payload) => {
      if (name === 'thought') { thoughts += payload.text; thought.textContent = thoughts.slice(-400).replace(/\s+/g, ' '); doing.textContent = 'Thinks'; }
      if (name === 'text') { words += payload.text; said.replaceChildren(...withLetters(words, kase.sides)); doing.textContent = 'Explains'; }
      if (name === 'tool') { steps.append(h('li', `Wants to ${toolName(payload.name)}.`)); doing.textContent = 'Decides'; }
      if (name === 'refused') { steps.append(h('li.refused', `HTM refuses: ${payload.error}. The robot thinks again.`)); words = ''; }
      if (name === 'refusal') throw new Error(payload.error);
      if (name === 'proposal') proposal = payload;
    }, { signal });
  } finally { clearInterval(ticking); }
  return proposal;
}

const reveal = el => requestAnimationFrame(() => el.scrollIntoView({ block: 'nearest', behavior: matchMedia('(prefers-reduced-motion: reduce)').matches ? 'auto' : 'smooth' }));

/** The proposal with its two buttons. done(state) is told what became of it. */
export function show(el, row, kase, proposal, done) {
  decide(row, proposal.marks, proposal.verdict);
  const said = proposal.said || proposal.reason;
  const quiet = proposal.action === 'pass' || proposal.action === 'keep_entities_separate';
  const apply = h('button.btn.primary', { type: 'button', onclick: () => confirm(proposal, () => act('apply')) }, quiet ? 'Agree and close the case' : 'Apply…');
  const dismiss = h('button.btn', { type: 'button', onclick: () => act('dismiss') }, 'Dismiss');
  async function act(what) {
    apply.disabled = dismiss.disabled = true;
    try {
      const after = await post(`/api/memory/proposals/${proposal.id}/${what}`);
      refresh();
      done(what, after);
    } catch (error) { toast(error.message, true); apply.disabled = dismiss.disabled = false; }
  }
  el.replaceChildren(h('div.proposal',
    h('div.verdict',
      h('p.by', proposal.model ? `The robot proposes, after ${proposal.seconds} s. Nothing has changed yet.` : 'HTM proposes this by rule. Nothing has changed yet.'),
      h('h3', titled(proposal.title)),
      said && h('p.said', withLetters(said, kase.sides)),
      proposal.text && h('blockquote', proposal.text)),
    h('div.outcome', h('h4', 'If you apply it'), h('ul', proposal.changes.map(line => h('li', titled(line)))), h('p.undo', proposal.undo),
      h('div.buttons', apply, dismiss))));
  reveal(el);
}

/** Long tag paths may break after a colon */
export const titled = text => text.split(/(?<=:)(?=\S)/).flatMap((part, at) => at ? [document.createElement('wbr'), part] : [part]);

function confirm(proposal, go) {
  if (proposal.verdict === 'keep') return go();
  const dialog = h('dialog.confirm-change', { 'aria-labelledby': 'confirm-title', onclose: () => dialog.remove() },
    h('form', { method: 'dialog' },
      h('h2', { id: 'confirm-title' }, titled(`${proposal.title}?`)),
      h('p.quiet', 'This changes the memory:'), h('ul', proposal.changes.map(line => h('li', titled(line)))),
      h('p', { class: proposal.back ? 'undo' : 'undo no' }, proposal.undo),
      h('div.buttons', h('button.btn', { value: 'no', autofocus: true }, 'Cancel'), h('button.btn.primary', { type: 'button', onclick: () => { dialog.close(); go(); } }, 'Change the memory'))));
  document.body.append(dialog);
  dialog.showModal();
  return undefined;
}
