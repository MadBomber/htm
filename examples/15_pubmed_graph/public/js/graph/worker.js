// Runs the layout beside the page, so that the page only draws.
//
// In:  { type: 'start', …of Layout, warm: steps before it is first shown, at: places to go on from, heat, shown }, and changes: 'shown', 'layer', 'grouped', 'heat', 'run', 'hold', 'free' (a buffer back)
// Out: { type: 'places', places: Float32Array [x, y, …], heat, ms }
import { Layout } from './layout.js';

const PAUSE = 14;   // ms from one step to the next: no faster than the screen
let layout = null, running = true, buffers = [], timer = null, spent = 0, unseen = false;

function step() {
  timer = null;
  const from = performance.now();
  layout.tick();
  spent = performance.now() - from;
  publish();
  schedule(Math.max(0, PAUSE - spent));
}
function schedule(wait = 0) {
  if (timer === null && layout && running && !layout.cold) timer = setTimeout(step, wait);
}
// Two buffers go back and forth. When the page has both, the
// places wait until one is back.
function publish() {
  const places = buffers.pop();
  unseen = !places;
  if (unseen) return;
  for (let i = 0; i < layout.N; i++) { places[i * 2] = layout.x[i]; places[i * 2 + 1] = layout.y[i]; }
  postMessage({ type: 'places', places, heat: layout.heat, cold: layout.cold, ms: spent }, [places.buffer]);
}

const CHANGES = {
  start({ warm, at, heat = 1, shown, ...graph }) {
    layout = new Layout(graph);
    layout.heat = heat;
    if (shown) layout.shown.set(shown);
    if (at) for (let i = 0; i < layout.N; i++) { layout.x[i] = at[i * 2]; layout.y[i] = at[i * 2 + 1]; }
    buffers = [new Float32Array(layout.N * 2), new Float32Array(layout.N * 2)];
    for (let n = warm; n && !layout.cold; n--) layout.tick();
    publish();
  },
  shown({ shown }) { layout.shown.set(shown); layout.reheat(0.4); },
  layer({ at, on, count }) { Object.assign(layout.layers[at], { on, count }); layout.reheat(0.4); },
  grouped({ on }) { layout.grouped = on; layout.heat = 1; },
  heat({ to }) { layout.reheat(to); },
  run({ on }) { running = on; },
  hold({ point, x, y }) {
    layout.held = point;
    if (point < 0) return;
    layout.x[point] = x; layout.y[point] = y;
    layout.reheat(0.25);
  },
  free({ places }) { buffers.push(places); if (unseen) publish(); }
};
onmessage = ({ data: { type, ...change } }) => { CHANGES[type](change); schedule(); };
