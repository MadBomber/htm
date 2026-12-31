// The six caretakers and the cases that wait for them.
import { get, post, refresh } from '../api.js';
import { state } from '../bus.js';
import { h, count, plural, toast } from '../ui.js';
import { pair, decide } from './pair.js';
import { ask, show, titled } from './robot.js';

const PAGE = 6, MORE = 12;

/** Builds the section into root. Returns { stop }. */
export function caretakers(root, ctx, { told }) {
  const list = h('div.teams', { role: 'tablist', 'aria-label': 'Caretakers' }), bench = h('div.bench', { role: 'tabpanel' }), done = h('div.done');
  root.append(h('div.caretakers', list, h('div', bench, done)));
  const benches = new Map(); // what was opened stays as it is while another team is looked at
  let teams = [], chosen = null, timer = null, asking = null, first = true;

  async function look() {
    const answer = await get('/api/memory/caretakers', { signal: ctx.signal });
    teams = answer.teams;
    told(answer);
    drawTeams();
    if (!chosen && teams.some(ready)) choose((teams.find(team => team.waiting) || teams[0]).slug);
    else if (chosen && !benches.has(chosen) && ready(teams.find(team => team.slug === chosen))) open(chosen);
    if (!answer.ready) timer = setTimeout(() => look().catch(fail), 900);
  }
  const ready = team => team.state === 'ready' || team.state === 'failed';
  const fail = error => { if (error.name !== 'AbortError') bench.replaceChildren(h('div.empty', { role: 'alert' }, h('p', error.message), h('button.btn', { onclick: () => look().catch(fail) }, 'Try again'))); };

  function drawTeams() {
    const had = list.contains(document.activeElement) ? document.activeElement.dataset.slug : null;
    list.replaceChildren(...teams.map(team => h('button.team', { type: 'button', role: 'tab', 'data-slug': team.slug, 'data-state': team.state,
      'aria-selected': String(team.slug === chosen), tabIndex: team.slug === (chosen || teams[0].slug) ? 0 : -1, onclick: () => choose(team.slug), onkeydown: step },
      h('span.team-name', team.name), h('span.wait.num', ready(team) ? (team.state === 'failed' ? 'failed' : team.waiting ? count(team.waiting) : 'none') : team.state === 'looking' ? h('span.pulse') : ''),
      h('span.looks', team.looks))));
    if (had) list.querySelector(`[data-slug="${had}"]`)?.focus();
  }
  function step(event) {
    const way = { ArrowDown: 1, ArrowRight: 1, ArrowUp: -1, ArrowLeft: -1 }[event.key];
    if (!way) return;
    event.preventDefault();
    const next = teams[(teams.findIndex(team => team.slug === event.currentTarget.dataset.slug) + way + teams.length) % teams.length];
    choose(next.slug);
    list.querySelector(`[data-slug="${next.slug}"]`).focus();
  }

  function choose(slug) {
    chosen = slug;
    drawTeams();
    if (!first) list.querySelector('[aria-selected=true]')?.scrollIntoView({ block: 'nearest', inline: 'nearest' });
    first = false;
    if (benches.has(slug)) bench.replaceChildren(benches.get(slug)); else open(slug);
  }

  function open(slug) {
    const team = teams.find(it => it.slug === slug);
    if (!ready(team)) return bench.replaceChildren(h('div.looking', h('span.pulse'), h('p', `${team.name} compares every memory with the others. That takes about ${slug === 'tag_curator' ? 5 : 15} seconds and no model.`)));
    const cases = h('ol.cases'), more = h('div.further'), made = h('div', about(team), cases, more);
    benches.set(slug, made);
    bench.replaceChildren(made);
    if (team.state === 'failed') cases.append(h('li.empty', h('p', `The search failed: ${team.error}`), h('button.btn', { onclick: again }, 'Look again')));
    else if (!team.waiting) cases.append(h('li.empty', h('p', team.none)));
    else load(team, cases, more, PAGE);
    return undefined;
  }

  function about(team) {
    const rest = team.ticked ? ` ${team.slug === 'consolidator' ? plural(team.ticked, 'other pair needs', 'other pairs need') : plural(team.ticked, 'other memory needs', 'other memories need')} nothing.` : '';
    return h('div.about', h('p', h('b.cases-left', team.waiting ? `${plural(team.waiting, 'case')}. ` : ''), team.acts, team.waiting ? rest : ''),
      h('button.btn.bare', { type: 'button', onclick: again }, 'Look again'));
  }
  async function again() {
    if (asking) return toast('Wait until the robot has decided.');
    await post('/api/memory/look').catch(error => toast(error.message, true));
    benches.clear(); clearTimeout(timer);
    bench.replaceChildren();
    return look().catch(fail);
  }

  async function load(team, cases, more, limit) {
    const offset = cases.querySelectorAll('.case:not(.closed)').length; // closed ones are off the server's list too
    more.replaceChildren(h('span.pulse'));
    try {
      const { cases: found } = await get(`/api/memory/cases/${team.slug}?offset=${offset}&limit=${limit}`, { signal: ctx.signal });
      const { open: waiting } = found.some(kase => kase.proposal) ? await get('/api/memory/proposals', { signal: ctx.signal }) : { open: [] };
      cases.append(...found.map(kase => row(team, kase, waiting.find(proposal => proposal.id === kase.proposal))));
      light();
      const now = teams.find(it => it.slug === team.slug), left = found.length < limit ? 0 : now.waiting - offset - found.length;
      more.replaceChildren(...(left > 0 ? [h('button.btn', { type: 'button', onclick: () => load(team, cases, more, MORE) }, `Show ${Math.min(left, MORE)} more`), h('span.quiet.left', `${count(left)} left`)] : []));
    } catch (error) {
      if (error.name !== 'AbortError') more.replaceChildren(h('p.quiet', error.message), h('button.btn', { onclick: () => load(team, cases, more, limit) }, 'Try again'));
    }
  }

  function close(made) {
    made.classList.add('closed');
    setTimeout(() => made.remove(), matchMedia('(prefers-reduced-motion: reduce)').matches ? 0 : 420);
  }
  async function recount() {
    const answer = await get('/api/memory/caretakers', { signal: ctx.signal });
    teams = answer.teams;
    told(answer); drawTeams();
    for (const [slug, made] of benches) {
      const { waiting } = teams.find(team => team.slug === slug);
      made.querySelector('.cases-left').textContent = waiting ? `${plural(waiting, 'case')}. ` : '';
      const left = made.querySelector('.left');
      if (left) left.textContent = `${count(waiting - made.querySelectorAll('.case:not(.closed)').length)} left`;
    }
  }

  function row(team, kase, proposal) {
    const robot = h('div.robot');
    const button = h('button.btn.ask', { type: 'button', onclick: () => run() }, kase.sure ? 'See what HTM would do' : 'Ask the robot');
    const made = h('li.case', { 'data-articles': kase.sides.flatMap(side => side.article_ids || []).join(' ') },
      h('div.top', h('p.alike', kase.why), button), pair(kase), robot);
    const settle = (what, after) => {
      if (what === 'dismiss') { decide(made); robot.replaceChildren(); button.hidden = false; button.focus(); return; }
      const gone = Object.keys(after.marks).filter(id => after.marks[id] === 'go');
      const next = made.nextElementSibling?.querySelector('.ask');
      close(made);
      for (const other of made.parentNode.querySelectorAll('.case:not(.closed)')) if (gone.some(id => other.querySelector(`:scope > .pair > .side[data-id="${id}"]`))) close(other);
      next?.focus({ preventScroll: true });
      recount().catch(() => {}); applied().catch(() => {});
      toast(after.verdict === 'keep' ? 'The case is closed. No memory changed.' : 'Done. The memory has changed.');
    };
    async function run() {
      asking = new AbortController();
      const stop = () => asking?.abort();
      ctx.signal.addEventListener('abort', stop);
      root.classList.add('asking');
      for (const other of root.querySelectorAll('.ask')) other.disabled = true;
      button.hidden = true;
      made.classList.add('active');
      try {
        const given = await ask(robot, { team: team.slug, kase, signal: asking.signal, stop });
        if (given) show(robot, made, kase, given, settle);
        else { robot.replaceChildren(h('p.quiet', 'The robot gave no decision. Ask again, or go on to the next case.')); button.hidden = false; }
      } catch (error) {
        robot.replaceChildren(...(error.name === 'AbortError' ? [] : [h('p.trouble', { role: 'alert' }, error.message)]));
        button.hidden = false;
      } finally {
        ctx.signal.removeEventListener('abort', stop);
        asking = null;
        made.classList.remove('active');
        root.classList.remove('asking');
        for (const other of [...benches.values()].flatMap(it => [...it.querySelectorAll('.ask')])) other.disabled = false;
      }
    }
    if (proposal) { button.hidden = true; show(robot, made, kase, proposal, settle); }
    if (asking) button.disabled = true;
    return made;
  }

  /** What was applied since the server started, with the way back where there is one */
  async function applied() {
    const { applied: all } = await get('/api/memory/proposals', { signal: ctx.signal });
    done.replaceChildren(...(all.length ? [h('h3', 'Applied since the app was started'), h('ul', all.slice(0, 8).map(it =>
      h('li', h('span', titled(it.title)), it.back ? h('button.btn.bare', { type: 'button', onclick: event => back(it, event.currentTarget) }, 'Undo') : h('span.quiet', it.verdict === 'keep' ? 'nothing changed' : 'cannot be undone'))))] : []));
  }
  async function back(it, button) {
    button.disabled = true;
    try { await post(`/api/memory/proposals/${it.id}/undo`); refresh(); toast('Undone.'); await applied(); }
    catch (error) { toast(error.message, true); button.disabled = false; }
  }

  /** Cases about the lit articles stay bright */
  function light() {
    const lit = state.focus?.ids;
    for (const made of root.querySelectorAll('.case')) made.classList.toggle('dark', Boolean(lit) && !made.dataset.articles.split(' ').some(id => lit.has(Number(id))));
  }
  ctx.on('focus', light);
  look().catch(fail);
  applied().catch(() => {});
  return { stop() { clearTimeout(timer); asking?.abort(); document.querySelector('dialog.confirm-change')?.remove(); } };
}
