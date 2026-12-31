// What is written and outlined over the points, on a 2D canvas: the topics, the
// rings of what is picked, and the names, as many as fit.
import { caption } from './model.js';
import { hull } from './geometry.js';
import { shorten } from '../ui.js';

const FONT = 'Archivo, system-ui, sans-serif';
const RANK = { robot: 1e6, entity: 3, tag: 1, article: 1.6, proposition: 0.05 };
const LINE = 17, MARGIN = 6;

/** Whether [left, middle, right] is free of the boxes. */
export const fits = ([left, y, right], boxes) =>
  !boxes.some(b => left < b[2] + MARGIN && right > b[0] - MARGIN && Math.abs(y - b[1]) < LINE);

/** Points in the order in which they get a name. */
export const byRank = ({ N, kindOf, links }) =>
  Array.from({ length: N }, (_, i) => i).sort((a, b) => links[b] * RANK[kindOf[b]] - links[a] * RANK[kindOf[a]]);

/** Middle and spread of a topic's shown points, without the few that are far off. */
export function outline(points, at, shown) {
  let sx = 0, sy = 0, n = 0, spread = 0;
  for (const i of points) if (shown[i]) { sx += at[i * 2]; sy += at[i * 2 + 1]; n++; }
  if (!n) return null;
  const x = sx / n, y = sy / n;
  for (const i of points) if (shown[i]) spread += (at[i * 2] - x) ** 2 + (at[i * 2 + 1] - y) ** 2;
  const most = (1.5 * 1.35) ** 2 * spread / n;
  const inside = points.filter(i => shown[i] && (at[i * 2] - x) ** 2 + (at[i * 2 + 1] - y) ** 2 <= most);
  return hull(inside.map(i => [at[i * 2], at[i * 2 + 1]]));
}

export class Labels {
  constructor(canvas, model) {
    this.canvas = canvas;
    this.ink = canvas.getContext('2d');
    this.model = model;
    this.order = byRank(model);
    this.widths = new Map();
    this.last = new Set(); // named in the last picture: they go first, or names would flicker
    this.topics = model.clusters.map(() => null); // where each topic's name is, for the pointer
  }

  resize(width, height, dpr) {
    this.canvas.width = Math.round(width * dpr);
    this.canvas.height = Math.round(height * dpr);
    Object.assign(this, { width, height, dpr });
    const [terms, most, size] = width < 700 ? [1, 26, 12] : [2, 44, 13];
    this.texts = this.model.clusters.map(({ name }) => shorten(name.split(', ').slice(0, terms).join(', '), most));
    this.topicFont = `600 ${size}px ${FONT}`;
  }

  /** The names were measured with another font. */
  forget() { this.widths.clear(); }

  topicAt(px, py) {
    return this.topics.findIndex(box => box && px >= box[0] - 4 && px <= box[2] + 4 && Math.abs(py - box[1]) < 12);
  }

  /**
   * scene: { at, goals, view, magnify, shown, grouped, topic, hoveredTopic, quiet, lit, picked, hovered, near, path, alone, free }
   * alone: only the neighbourhood of the picked point is drawn
   * goals: brightness (see lighting.js); quiet: something is picked, so the topics step back
   */
  draw(scene) {
    const { ink, dpr, width, height } = this;
    ink.setTransform(dpr, 0, 0, dpr, 0, 0);
    ink.clearRect(0, 0, width, height);
    ink.textBaseline = 'middle';
    ink.lineJoin = 'round';
    const boxes = [];
    this.topics.fill(null);
    if (scene.grouped) this.drawTopics(scene, boxes);
    for (const i of [scene.picked, scene.hovered]) if (i >= 0) this.ring(scene, i);
    scene.path?.forEach(i => this.ring(scene, i));
    this.drawNames(scene, boxes);
  }

  place({ at, view }, i) { return [at[i * 2] * view.scale + view.x, at[i * 2 + 1] * view.scale + view.y]; }

  ring(scene, i) {
    const { ink } = this, [px, py] = this.place(scene, i);
    ink.strokeStyle = '#e9eef6';
    ink.lineWidth = i === scene.hovered ? 1.25 : 2;
    ink.beginPath();
    ink.arc(px, py, Math.max(this.model.radius[i] * scene.magnify, 2) * (scene.goals[i] > 1 ? 1.18 : 1) + 4, 0, 7);
    ink.stroke();
  }

  drawTopics(scene, boxes) {
    const { ink, model } = this, { view, at, shown, topic, hoveredTopic, quiet, lit } = scene;
    const names = [];
    model.clusters.forEach(({ points }, c) => {
      const corners = outline(points, at, shown)?.map(([x, y]) => [x * view.scale + view.x, y * view.scale + view.y]);
      if (!corners?.length) return;
      const chosen = c === topic, back = !chosen && (quiet || topic >= 0 || lit);
      this.cell(corners, 10);
      ink.fillStyle = `rgba(163,177,198,${back ? 0.012 : 0.04})`;
      ink.strokeStyle = `rgba(163,177,198,${chosen ? 0.95 : c === hoveredTopic ? 0.75 : back ? 0.13 : 0.34})`;
      ink.lineWidth = chosen ? 2 : 1;
      ink.fill();
      ink.stroke();
      const xs = corners.map(p => p[0]), ys = corners.map(p => p[1]);
      names.push({ c, back, px: (Math.min(...xs) + Math.max(...xs)) / 2, places: [Math.min(...ys) - 22, Math.max(...ys) + 22] });
    });
    // Larger topics go first; a name that would cover another goes below its outline
    ink.font = this.topicFont;
    ink.textAlign = 'center';
    ink.lineWidth = 4;
    ink.strokeStyle = 'rgba(7,11,19,.9)';
    for (const { c, back, px: middle, places } of names) {
      if (back && quiet) continue;
      const half = ink.measureText(this.texts[c]).width / 2;
      const px = this.within(middle, half, scene.free);
      const y = places.find(py => fits([px - half, py, px + half], boxes));
      if (y === undefined) continue;
      this.topics[c] = [px - half, y, px + half];
      boxes.push(this.topics[c]);
      ink.strokeText(this.texts[c], px, y);
      ink.fillStyle = back && c !== hoveredTopic ? '#7e8da5' : '#ffffff';
      ink.fillText(this.texts[c], px, y);
    }
    ink.textAlign = 'left';
  }

  // A name near the edge moves in as far as its topic can still be told; one that is off the screen stays there
  within(middle, half, { left, right }) {
    const moved = Math.min(Math.max(middle, left + half - 14), right - half + 14);
    return Math.abs(moved - middle) < half ? moved : middle;
  }

  // A soft shape around the corners, this many pixels outside of them
  cell(corners, margin) {
    const { ink } = this, cx = corners.reduce((sum, p) => sum + p[0], 0) / corners.length, cy = corners.reduce((sum, p) => sum + p[1], 0) / corners.length;
    const out = corners.map(([px, py]) => { const d = Math.hypot(px - cx, py - cy) || 1, k = (d + margin) / d; return [cx + (px - cx) * k, cy + (py - cy) * k]; });
    const half = (a, b) => [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2];
    ink.beginPath();
    if (out.length < 3) { ink.arc(cx, cy, margin * 2, 0, 7); return; }
    ink.moveTo(...half(out.at(-1), out[0]));
    out.forEach((corner, k) => ink.quadraticCurveTo(...corner, ...half(corner, out[(k + 1) % out.length])));
    ink.closePath();
  }

  widthOf(i, most, text) {
    const key = i * 100 + most;
    if (!this.widths.has(key)) this.widths.set(key, this.ink.measureText(text).width);
    return this.widths.get(key);
  }

  drawNames(scene, boxes) {
    const { ink, width, height, order, model } = this, { goals, view, picked, near, path, lit, grouped, alone, free } = scene;
    const topics = boxes.length, named = new Set();
    ink.font = `12px ${FONT}`;
    ink.lineWidth = 3.5;
    ink.strokeStyle = 'rgba(7,11,19,.88)';
    const must = path || (picked >= 0 ? [picked] : []);
    const name = i => {
      if (named.has(i) || goals[i] < 0.5) return;
      const always = must.includes(i);
      if (!always && model.kindOf[i] === 'proposition' && view.scale < 2.5) return;
      const [px, py] = this.place(scene, i);
      if (px < -20 || py < 0 || px > width || py > height) return;
      const gap = model.radius[i] * scene.magnify + 7;
      let text, wide, left;
      // to the right of its point, or to the left where the free part ends, or shorter
      for (const most of always ? [60, 38, 24] : [38]) {
        text = shorten(caption(model, i), most);
        wide = this.widthOf(i, most, text);
        left = px + gap + wide > free.right + 16 && px - gap - wide > free.left ? px - gap - wide : px + gap;
        if (left + wide <= free.right + 16) break;
      }
      // what must have a name may have it a line higher or lower
      const y = (always ? [py, py - LINE, py + LINE, py - 2 * LINE, py + 2 * LINE] : [py]).find(line => fits([left, line, left + wide], boxes));
      if (y === undefined) return;
      boxes.push([left, y, left + wide]);
      named.add(i);
      ink.strokeText(text, left, y);
      ink.fillStyle = always || goals[i] >= 1 ? '#e9eef6' : '#a3b1c6';
      ink.fillText(text, left, y);
    };
    must.forEach(name);
    if (path) { this.last = named; return; }
    const most = picked >= 0 ? 34 : lit ? 30 : grouped && view.scale < 0.35 ? 0 : Math.min(14 + 40 * view.scale, 80);
    const candidates = alone ? order.filter(i => goals[i] > 0) : picked >= 0 ? near : lit ? order.filter(i => goals[i] > 1 && (model.kindOf[i] === 'article' || view.scale > 0.3)) : order;
    const wanted = candidates.length > 400 && picked >= 0 ? candidates.slice(0, 400) : candidates;
    for (const i of this.last) { if (boxes.length - topics >= most) break; if (alone || picked < 0 || near.includes(i)) if (!lit || goals[i] > 1) name(i); }
    for (const i of wanted) { if (boxes.length - topics >= most) break; name(i); }
    this.last = named;
  }
}
