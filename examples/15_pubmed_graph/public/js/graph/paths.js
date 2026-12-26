// Walking the graph. usable = { shown, layers: [{ on, count }] } says which
// points and lines may be used; layers are in the order of model.beside.layer.

/** visit(other, layer) for each usable line of point i. */
export function eachLine(beside, usable, i, visit) {
  const { start, other, layer, line } = beside;
  for (let slot = start[i]; slot < start[i + 1]; slot++) {
    const its = usable.layers[layer[slot]];
    if (its.on && line[slot] < its.count && usable.shown[other[slot]]) visit(other[slot], layer[slot]);
  }
}

/**
 * The points within steps of the start: Map of point => steps to it. It does
 * not go on through a point with more than hub lines, as "Down syndrome"
 * would make everything a neighbour of everything.
 */
export function neighbourhood(beside, usable, start, steps, hub = Infinity) {
  const found = new Map([].concat(start).map(i => [i, 0]));
  let edge = [...found.keys()];
  for (let step = 1; step <= steps; step++) {
    const next = [];
    for (const i of edge) {
      if (step > 1 && beside.start[i + 1] - beside.start[i] > hub) continue;
      eachLine(beside, usable, i, other => { if (!found.has(other)) { found.set(other, step); next.push(other); } });
    }
    edge = next;
  }
  return found;
}

/**
 * The best chain between two points: [{ point, layer }], where layer is the
 * line that leads to the point (null for the first), or null when there is none.
 *
 * cost(i): what it costs to go through a point. With 1 for all it is the
 * chain of the fewest steps; with more for well connected points it is one
 * that says something. toll(layer) is added for a line of that layer.
 */
export function shortestPath(beside, usable, from, to, cost = () => 1, toll = () => 0) {
  const best = new Map([[from, 0]]), came = new Map(), done = new Set(), heap = new Heap();
  heap.push(from, 0);
  while (heap.size) {
    const i = heap.pop();
    if (done.has(i)) continue;
    if (i === to) return chain(came, from, to);
    done.add(i);
    const leaving = best.get(i) + (i === from ? 0 : cost(i));
    eachLine(beside, usable, i, (other, layer) => {
      const total = leaving + toll(layer) + 1e-3; // of two equal chains the one with fewer steps
      if (done.has(other) || total >= (best.get(other) ?? Infinity)) return;
      best.set(other, total);
      came.set(other, { from: i, layer });
      heap.push(other, total);
    });
  }
  return null;
}

/** Costs for shortestPath. links: lines of each point. */
export const COSTS = {
  short: links => i => 1 + Math.log2(1 + links[i]) / 1000, // of the shortest, the one through the least connected points
  telling: links => i => Math.log2(1 + links[i]) ** 2
};

function chain(came, from, to) {
  const steps = [];
  for (let at = to; at !== from; at = came.get(at).from) steps.unshift({ point: at, layer: came.get(at).layer });
  return [{ point: from, layer: null }, ...steps];
}

class Heap {
  constructor() { this.items = []; this.keys = []; }
  get size() { return this.items.length; }
  push(item, key) {
    const { items, keys } = this;
    let at = items.length;
    while (at && keys[(at - 1) >> 1] > key) { const up = (at - 1) >> 1; items[at] = items[up]; keys[at] = keys[up]; at = up; }
    items[at] = item; keys[at] = key;
  }
  pop() {
    const { items, keys } = this, first = items[0], item = items.pop(), key = keys.pop(), size = items.length;
    if (!size) return first;
    let at = 0;
    for (;;) {
      let down = at * 2 + 1;
      if (down >= size) break;
      if (down + 1 < size && keys[down + 1] < keys[down]) down++;
      if (keys[down] >= key) break;
      items[at] = items[down]; keys[at] = keys[down]; at = down;
    }
    items[at] = item; keys[at] = key;
    return first;
  }
}
