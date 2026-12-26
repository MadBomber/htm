// A small, deterministic force layout for the knowledge graph. It is computed
// once on the given nodes and edges (no animation loop, no hairball), seeded so
// the same graph always lands the same way. Nodes of one community start near
// each other, which separates the clusters before the springs settle.
//
//   const points = settle(nodes, edges, { width, height });  // Map id -> {x, y}

/** A tiny seeded generator so a layout is repeatable. */
function rng(seed) {
  let state = seed >>> 0 || 1;
  return () => {
    state ^= state << 13; state ^= state >>> 17; state ^= state << 5; state >>>= 0;
    return state / 4294967296;
  };
}

/**
 * @param {Array} nodes  each { id, community, articles }
 * @param {Array} edges  each { source, target, weight }  (ids)
 * @param {{width:number, height:number, iterations?:number}} opts
 * @returns {Map<number, {x:number, y:number}>}
 */
export function settle(nodes, edges, { width, height, iterations = 300, margin = 44 }) {
  const random = rng(nodes.length * 2654435761);
  const pos = new Map();
  const centre = { x: width / 2, y: height / 2 };

  // Seed each community on its own ring, so clusters begin apart.
  const groups = [...new Set(nodes.map(n => n.community))];
  const ringOf = new Map(groups.map((g, i) => [g, i]));
  const radius = Math.min(width, height) * 0.42;
  nodes.forEach(node => {
    const ring = (ringOf.get(node.community) + 1) / (groups.length + 1);
    const angle = random() * Math.PI * 2;
    pos.set(node.id, {
      x: centre.x + Math.cos(angle) * radius * ring + (random() - 0.5) * 40,
      y: centre.y + Math.sin(angle) * radius * ring + (random() - 0.5) * 40,
      vx: 0, vy: 0
    });
  });

  const present = new Set(nodes.map(n => n.id));
  const links = edges.filter(e => present.has(e.source) && present.has(e.target));
  const degree = new Map(nodes.map(n => [n.id, 1]));
  links.forEach(e => { degree.set(e.source, degree.get(e.source) + 1); degree.set(e.target, degree.get(e.target) + 1); });

  const area = width * height;
  const k = Math.sqrt(area / Math.max(nodes.length, 1)) * 0.95; // ideal spacing
  let temp = Math.min(width, height) * 0.1;
  const gravity = 0.045; // pull to the centre: keeps loosely-tied nodes from the edges

  for (let step = 0; step < iterations; step++) {
    // Repulsion between every pair (n is small enough for O(n^2)).
    for (let i = 0; i < nodes.length; i++) {
      const a = pos.get(nodes[i].id);
      for (let j = i + 1; j < nodes.length; j++) {
        const b = pos.get(nodes[j].id);
        let dx = a.x - b.x, dy = a.y - b.y;
        let dist = Math.hypot(dx, dy) || 0.01;
        if (dist > k * 4) continue;               // ignore far pairs: keeps it quick
        const force = (k * k) / dist;
        dx /= dist; dy /= dist;
        a.vx += dx * force; a.vy += dy * force;
        b.vx -= dx * force; b.vy -= dy * force;
      }
    }
    // Attraction along edges (stronger for heavier edges).
    for (const edge of links) {
      const a = pos.get(edge.source), b = pos.get(edge.target);
      let dx = a.x - b.x, dy = a.y - b.y;
      const dist = Math.hypot(dx, dy) || 0.01;
      const force = (dist * dist) / k * (0.4 + 0.6 * (edge.weight ?? 0.5));
      dx /= dist; dy /= dist;
      a.vx -= dx * force / degree.get(edge.source);
      a.vy -= dy * force / degree.get(edge.source);
      b.vx += dx * force / degree.get(edge.target);
      b.vy += dy * force / degree.get(edge.target);
    }
    // Pull to the centre so loosely-tied nodes do not pile on the edges.
    for (const node of nodes) {
      const p = pos.get(node.id);
      const tie = 1 / Math.sqrt(degree.get(node.id)); // the fewer the links, the firmer the pull
      p.vx += (centre.x - p.x) * gravity * tie;
      p.vy += (centre.y - p.y) * gravity * tie;
      const speed = Math.hypot(p.vx, p.vy) || 0.01;
      const move = Math.min(speed, temp);
      p.x += (p.vx / speed) * move;
      p.y += (p.vy / speed) * move;
      p.vx *= 0.85; p.vy *= 0.85;
    }
    temp *= 0.985; // cool down
  }

  // Fit the settled cloud into the frame, so it fills the space without nodes
  // piling on a straight edge (what a hard clamp would cause).
  return fit(nodes, pos, width, height, margin);
}

function fit(nodes, pos, width, height, margin) {
  const xs = nodes.map(n => pos.get(n.id).x), ys = nodes.map(n => pos.get(n.id).y);
  const minX = Math.min(...xs), maxX = Math.max(...xs), minY = Math.min(...ys), maxY = Math.max(...ys);
  const spanX = Math.max(maxX - minX, 1), spanY = Math.max(maxY - minY, 1);
  // Each way on its own, within reason: names are wide, so a wide cloud has more room for them
  const both = Math.min((width - 2 * margin) / spanX, (height - 2 * margin) / spanY);
  const sx = Math.min((width - 2 * margin) / spanX, both * 1.7), sy = Math.min((height - 2 * margin) / spanY, both * 1.7);
  const offX = (width - spanX * sx) / 2, offY = (height - spanY * sy) / 2;
  const result = new Map();
  for (const node of nodes) {
    const p = pos.get(node.id);
    result.set(node.id, { x: offX + (p.x - minX) * sx, y: offY + (p.y - minY) * sy });
  }
  return result;
}

/**
 * Lays out each group of joined nodes by itself: the largest gets a part of the
 * frame of its own, the others stand in rows beside it (below it in a tall frame).
 * @param {number[][]} groups  ids, from components()
 * @returns {Map<number, {x:number, y:number}>}
 */
export function arrange(nodes, edges, groups, { width, height }) {
  const byId = new Map(nodes.map(n => [n.id, n])), points = new Map();
  const [first, ...rest] = [...groups].sort((a, b) => b.length - a.length);
  if (!first) return points;

  const wide = width >= height, count = nodes.length;
  const share = rest.length ? Math.min(0.62, Math.max(0.3, first.length / count + 0.08)) : 1;
  const main = wide ? { x: 0, y: 0, w: width * share, h: height } : { x: 0, y: 0, w: width, h: height * share };
  const side = wide ? { x: main.w, y: 0, w: width - main.w, h: height } : { x: 0, y: main.h, w: width, h: height - main.h };
  const place = (ids, box, margin) => {
    const inside = new Set(ids);
    const spots = settle(ids.map(id => byId.get(id)), edges.filter(e => inside.has(e.source)), { width: box.w, height: box.h, margin, iterations: 260 });
    for (const [id, p] of spots) points.set(id, { x: box.x + p.x, y: box.y + p.y });
  };
  place(first, main, 56);
  if (rest.length) for (const { ids, box } of rows(rest, side)) place(ids, box, Math.min(26, box.h / 4));
  return points;
}

/** Boxes in rows, as large as the frame allows, each row spread over the width. */
export function rows(groups, frame) {
  const size = (ids, scale) => ({ w: Math.min(frame.w, (70 + 46 * Math.sqrt(ids.length)) * scale), h: (34 + 30 * Math.sqrt(ids.length)) * scale });
  let lines = [];
  for (let scale = 2.2; scale > 0.3; scale *= 0.93) {
    lines = [[]];
    let used = 0;
    for (const ids of groups) {
      const { w, h } = size(ids, scale);
      if (used + w > frame.w && lines.at(-1).length) { lines.push([]); used = 0; }
      lines.at(-1).push({ ids, w, h });
      used += w;
    }
    if (lines.reduce((sum, line) => sum + Math.max(...line.map(b => b.h)), 0) <= frame.h) break;
  }
  const tall = line => Math.max(...line.map(b => b.h));
  const gap = Math.max(0, frame.h - lines.reduce((sum, line) => sum + tall(line), 0)) / (lines.length + 1);
  let y = frame.y + gap;
  return lines.flatMap(line => {
    const spare = Math.max(0, frame.w - line.reduce((sum, b) => sum + b.w, 0)) / line.length;
    let x = frame.x;
    const boxes = line.map(b => { const box = { x, y, w: b.w + spare, h: tall(line) }; x += box.w; return { ids: b.ids, box }; });
    y += tall(line) + gap;
    return boxes;
  });
}

/**
 * Where each name stands: beside, under or over its point, wherever it meets no
 * other name and no point. The names in the most articles choose first.
 * @returns {Map<number, {x:number, y:number, anchor:string}>} only the names that found a place
 */
export function placeNames(nodes, points, radius, name, { width, height, letter = 6.1, line = 14 }) {
  const dots = nodes.filter(n => points.has(n.id)).map(n => { const p = points.get(n.id), r = radius(n); return { x: p.x - r, y: p.y - r, w: 2 * r, h: 2 * r }; });
  const taken = [];
  const meets = box => o => box.x < o.x + o.w && box.x + box.w > o.x && box.y < o.y + o.h && box.y + box.h > o.y;
  const free = (box, over) => box.x > 2 && box.y > 2 && box.x + box.w < width - 2 && box.y + box.h < height - 2 &&
    !taken.some(meets(box)) && (over || !dots.some(meets(box)));
  const spots = new Map();
  for (const n of [...nodes].sort((a, b) => b.articles - a.articles || a.id - b.id)) {
    const p = points.get(n.id);
    if (!p) continue;
    const r = radius(n), w = name(n).length * letter + 4;
    const tries = [
      [{ x: r + 4, y: 4, anchor: 'start' }, { x: p.x + r + 2, y: p.y - line / 2 }],
      [{ x: -r - 4, y: 4, anchor: 'end' }, { x: p.x - r - 2 - w, y: p.y - line / 2 }],
      [{ x: 0, y: r + 12, anchor: 'middle' }, { x: p.x - w / 2, y: p.y + r + 1 }],
      [{ x: 0, y: -r - 4, anchor: 'middle' }, { x: p.x - w / 2, y: p.y - r - line - 1 }]
    ];
    const fits = over => tries.find(([, at]) => free({ ...at, w, h: line }, over));
    const hit = fits(false) || (n.articles >= 6 && fits(true)); // a hub is named even over the points around it
    if (!hit) continue;
    taken.push({ ...hit[1], w, h: line });
    spots.set(n.id, hit[0]);
  }
  return spots;
}
