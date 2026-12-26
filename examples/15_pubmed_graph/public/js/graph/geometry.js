// Shapes on a plane, and the view of it: { scale, x, y } where x, y is the
// screen place of the plane's origin.
export const MIN_SCALE = 0.02, MAX_SCALE = 20;
const clamp = (value, low, high) => Math.min(Math.max(value, low), high);

/** Corners of the smallest convex shape around [x, y] places, in order. */
export function hull(places) {
  if (places.length < 3) return places.slice();
  const sorted = places.slice().sort((a, b) => a[0] - b[0] || a[1] - b[1]);
  const half = list => {
    const kept = [];
    for (const p of list) {
      while (kept.length > 1) {
        const a = kept[kept.length - 2], b = kept[kept.length - 1];
        if ((b[0] - a[0]) * (p[1] - a[1]) - (b[1] - a[1]) * (p[0] - a[0]) > 0) break;
        kept.pop();
      }
      kept.push(p);
    }
    return kept.slice(0, -1);
  };
  return half(sorted).concat(half(sorted.reverse()));
}

/** Whether [x, y, x, y …] goes around the place. */
export function inside(outline, px, py) {
  let within = false;
  for (let i = 0, j = outline.length - 2; i < outline.length; j = i, i += 2) {
    const [ax, ay, bx, by] = [outline[i], outline[i + 1], outline[j], outline[j + 1]];
    if ((ay > py) !== (by > py) && px < (bx - ax) * (py - ay) / (by - ay) + ax) within = !within;
  }
  return within;
}

/** Edges of the middle of the values: a few far-off points do not count. */
export function middle(values, left_out = 0.01) {
  const sorted = Float32Array.from(values).sort(), low = Math.floor(sorted.length * left_out);
  return [sorted[low], sorted[sorted.length - 1 - low]];
}

/** The view that fits these points into the free part of the screen: { left, top, right, bottom }. */
export function fitted(points, places, free, { most = 3, left_out = 0.01 } = {}) {
  if (!points.length) return null;
  const [x0, x1] = middle(points.map(i => places[i * 2]), left_out), [y0, y1] = middle(points.map(i => places[i * 2 + 1]), left_out);
  const scale = clamp(0.92 * Math.min((free.right - free.left) / (x1 - x0 + 40), (free.bottom - free.top) / (y1 - y0 + 40)), MIN_SCALE, most);
  return { scale, x: (free.left + free.right) / 2 - scale * (x0 + x1) / 2, y: (free.top + free.bottom) / 2 - scale * (y0 + y1) / 2 };
}

/** The same view, closer by this factor, with the place under the pointer kept. */
export function zoomed(view, px, py, factor) {
  const scale = clamp(view.scale * factor, MIN_SCALE, MAX_SCALE), k = scale / view.scale;
  return { scale, x: px - (px - view.x) * k, y: py - (py - view.y) * k };
}

/** Part t (0 to 1) of the way from one view to another. The middle of the screen [cx, cy] moves evenly while zooming. */
export function between(from, to, t, cx, cy) {
  const scale = from.scale * (to.scale / from.scale) ** t;
  const [ax, ay] = [(cx - from.x) / from.scale, (cy - from.y) / from.scale], [bx, by] = [(cx - to.x) / to.scale, (cy - to.y) / to.scale];
  // when zooming in, most of the way is gone while it is still far out
  const part = Math.abs(to.scale - from.scale) < 1e-9 ? t : (1 / from.scale - 1 / scale) / (1 / from.scale - 1 / to.scale);
  return { scale, x: cx - (ax + (bx - ax) * part) * scale, y: cy - (ay + (by - ay) * part) * scale };
}
