// What there is to draw: the server's columns as typed arrays, and who is
// connected to whom. A point is known by its position in the columns.
import { KINDS, capital } from '../ui.js';

// shape: 0 circle, 1 square, 2 diamond, 3 ring. size, grow: radius of a point
// and how much its lines add. charge: how hard it pushes others away.
// home: pull to the middle; a robot has a line to every memory, so it stays there.
export const LOOKS = {
  article: { shape: 0, size: 6.5, grow: 0.55, charge: 420, home: 0.02 },
  proposition: { shape: 0, size: 2.2, grow: 0, charge: 22, home: 0.02 },
  entity: { shape: 2, size: 3.5, grow: 0.55, charge: 40, home: 0.02 },
  tag: { shape: 1, size: 3, grow: 0.4, charge: 40, home: 0.02 },
  robot: { shape: 3, size: 14, grow: 0, charge: 100, home: 0.6 }
};
// pull: strength of the spring; rest: its length; verb, back: how a line
// reads from its first end and from its second
export const LAYERS = {
  derived: { title: 'Derived from', verb: 'comes from', back: 'is the source of', color: '#8a97ab', alpha: 0.34, pull: 0.7, rest: 24 },
  mentions: { title: 'Mentions', verb: 'mentions', back: 'is mentioned in', color: '#e76624', alpha: 0.17, pull: 0.35, rest: 45 },
  tagged: { title: 'Tagged', verb: 'is tagged', back: 'is the tag of', color: '#00a888', alpha: 0.08, pull: 0.2, rest: 60 },
  shared: { title: 'Same entities', verb: 'names the same entities as', color: '#9887ef', alpha: 0.12, pull: 0.03, rest: 90 },
  similar: { title: 'Similar text', verb: 'reads like', color: '#338ced', alpha: 0.04, pull: 0.03, rest: 60 },
  robot: { title: 'Remembered by', verb: 'remembers', back: 'is remembered by', color: '#e9eef6', alpha: 0.02, pull: 0.001, rest: 200 }
};
export const LAYER_NAMES = Object.keys(LAYERS);

/** @param data what GET /api/graph sent */
export function buildModel(data) {
  const N = data.ids.length;
  const model = {
    N, ids: Int32Array.from(data.ids), labels: data.labels, weights: data.weights,
    member: Int32Array.from(data.membership), clusters: data.clusters.map(cluster => ({ ...cluster, name: capital(cluster.name), points: [] })),
    kinds: {}, kindOf: new Array(N), layers: {}, types: new Map(), aliases: new Map(), dates: new Map()
  };
  let at = 0;
  for (const [kind, size] of data.kinds) {
    model.kinds[kind] = { from: at, size };
    model.kindOf.fill(kind, at, at += size);
  }
  column(model, 'entity', data.types, model.types);
  column(model, 'entity', data.aliases, model.aliases);
  column(model, 'article', data.dates, model.dates);
  model.member.forEach((c, i) => { if (c >= 0) model.clusters[c].points.push(i); });

  for (const name of LAYER_NAMES) {
    const ends = Uint32Array.from(data.layers[name] || []);
    model.layers[name] = { name, ends, degree: degrees(ends, N), total: ends.length / 2 };
  }
  model.links = new Uint32Array(N); // a robot's line says nothing about a memory
  for (const { name, degree } of Object.values(model.layers)) if (name !== 'robot') degree.forEach((d, i) => { model.links[i] += d; });
  model.owner = owners(model);
  model.facts = tally(model);
  model.beside = adjacency(Object.values(model.layers), N);
  model.radius = Float32Array.from(model.kindOf, (kind, i) => LOOKS[kind].size + LOOKS[kind].grow * Math.sqrt(kind === 'article' ? model.facts[i] : model.links[i]));
  model.place = new Map(model.kindOf.map((kind, i) => [`${kind}:${model.ids[i]}`, i]));
  return model;
}

function column(model, kind, values = [], into) {
  const from = model.kinds[kind]?.from ?? 0;
  values.forEach((value, i) => into.set(from + i, value));
}

function degrees(ends, N) {
  const degree = new Uint32Array(N);
  for (const end of ends) degree[end]++;
  return degree;
}

/** The article of each article and proposition; -1 for anything else. */
function owners({ N, kindOf, layers }) {
  const owner = new Int32Array(N).fill(-1), { ends } = layers.derived;
  kindOf.forEach((kind, i) => { if (kind === 'article') owner[i] = i; });
  for (let e = 0; e < ends.length; e += 2) if (owner[ends[e]] < 0 && kindOf[ends[e + 1]] === 'article') owner[ends[e]] = ends[e + 1];
  return owner;
}

/** How many propositions each article has: the amount of its evidence. */
function tally({ N, owner }) {
  const facts = new Uint32Array(N);
  owner.forEach((article, i) => { if (article >= 0 && article !== i) facts[article]++; });
  return facts;
}

/**
 * The lines of point i are at start[i] to start[i + 1] of the other arrays:
 * other (the point at the far end), layer (its position in the list) and
 * line (its position in the layer: a line at or after the layer's count in use is off).
 */
export function adjacency(layers, N) {
  const start = new Uint32Array(N + 1);
  for (const { degree } of layers) degree.forEach((d, i) => { start[i + 1] += d; });
  for (let i = 0; i < N; i++) start[i + 1] += start[i];
  const next = start.slice(0, N), size = start[N];
  const other = new Uint32Array(size), layer = new Uint8Array(size), line = new Uint32Array(size);
  layers.forEach(({ ends }, l) => {
    for (let e = 0; e < ends.length; e += 2) {
      for (const [a, b] of [[ends[e], ends[e + 1]], [ends[e + 1], ends[e]]]) {
        const slot = next[a]++;
        other[slot] = b; layer[slot] = l; line[slot] = e / 2;
      }
    }
  });
  return { start, other, layer, line };
}

/** How many of these numbers, in descending order, are at least this. */
export function countAtLeast(weights, least) {
  let low = 0, high = weights.length;
  while (low < high) { const mid = (low + high) >> 1; if (weights[mid] >= least) low = mid + 1; else high = mid; }
  return low;
}

/** How a line of this layer reads from this end: "mentions" or "is mentioned in". */
export function reading(model, from, to, layer) {
  const { verb, back = verb } = LAYERS[layer], fromMemory = model.owner[from] >= 0;
  const forward = layer === 'derived' ? model.kindOf[from] === 'proposition' : layer === 'robot' ? model.kindOf[from] === 'robot' : fromMemory;
  return forward ? verb : back;
}

export const caption = (model, i) => model.kindOf[i] === 'tag' ? model.labels[i].split(':').pop().replaceAll('-', ' ') : model.labels[i];
export const colorOf = kind => KINDS[kind].color;
export const rgb = hex => [1, 3, 5].map(at => parseInt(hex.slice(at, at + 2), 16) / 255);

// ── Colouring the articles by a number: one hue, from dim to bright ──
export const RAMP = ['#22456f', '#2f6fb5', '#4a9cf0', '#9ccaf9', '#eef6ff'];
/** @param t 0 to 1 */
export function ramp(t) {
  const place = Math.min(Math.max(t, 0), 1) * (RAMP.length - 1), low = Math.min(Math.floor(place), RAMP.length - 2);
  const from = rgb(RAMP[low]), to = rgb(RAMP[low + 1]);
  return from.map((part, k) => part + (to[k] - part) * (place - low));
}
/** What articles are coloured by: value of a point, and the ends of the ramp. Null for "kind". */
export function measureOf(model, by) {
  if (by === 'kind') return null;
  const value = by === 'year' ? i => Number(model.dates.get(i)?.slice(0, 4)) || null : i => model.facts[i];
  const { from = 0, size = 0 } = model.kinds.article || {};
  const all = Array.from({ length: size }, (_, k) => value(from + k)).filter(v => v != null).sort((a, b) => a - b);
  // evidence has a long tail: its brightest tenth is one colour
  const low = all[0] ?? 0, high = by === 'year' ? all.at(-1) ?? 1 : all[Math.floor(all.length * 0.9)] ?? 1;
  return { value, low, high, open: by !== 'year' && high < all.at(-1) };
}
