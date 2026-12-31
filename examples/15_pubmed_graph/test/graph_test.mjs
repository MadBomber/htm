// The parts of the graph that need no browser. Run by graph_test.rb, or alone:
//   node --test test/graph_test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { buildModel, countAtLeast, measureOf, ramp, reading, caption } from '../public/js/graph/model.js';
import { Layout } from '../public/js/graph/layout.js';
import { neighbourhood, shortestPath, COSTS } from '../public/js/graph/paths.js';
import { brightness, belongings, published, ease, OFF, DIM, PLAIN, WARM, LIT } from '../public/js/graph/lighting.js';
import { hull, inside, fitted, zoomed, between } from '../public/js/graph/geometry.js';
import { fits, outline } from '../public/js/graph/labels.js';
import { finder } from '../public/js/graph/controls.js';
import { months, upTo } from '../public/js/graph/timeline.js';

// 0, 1: propositions of article 5; 2: of article 6; 3: a tag of both; 4: an entity of 5 and 2; 7: a robot
const model = () => buildModel({
  kinds: [['proposition', 3], ['tag', 1], ['entity', 1], ['article', 2], ['robot', 1]],
  ids: [11, 12, 21, 1, 1, 1, 2, 1], labels: ['Fact one', 'Fact two', 'Fact three', 'health:down-syndrome', 'leukemia', 'First', 'Second', 'Reader'],
  types: ['disease'], aliases: [['blood cancer']], dates: ['2020-01-02', '2024-03-01'], membership: [0, 0, 1, -1, 0, 0, 1, -1],
  layers: { derived: [0, 5, 1, 5, 2, 6], mentions: [5, 4, 2, 4], tagged: [5, 3, 6, 3], shared: [], similar: [0, 2, 1, 2], robot: [7, 5, 7, 6] },
  weights: [0.9, 0.7], clusters: [{ name: 'leukemia', articles: 1 }, { name: 'exercise', articles: 1 }]
});
const usable = (m, off = []) => ({ shown: new Uint8Array(m.N).fill(1), layers: Object.values(m.layers).map(({ name, total }) => ({ on: !['robot', ...off].includes(name), count: total })) });
const walk = chain => chain?.map(({ point }) => point);

test('a point knows its article, its lines and its place', () => {
  const m = model();
  assert.deepEqual([...m.owner], [5, 5, 6, -1, -1, 5, 6, -1]);
  assert.deepEqual([m.facts[5], m.facts[6]], [2, 1]);
  assert.equal(m.place.get('entity:1'), 4);
  assert.equal(m.links[5], 4, 'the robot\'s line does not count');
  assert.equal(caption(m, 3), 'down syndrome');
});

test('a line reads from either end', () => {
  const m = model();
  assert.equal(reading(m, 5, 4, 'mentions'), 'mentions');
  assert.equal(reading(m, 4, 5, 'mentions'), 'is mentioned in');
  assert.equal(reading(m, 0, 5, 'derived'), 'comes from');
  assert.equal(reading(m, 5, 0, 'derived'), 'is the source of');
});

test('the threshold counts weights that are at least as high', () => {
  assert.deepEqual([1, 0.9, 0.8, 0].map(least => countAtLeast([0.9, 0.9, 0.8, 0.7], least)), [0, 2, 3, 4]);
});

test('articles are measured by year and by evidence', () => {
  const m = model(), year = measureOf(m, 'year');
  assert.equal(measureOf(m, 'kind'), null);
  assert.deepEqual([year.low, year.high, year.value(5)], [2020, 2024, 2020]);
  assert.equal(measureOf(m, 'evidence').value(5), 2);
  assert.ok(ramp(0)[0] < ramp(1)[0]);
});

test('the shortest chain has the fewest steps, and the telling one goes around hubs', () => {
  const m = model();
  assert.equal(shortestPath(m.beside, usable(m), 5, 6, COSTS.short(m.links)).length, 3);
  assert.deepEqual(walk(shortestPath(m.beside, usable(m, ['tagged', 'similar']), 5, 6)), [5, 4, 2, 6]);
  const crowded = i => i === 3 ? 100 : 1;
  assert.deepEqual(walk(shortestPath(m.beside, usable(m, ['similar']), 5, 6, crowded)), [5, 4, 2, 6]);
  assert.equal(shortestPath(m.beside, usable(m, ['tagged', 'similar', 'mentions']), 5, 6), null);
});

test('a chain does not use hidden points or lines past the threshold', () => {
  const m = model(), use = usable(m, ['tagged']);
  use.shown[4] = 0;
  assert.deepEqual(walk(shortestPath(m.beside, use, 5, 6)), [5, 0, 2, 6]);
  use.layers[4].count = 0;
  assert.equal(shortestPath(m.beside, use, 5, 6), null);
});

test('a neighbourhood grows by steps but not through a hub', () => {
  const m = model(), use = usable(m, ['similar']);
  assert.deepEqual([...neighbourhood(m.beside, use, 4, 1).keys()].sort(), [2, 4, 5]);
  assert.equal(neighbourhood(m.beside, use, 4, 2).get(6), 2);
  assert.ok(!neighbourhood(m.beside, use, 4, 2, 1).has(6));
});

test('lit articles take what belongs to them along', () => {
  const m = model(), lit = belongings(m, new Set([5]));
  assert.deepEqual([lit[5], lit[6]].map(level => +level.toFixed(2)), [LIT, DIM]);
  assert.equal(+lit[0].toFixed(2), WARM);
  assert.ok(lit[4] > PLAIN);
});

test('brightness: hidden is off, a chain is lit, the rest recedes', () => {
  const m = model(), shown = new Uint8Array(m.N).fill(1);
  shown[7] = 0;
  const levels = brightness(m, { shown, path: [5, 4] });
  assert.deepEqual([levels[7], levels[5], +levels[6].toFixed(2)], [OFF, LIT, DIM]);
  const alone = brightness(m, { shown, picked: 4, near: new Set([5]), isolate: new Map([[4, 0], [5, 1]]) });
  assert.deepEqual([alone[4], alone[5], alone[6]], [LIT, PLAIN, OFF]);
});

test('what came out before shows and what has just come out glows', () => {
  const m = model(), levels = published(m, new Set([5, 6]), new Set([6]));
  assert.deepEqual([levels[5], levels[6]], [PLAIN, LIT]);
});

test('easing gets there', () => {
  const values = new Float32Array([0]), goals = new Float32Array([1]);
  let steps = 0;
  while (ease(values, goals, 0.3)) steps++;
  assert.ok(steps < 30 && values[0] === 1);
});

test('months count articles, also in months without any', () => {
  const range = months(new Map([[5, '2020-01-02'], [6, '2020-03-01'], [7, null]]));
  assert.equal(range.bins.length, 3);
  assert.deepEqual([...upTo(range, 1).out], [5]);
  assert.deepEqual([...upTo(range, 2, 1).recent], [6]);
  assert.equal(months(new Map()), null);
});

test('hull, lasso and boxes', () => {
  assert.equal(hull([[0, 0], [4, 0], [4, 4], [0, 4], [2, 2]]).length, 4);
  assert.ok(inside([0, 0, 4, 0, 4, 4, 0, 4], 2, 2));
  assert.ok(!inside([0, 0, 4, 0, 4, 4, 0, 4], 5, 2));
  assert.ok(!fits([10, 5, 50], [[40, 10, 80]]));
  assert.equal(outline([0, 1], new Float32Array(4), new Uint8Array(2)), null, 'nothing of it is shown');
});

test('views fit, zoom around the pointer, and arrive', () => {
  const free = { left: 0, right: 100, top: 0, bottom: 100 }, view = fitted([0, 1], [0, 0, 60, 60], free, { left_out: 0 });
  assert.equal(30 * view.scale + view.x, 50);
  assert.equal(fitted([], [], free), null);
  const near = zoomed({ scale: 1, x: 0, y: 0 }, 10, 10, 2);
  assert.deepEqual([near.scale, 10 * near.scale + near.x], [2, 10]);
  const there = between({ scale: 1, x: 0, y: 0 }, near, 1, 50, 50);
  assert.ok(Math.abs(there.x - near.x) < 1e-9 && there.scale === 2);
});

test('search wants every word, in a label or an alias', () => {
  const m = model(), find = finder(m, [4, 5, 0]);
  assert.deepEqual(find('blood can'), [4]);
  assert.deepEqual(find('x'), []);
});

function layout(change = {}) {
  const m = model();
  return new Layout({
    N: m.N, charge: new Float32Array(m.N).fill(50), home: new Float32Array(m.N).fill(0.02), member: m.member, clusters: 2, articles: [5, 6],
    layers: Object.values(m.layers).map(({ ends, degree, total }) => ({ ends, degree, count: total, on: true, pull: 0.3, rest: 30 })), ...change
  });
}
test('the layout settles with every point at a place of its own, and is the same each time', () => {
  const one = layout(), two = layout();
  while (!one.cold) { one.tick(); two.tick(); }
  assert.ok([...one.x, ...one.y].every(Number.isFinite));
  assert.equal(new Set([...one.x].map((x, i) => `${x.toFixed(1)}:${one.y[i].toFixed(1)}`)).size, 8);
  assert.deepEqual(one.x, two.x);
});

test('a held point stays, and one that is not shown does not move', () => {
  const made = layout();
  made.held = 0;
  made.shown[4] = 0;
  const [x0, x4] = [made.x[0], made.x[4]];
  for (let n = 5; n; n--) made.tick();
  assert.deepEqual([made.x[0], made.x[4]], [x0, x4]);
});

test('the tree has room for points that are all in one place', () => {
  const made = layout();
  made.x.fill(1);
  made.y.fill(1);
  made.tick();
  assert.ok([...made.x].every(Number.isFinite));
});
