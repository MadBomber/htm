// node test/knowledge_layout_test.mjs
import assert from 'node:assert/strict';
import { arrange, rows, placeNames } from '../public/js/knowledge/layout.js';

const frame = { width: 1200, height: 600 };
const nodes = Array.from({ length: 30 }, (_, i) => ({ id: i, community: 0, articles: 30 - i }));
const groups = [nodes.slice(0, 20).map(n => n.id), [20, 21, 22, 23], [24, 25, 26], [27, 28, 29]];
const edges = groups.flatMap(ids => ids.slice(1).map(id => ({ source: ids[0], target: id, weight: 1 })));

const points = arrange(nodes, edges, groups, frame);
assert.equal(points.size, 30);
for (const p of points.values()) assert.ok(p.x >= 0 && p.x <= 1200 && p.y >= 0 && p.y <= 600);
assert.deepEqual([...arrange(nodes, edges, groups, frame)], [...points], 'the same graph lands the same way');

const boxes = rows(groups, { x: 0, y: 0, w: 500, h: 400 });
assert.equal(boxes.length, 4);
for (const [i, { box: a }] of boxes.entries()) for (const { box: b } of boxes.slice(i + 1))
  assert.ok(a.x + a.w <= b.x + 0.01 || b.x + b.w <= a.x + 0.01 || a.y + a.h <= b.y + 0.01 || b.y + b.h <= a.y + 0.01, 'groups do not overlap');

const close = new Map([[1, { x: 100, y: 100 }], [2, { x: 104, y: 100 }], [3, { x: 400, y: 100 }]]);
const three = [{ id: 1, articles: 1 }, { id: 2, articles: 2 }, { id: 3, articles: 3 }];
const spots = placeNames(three, close, () => 5, () => 'a name', frame);
assert.ok(spots.has(3) && spots.has(2));
