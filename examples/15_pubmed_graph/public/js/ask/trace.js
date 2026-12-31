// What each robot did, in plain words, as it happens.
import { h } from '../ui.js';
import { ROLES } from './diagram.js';

export function trace() {
  const list = h('ol.trace'), summary = h('summary', 'What the crew does'), el = h('details.work', { open: true }, summary, list);
  const groups = new Map();

  function group(robot) {
    if (!groups.has(robot)) {
      const steps = h('ol'), note = h('span.spent'), item = h('li', { 'data-robot': robot }, h('p.who', ROLES[robot][0], note), steps);
      groups.set(robot, { item, steps, note });
      // In the order of the crew, whoever is first
      const order = Object.keys(ROLES);
      list.insertBefore(item, [...list.children].find(other => order.indexOf(other.dataset.robot) > order.indexOf(robot)) || null);
    }
    return groups.get(robot);
  }

  const told = {
    el,
    on(name, event) {
      if (name === 'tool') group(event.robot).steps.append(h('li.open', h('span.call', event.says)));
      else if (name === 'tool_result') {
        const step = [...group(event.robot).steps.querySelectorAll('.open')][0];
        step?.classList.remove('open');
        step?.classList.toggle('bad', !event.ok);
        step?.append(h('span.result', event.says));
      } else if (name === 'robot' && event.state !== 'working' && event.state !== 'skipped') {
        const { note, steps } = group(event.robot), tokens = (event.tokens_in || 0) + (event.tokens_out || 0);
        note.textContent = [`${event.seconds} s`, tokens ? `${tokens.toLocaleString('en-US')} tokens` : ''].filter(Boolean).join(', ');
        if (event.note) steps.append(h('li.bad', h('span.call', event.note)));
      }
    },
    /** Folds the trace into one line */
    done(page) {
      const tokens = page.crew.reduce((sum, robot) => sum + (robot.tokens_in || 0) + (robot.tokens_out || 0), 0);
      summary.textContent = `How the crew worked: ${Math.round(page.seconds)} s${tokens ? `, ${tokens.toLocaleString('en-US')} tokens` : ''}`;
      el.open = false;
    },
    /** Fills the trace of a page that was made earlier */
    replay(page) {
      for (const [name, event] of page.steps || []) told.on(name, event);
      for (const robot of page.crew) told.on('robot', robot);
      told.done(page);
    }
  };
  return told;
}
