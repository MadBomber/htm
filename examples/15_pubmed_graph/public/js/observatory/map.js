// Every article at the place its embedding gives it.
import { state, focus, select } from '../bus.js';
import { thing } from '../ui.js';
import { ARTICLE, INK, INK2, FIELD, DIM, lighten, open, percent, measure, fit } from './parts.js';

// The glow of a probe
const GLOW = { gradient: 'radial', stops: [{ offset: 0, color: 'rgba(51,140,237,.6)' }, { offset: .35, color: 'rgba(51,140,237,.22)' }, { offset: 1, color: 'rgba(51,140,237,0)' }] };

const middle = values => values.toSorted((a, b) => a - b)[values.length >> 1];

/** The article of a topic that is closest to the middle of all of them. */
function centre(points) {
  const x = middle(points.map(p => p.x)), y = middle(points.map(p => p.y));
  return points.reduce((best, p) => Math.hypot(p.x - x, p.y - y) < Math.hypot(best.x - x, best.y - y) ? p : best);
}

/** Finds a free place near its centre for each label, the largest topics first.
 *  points and labels are in pixels. A label that fits nowhere is left out. */
export function place(labels, points, width, height) {
  const taken = [], high = 17;
  for (const label of labels) {
    const wide = label.wide + 8;
    let best = null;
    for (let ring = 0; ring < 9; ring++) for (let step = 0; step < (ring ? 12 : 1); step++) {
      const turn = step / 12 * 2 * Math.PI, x = label.x + Math.cos(turn) * ring * 17, y = label.y + Math.sin(turn) * ring * 11;
      const box = { left: x - wide / 2, right: x + wide / 2, top: y - high / 2, bottom: y + high / 2 };
      if (box.left < 0 || box.right > width || box.top < 0 || box.bottom > height) continue;
      if (taken.some(o => box.left < o.right && box.right > o.left && box.top < o.bottom && box.bottom > o.top)) continue;
      const covers = points.filter(p => p.x > box.left - 5 && p.x < box.right + 5 && p.y > box.top - 4 && p.y < box.bottom + 4).length;
      const cost = covers * 9 + ring * 4;
      if (!best || cost < best.cost) best = { cost, x, y, box };
    }
    if (best) { taken.push(best.box); label.place = best; }
  }
  return labels.filter(label => label.place);
}

const height = width => Math.round(Math.min(640, Math.max(460, width * .58)));

function rows({ map, topics }, width) {
  const high = height(width), pad = 26;
  // The part of the map that these articles take up, but never less than a third of it
  const span = key => { const all = map.points.map(p => p[key]), low = Math.min(...all), high = Math.max(...all), wide = Math.max(high - low, .34); return [(low + high - wide) / 2, wide]; };
  const [left, wide] = span('x'), [low, tall] = span('y');
  const at = p => ({ px: pad + (p.x - left) / wide * (width - 2 * pad), py: high - pad - (p.y - low) / tall * (high - 2 * pad) });
  const own = new Map(topics.map(t => [t.id, t]));
  const points = map.points.map(p => ({ ...p, ...at(p), articles: [p.article], topicName: own.get(p.topic)?.name }));
  const centres = topics.map(t => ({ topic: t, points: points.filter(p => p.topic === t.id) })).filter(c => c.points.length)
    .map(c => ({ ...c, middle: centre(c.points) }));
  const middles = new Map(centres.map(c => [c.topic.id, c.middle]));
  const labels = place(centres.map(({ topic, middle: m }) => {
    const text = fit(topic.short, width < 600 ? 120 : 230, 12.5, 600);
    return { id: topic.id, text, name: topic.name, articles: topic.articles, x: m.px, y: m.py, wide: measure(text, 12.5, 600) };
  }), points.map(p => ({ x: p.px, y: p.py })), width, high);
  return {
    high, points,
    ties: points.map(p => ({ strength: Math.min(.6, 24 / (1 + Math.hypot(p.px - middles.get(p.topic).px, p.py - middles.get(p.topic).py))),  article: p.article, articles: p.articles, px: p.px, py: p.py, mx: middles.get(p.topic).px, my: middles.get(p.topic).py })),
    labels: labels.map(({ id, text, name, articles, place: { x, y } }) => ({ id, text, name, articles, px: x, py: y }))
  };
}

const spot = (field, range) => ({ field, type: 'quantitative', axis: null, scale: { domain: range, range: undefined, nice: false, zero: false } });

const CHOSEN = 'chosen on the map';

export default {
  name: 'map', index: 'Map of meaning', source: 'meaning',
  title: 'Which articles say similar things?',
  about: 'Each dot is an article, placed by its embedding (768 numbers that stand for its text) and drawn on two axes that mean nothing by themselves: only closeness counts. A thin line joins an article to the middle of its topic, fainter the farther it is.',
  empty: ({ map }) => !map.points.length,
  says: ({ map }) => [
    `Close dots are articles with similar text. For ${percent(map.agree ?? 0)} of them the article closest in meaning, of all in memory, is of the same topic. Topics are made from shared entities and tags as well as from text, so the two need not agree. `,
    `A plane cannot keep everything: ${percent(map.faithful)} of each article’s eight closest are still among its closest eight here.`,
    map.without ? ` ${map.without} have no embedding yet and are missing.` : '',
    matchMedia('(pointer: fine)').matches ? ' Drag over dots to light up those articles in every chart.' : ''
  ],
  spec({ data, width }) {
    const { high, points, ties, labels } = rows(data, width);
    const x = field => spot(field, [0, width]), y = field => spot(field, [high, 0]);
    const brush = matchMedia('(pointer: fine)').matches && [{ name: 'brush', select: { type: 'interval', mark: { fill: ARTICLE, fillOpacity: .12, stroke: ARTICLE, strokeOpacity: .8 } } }];
    const words = props => ({
      data: { name: 'labels' }, mark: { type: 'text', fontSize: 12.5, fontWeight: 600, cursor: 'pointer', ...props },
      encoding: { x: x('px'), y: y('py'), text: { field: 'text' }, opacity: { condition: { test: 'datum.on', value: 1 }, value: .28 }, tooltip: [{ field: 'name', title: 'title' }] }
    });
    return {
      width, height: high, autosize: 'none',
      datasets: { points: lighten(points), ties: lighten(ties), labels: lighten(labels) },
      layer: [
        { data: { name: 'ties' }, mark: { type: 'rule', color: '#84b9f3', strokeWidth: 1 },
          encoding: { x: x('px'), y: y('py'), x2: { field: 'mx' }, y2: { field: 'my' }, opacity: { condition: [{ test: 'datum.chosen', value: .6 }, { test: 'datum.on', field: 'strength', type: 'quantitative', scale: null }], value: .04 } } },
        { data: { name: 'points' }, mark: { type: 'circle', size: width < 600 ? 420 : 900, color: GLOW }, encoding: { x: x('px'), y: y('py'), opacity: { condition: [{ test: 'datum.chosen', value: 1 }, { test: 'datum.on', value: .6 }], value: 0 } } },
        { data: { name: 'points' }, ...(brush ? { params: brush } : {}), mark: { type: 'circle', size: width < 600 ? 46 : 74, color: ARTICLE, stroke: FIELD, strokeWidth: 1.5 },
          encoding: { x: x('px'), y: y('py'), opacity: { condition: { test: 'datum.on', value: 1 }, value: DIM + .06 } } },
        { data: { name: 'points' }, mark: { type: 'circle', size: width < 600 ? 260 : 420, opacity: 0, cursor: 'pointer' },
          encoding: { x: x('px'), y: y('py'), tooltip: [{ field: 'title', title: 'title' }, { field: 'year', title: 'Year' }, { field: 'journal', title: 'Journal' }, { field: 'topicName', title: 'Topic' }] } },
        words({ color: FIELD, stroke: FIELD, strokeWidth: 5, strokeJoin: 'round' }), words({ color: INK })
      ]
    };
  },
  datasets: ({ data, width }) => { const { points, ties, labels } = rows(data, width); return { points, ties, labels }; },
  // The brush is in pixels, as the points are
  drawn({ view, data, width }) {
    const { points } = rows(data, width);
    let wait, brushed = false;
    if (!matchMedia('(pointer: fine)').matches) return;
    view.addSignalListener('brush', (_name, area) => {
      clearTimeout(wait);
      wait = setTimeout(() => {
        const [xs, ys] = [area.px, area.py].map(ends => ends && ends.toSorted((a, b) => a - b));
        if (xs && ys && xs[1] - xs[0] > 3) {
          brushed = true;
          focus(points.filter(p => p.px >= xs[0] && p.px <= xs[1] && p.py >= ys[0] && p.py <= ys[1]).map(p => p.article), CHOSEN);
        } else if (brushed) { brushed = false; if (state.focus?.label === CHOSEN) focus(null); }
      }, 180);
    });
  },
  // What was drawn on the map goes when something else is lit
  relit: view => { if (state.focus?.label !== CHOSEN && view.data('brush_store').length) view.data('brush_store', []); },
  click: datum => datum.article ? select('article', datum.article) : datum.id != null && open('topic', datum.id, datum.articles, datum.name),
  table({ map, topics }) {
    const names = new Map(topics.map(t => [t.id, t]));
    return { head: ['Article', 'Year', 'Topic'], rows: map.points.toSorted((a, b) => a.topic - b.topic || a.year - b.year)
      .map(p => [thing('article', p.article, p.title), p.year, thing('topic', p.topic, names.get(p.topic).short)]) };
  }
};
