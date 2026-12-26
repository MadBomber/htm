// The crew as a picture: a spindle, as in a dividing cell. The planner is one
// pole and the writer the other; the three that look things up are between them.
import { s } from '../ui.js';

const PLACES = { planner: [34, 84], librarian: [152, 26], cataloguer: [152, 84], analyst: [152, 142], writer: [268, 84], skeptic: [336, 84] };
const FIBRES = [['planner', 'librarian'], ['planner', 'cataloguer'], ['planner', 'analyst'], ['librarian', 'writer'], ['cataloguer', 'writer'], ['analyst', 'writer'], ['writer', 'skeptic']];
export const ROLES = {
  planner: ['Planner', 'turns the question into searches'], librarian: ['Librarian', 'finds texts and chooses what the writer reads'],
  cataloguer: ['Cataloguer', 'looks up diseases, drugs and genes'], analyst: ['Analyst', 'draws a chart when numbers help'],
  writer: ['Writer', 'answers from what was found, and cites it'], skeptic: ['Skeptic', 'holds each statement against its source']
};

const curve = ([x1, y1], [x2, y2]) => `M${x1} ${y1}C${(x1 + x2) / 2} ${y1 + (y2 - y1) * .75} ${(x1 + x2) / 2} ${y2} ${x2} ${y2}`;

/** @returns {{el: SVGElement, set(robot, state, seconds)}} state: waiting, working, done, skipped, stopped or failed */
export function diagram() {
  const fibres = FIBRES.map(([from, to]) => ({ to, el: s('path', { d: from === 'planner' ? curve(PLACES[from], PLACES[to]) : curve(PLACES[to], PLACES[from]), class: 'fibre' }) }));
  const robots = Object.entries(PLACES).map(([name, [x, y]]) => {
    const time = s('text', { x, y: y + 34, class: 'time' });
    const el = s('g', { class: 'robot', 'data-robot': name, 'data-state': 'waiting' },
      s('title', {}, `${ROLES[name][0]}: ${ROLES[name][1]}`),
      s('circle', { cx: x, cy: y, r: 17, class: 'halo' }), s('circle', { cx: x, cy: y, r: 7.5, class: 'ring' }), s('circle', { cx: x, cy: y, r: 3, class: 'core' }),
      s('text', { x, y: y + 21, class: 'name' }, ROLES[name][0]), time);
    return [name, { el, time }];
  });
  const byName = Object.fromEntries(robots);
  const el = s('svg', { class: 'spindle', viewBox: '0 0 370 182', role: 'img', 'aria-label': 'The crew: planner, then librarian, cataloguer and analyst together, then writer, then skeptic' },
    s('g', {}, fibres.map(fibre => fibre.el)), robots.map(([, robot]) => robot.el));
  return {
    el,
    set(name, state, seconds) {
      const robot = byName[name];
      if (!robot) return;
      robot.el.dataset.state = state;
      robot.time.textContent = state === 'skipped' ? 'not needed' : state === 'working' || state === 'waiting' ? '' : `${seconds} s`;
      for (const fibre of fibres) if (fibre.to === name) fibre.el.dataset.state = state;
    }
  };
}
