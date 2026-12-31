// The Graph: every article, proposition, entity and tag as a point, and what
// connects them as lines. js/graph/ has the parts; here they are put together.
import { get } from '../api.js';
import { state, select, focus } from '../bus.js';
import { h, mark, KINDS, typeName, count, plural, shorten, toast, loading } from '../ui.js';
import { buildModel, countAtLeast, measureOf, LAYERS, LAYER_NAMES, LOOKS } from '../graph/model.js';
import { Renderer } from '../graph/renderer.js';
import { Labels } from '../graph/labels.js';
import { brightness, belongings, published, ease, OFF } from '../graph/lighting.js';
import { eachLine, neighbourhood, shortestPath, COSTS } from '../graph/paths.js';
import { fitted, zoomed, between, inside } from '../graph/geometry.js';
import { panel, tools, chainCard, finder } from '../graph/controls.js';
import { timeline, months, monthName, upTo } from '../graph/timeline.js';

export const title = 'Graph';

const HUB = 60;            // a second step does not go through points with more lines than this
const FLIGHT = 650;        // ms of a camera move
const NARROW = 700;
const ROBOT = LAYER_NAMES.indexOf('robot');
const TOLL = layer => ({ similar: 70, shared: 40 })[LAYER_NAMES[layer]] ?? 0; // "reads like" explains little

/** Milliseconds of the last layout step and of the last picture, for measuring. */
export const stats = { step: 0, draw: 0, frames: 0 };
export let shown = null; // the graph on the page

// What a visit leaves behind, so that the next one goes on from there
let kept = null;

export async function mount(root, ctx) {
  const data = await loading(root, get('/api/graph', { keep: true }), () => mount(root, ctx));
  if (ctx.signal.aborted) return;
  if (!data.ids.length) { root.append(h('div.empty', h('h2', 'Nothing to draw yet'), h('p', 'The database has no articles.'))); return; }
  if (kept?.data !== data) kept = { data, model: buildModel(data), settings: null, at: null, heat: 1, view: null };
  shown = new Graph(root, ctx, kept);
}
export function unmount() { shown?.stop(); shown = null; }

const defaults = model => ({
  kinds: Object.fromEntries(Object.keys(model.kinds).map(kind => [kind, kind !== 'robot'])),
  layers: Object.fromEntries(LAYER_NAMES.map(name => [name, { on: name !== 'robot', count: model.layers[name].total }])),
  threshold: 0, thickness: 1, grouped: model.clusters.length > 0, colour: 'kind', running: true, tool: 'select', path: 'telling', open: innerWidth > NARROW
});

class Graph {
  constructor(root, ctx, memory) {
    const { model } = memory;
    Object.assign(this, { root, ctx, memory, model });
    this.settings = memory.settings ??= defaults(model);
    this.still = matchMedia('(prefers-reduced-motion: reduce)').matches;
    this.shown = new Uint8Array(model.N);
    this.at = memory.at?.slice() ?? new Float32Array(model.N * 2);
    this.goal = this.at.slice();
    this.levels = new Float32Array(model.N);
    this.goals = new Float32Array(model.N).fill(1);
    this.view = memory.view ?? { scale: 0.1, x: 0, y: 0 };
    this.all = () => this.fit();
    this.follow = memory.view ? null : this.all; // gives the view that the camera keeps to until someone moves it
    this.picked = this.topic = this.hovered = this.hoveredTopic = this.held = -1;
    this.near = [];
    this.nearLines = [];
    this.steps = 0;       // of the neighbourhood that is drawn alone; 0: everything
    this.path = null;
    this.month = null;
    this.moving = false;  // the points are on their way
    this.pointers = new Map();
    this.build();
    this.startLayout();
    this.listen();
    this.restate();
    this.arrive();
  }

  // ── The page ──
  build() {
    const { model, root, settings, ctx } = this;
    this.canvas = h('canvas.points', { 'aria-hidden': 'true' });
    this.overlay = h('canvas.names', { tabindex: 0, role: 'application', 'aria-label': 'Graph of the articles and what connects them. Arrow keys move it, plus and minus zoom, 0 fits it. Use the search in the controls to reach a point.' });
    this.renderer = new Renderer(this.canvas, model);
    this.labels = new Labels(this.overlay, model);
    const find = finder(model, this.labels.order), act = this.actions();
    this.controls = panel(model, find, settings, act);
    this.tools = tools(settings, act);
    this.tip = h('div.tip', { hidden: true });
    // Without motion the first places take seconds to work out: nothing is drawn until then
    this.wait = h('p.wait', { role: 'status' }, `Finding places for ${count(model.N)} points…`);
    this.chain = h('div.chain-place');
    this.range = months(model.dates);
    this.time = this.range && timeline(this.range, month => this.moment(month), month => this.lightMonths(month));
    root.append(this.canvas, this.overlay, this.tools.el, this.controls.el, this.chain, this.tip, this.wait,
      h('div.zoom', { role: 'group', 'aria-label': 'Zoom' },
        ...[['+', 'Zoom in', () => this.zoom(1.5)], ['−', 'Zoom out', () => this.zoom(1 / 1.5)]].map(([text, label, onclick]) => h('button.btn.icon', { type: 'button', 'aria-label': label, title: label, onclick }, text))),
      this.time?.el);
    this.controls.running(settings.running);
    this.showOpen();
    this.colour();
    this.measure();
    const watch = new ResizeObserver(() => this.resized());
    watch.observe(root);
    ctx.after(() => watch.disconnect());
    // names are measured before the font is there on a first visit
    document.fonts.load('600 13px Archivo').then(() => { this.labels.forget(); this.wake(); });
  }

  actions() {
    const { settings } = this;
    return {
      choose: i => this.choose(i),
      topic: c => this.chooseTopic(c),
      fit: () => this.watch(this.all),
      run: on => this.run(on),
      shake: () => { this.run(true); this.watch(this.all); this.tell('heat', { to: 1 }); },
      group: on => { settings.grouped = on; this.run(true); this.watch(this.all); this.tell('grouped', { on }); },
      kind: (kind, on) => { settings.kinds[kind] = on; this.showKinds(); this.tell('shown', { shown: this.shown }); this.repath(); },
      layer: (name, on) => { settings.layers[name].on = on; this.tellLayer(name); this.repath(); },
      threshold: least => {
        settings.threshold = least;
        const layer = settings.layers.similar;
        layer.count = countAtLeast(this.model.weights, least);
        this.controls.lines('similar', layer.count);
        this.tellLayer('similar');
        this.repath();
      },
      thickness: px => { settings.thickness = px; this.wake(); },
      colour: by => { settings.colour = by; this.colour(); },
      tool: name => this.takeTool(name),
      isolate: steps => { this.steps = steps; this.restate(); this.watchPicked(); },
      open: on => { settings.open = on; this.showOpen(); },
      close: () => this.connect(null),
      mode: mode => { settings.path = mode; this.connect(this.path.from, this.path.to); }
    };
  }

  showOpen() {
    this.controls.el.hidden = !this.settings.open;
    this.tools.open(this.settings.open);
    this.root.classList.toggle('open', this.settings.open);
  }

  colour() {
    const measure = measureOf(this.model, this.settings.colour);
    this.renderer.tint(measure);
    this.controls.legend(this.settings.colour, measure);
    this.wake();
  }

  measure() {
    const { clientWidth: W, clientHeight: H } = this.root, dpr = Math.min(devicePixelRatio || 1, 2);
    if (W === this.W && H === this.H && dpr === this.dpr || !W || !H) return false;
    Object.assign(this, { W, H, dpr });
    this.renderer.resize(W, H, dpr);
    this.labels.resize(W, H, dpr);
    this.wake();
    return true;
  }

  resized() {
    if (!this.measure()) return;
    if (this.follow) this.watch(this.follow); else if (this.picked >= 0 && !this.flight) this.uncover(this.picked);
    this.draw(true); // at once: a resized canvas is empty
  }

  // The part of the stage that nothing lies on
  free() {
    const stage = this.root.getBoundingClientRect(), drawer = document.getElementById('drawer');
    const cover = drawer && !drawer.hidden ? Math.max(0, stage.right - drawer.getBoundingClientRect().left) : 0;
    const wide = this.W > NARROW, right = this.W - (cover < this.W - 200 ? cover : 0) - (this.path && wide ? 350 : 24);
    return { left: this.settings.open && wide ? 306 : 24, right, top: 78, bottom: this.path && !wide ? this.H * 0.48 - 60 : this.H - (this.time ? 104 : 40) };
  }

  // ── The layout, in its worker ──
  startLayout() {
    const { model, memory, settings } = this, { from = 0, size = 0 } = model.kinds.article || {};
    this.showKinds();
    this.worker = new Worker('/js/graph/worker.js', { type: 'module' });
    this.worker.onerror = event => toast(`The layout stopped: ${event.message || 'its script did not load'}`, true);
    this.worker.onmessage = ({ data }) => this.placed(data);
    this.tell('start', {
      N: model.N, member: model.member, clusters: model.clusters.length, grouped: settings.grouped, shown: this.shown,
      charge: Float32Array.from(model.kindOf, kind => LOOKS[kind].charge), home: Float32Array.from(model.kindOf, kind => LOOKS[kind].home),
      articles: Array.from({ length: size }, (_, k) => from + k), wide: Math.min(Math.max(this.W / this.H, 0.6), 1.8),
      layers: LAYER_NAMES.map(name => ({ ends: model.layers[name].ends, degree: model.layers[name].degree, pull: LAYERS[name].pull, rest: LAYERS[name].rest, ...settings.layers[name] })),
      at: memory.at, heat: memory.heat, warm: this.still ? 460 : memory.at ? 0 : 24
    });
    if (!settings.running) this.tell('run', { on: false });
    this.ctx.after(() => this.worker.terminate());
  }
  tell(type, change = {}, transfer = []) { this.worker.postMessage({ type, ...change }, transfer); }
  tellLayer(name) { this.tell('layer', { at: LAYER_NAMES.indexOf(name), ...this.settings.layers[name] }); }

  placed({ places, heat, cold, ms }) {
    stats.step = ms;
    const first = !this.arrived;
    this.goal.set(places);
    if (this.held >= 0) this.goal.set([this.at[this.held * 2], this.at[this.held * 2 + 1]], this.held * 2);
    this.tell('free', { places }, [places.buffer]);
    this.memory.heat = heat;
    this.moving = true;
    if (first) {
      this.arrived = true;
      this.wait.remove();
      if (!this.memory.at) this.at.set(this.goal);
      if (this.follow) this.view = this.follow() ?? this.view;
      this.root.classList.add('ready');
      this.whenPlaced?.();
    }
    if (cold) this.settled = true;
    this.wake();
  }

  run(on) { this.settings.running = on; this.controls.running(on); this.tell('run', { on }); }

  // ── What is shown and lit ──
  showKinds() { this.model.kindOf.forEach((kind, i) => { this.shown[i] = this.settings.kinds[kind] ? 1 : 0; }); }

  usable(robots = false) {
    return { shown: this.shown, layers: LAYER_NAMES.map((name, l) => ({ ...this.settings.layers[name], on: this.settings.layers[name].on && (robots || l !== ROBOT) })) };
  }

  linesOf(i) {
    const found = [];
    if (i >= 0 && this.shown[i]) eachLine(this.model.beside, this.usable(this.model.kindOf[i] === 'robot'), i, (other, layer) => found.push([i, other, LAYER_NAMES[layer]]));
    return found;
  }

  isolated() { return neighbourhood(this.model.beside, this.usable(), this.picked, this.steps, HUB); }

  /** Positions of the lit articles, or null. */
  focused() {
    return state.focus && new Set([...state.focus.ids].map(id => this.model.place.get(`article:${id}`)).filter(i => i !== undefined));
  }

  lighting() {
    const focused = this.focused();
    if (this.month == null) return focused && belongings(this.model, focused);
    const { out, recent } = upTo(this.range, this.month), those = set => focused ? new Set([...set].filter(i => focused.has(i))) : set;
    return published(this.model, those(out), those(recent));
  }

  // Whether only the neighbourhood of the picked point is drawn
  get alone() { return this.steps > 0 && this.picked >= 0 && !this.path; }

  // Works out what is bright after anything about it changed
  restate() {
    const { model, picked, path } = this;
    this.nearLines = this.linesOf(picked);
    const near = new Set(this.nearLines.map(([, other]) => other));
    this.near = [...near].sort((a, b) => model.links[b] - model.links[a]);
    this.lit = this.lighting();
    this.chainPoints = path?.chain?.map(({ point }) => point) ?? (path ? [path.from, path.to] : null);
    brightness(model, {
      shown: this.shown, lit: this.lit, path: this.chainPoints, picked, near, topic: this.topic,
      isolate: this.alone ? this.isolated() : null
    }, this.goals);
    this.trace();
    this.tools.isolate(this.steps, picked >= 0);
    this.controls.topic(this.topic);
    if (this.still) this.levels.set(this.goals);
    this.wake();
  }

  trace() {
    const { path, hovered, picked } = this;
    const lines = path ? (path.chain || []).slice(1).map(({ point, layer }, k) => [path.chain[k].point, point, layer]) : this.nearLines.slice();
    if (hovered >= 0 && hovered !== picked && !path) lines.push(...this.linesOf(hovered));
    this.renderer.trace(lines);
    this.traceStrength = path ? 1.3 : lines.length > 400 ? 0.12 : lines.length > 80 ? 0.32 : 0.6;
  }

  // ── Choosing ──
  /** A point someone chose here. The drawer shows it; it knows no robots. */
  choose(i, from = 'panel') {
    const kind = i >= 0 && this.model.kindOf[i];
    if (from === 'panel' && this.settings.tool === 'path') { this.mark(i); this.clearWay(); return; }
    this.fromHere = from === 'canvas';
    if (i < 0) { if (state.selection) select(null); else this.pick(-1); }
    else if (kind === 'robot') { if (state.selection) select(null); this.pick(i); }
    else select(kind, this.model.ids[i]);
    this.fromHere = false;
    if (from === 'panel') this.clearWay();
  }
  // On a small screen the panel covers what was chosen in it
  clearWay() { if (this.W <= NARROW) { this.settings.open = false; this.showOpen(); } }

  chooseTopic(c) {
    if (c === this.topic) { focus(null); select(null); return; }
    const { name, points } = this.model.clusters[c];
    select('topic', c);
    focus(points.filter(i => this.model.kindOf[i] === 'article').map(i => this.model.ids[i]), name);
  }

  pick(i, topic = -1) {
    if (i < 0) this.steps = 0;
    this.picked = i;
    this.topic = topic;
    this.restate();
  }

  selected(now) {
    const i = now && now.kind !== 'topic' ? this.model.place.get(`${now.kind}:${now.id}`) ?? -1 : -1;
    if (i >= 0) this.uncoverKind(this.model.kindOf[i]);
    this.pick(i, now?.kind === 'topic' && this.model.clusters[now.id] ? now.id : -1);
    if (this.topic >= 0) {
      const own = this.model.clusters[this.topic].points.filter(p => this.model.owner[p] >= 0);
      this.watch(() => this.fit(own));
    } else if (i >= 0 && (this.steps || !this.fromHere)) this.watchPicked();
    else if (i >= 0) this.uncover(i);
  }

  // Everything drawn when only the neighbours are, and otherwise the point itself
  watchPicked() {
    const { picked, view: { scale } } = this;
    this.watch(this.steps ? this.all : () => this.centred(picked, Math.max(scale, 0.9)));
  }

  // Something of a kind that is switched off was asked for by name
  uncoverKind(kind) {
    if (this.settings.kinds[kind]) return;
    this.settings.kinds[kind] = true;
    this.controls.kind(kind);
    this.showKinds();
    this.tell('shown', { shown: this.shown });
  }

  refocused() {
    this.restate();
    const lit = this.focused();
    if (this.picked >= 0) return;
    if (lit?.size) this.watch(() => this.fit([...lit])); else if (this.follow) this.watch(this.all); // back out, unless someone moved since
  }

  // The address, or what is chosen already, decides where to look first
  arrive() {
    const { params } = this.ctx, look = () => {
      const kind = ['topic', 'article', 'proposition', 'entity', 'tag'].find(name => params.has(name));
      const id = kind && Number(params.get(kind));
      if (kind === 'topic' && this.model.clusters[id]) { if (this.topic !== id) this.chooseTopic(id); }
      else if (kind && this.model.place.has(`${kind}:${id}`)) select(kind, id);
      else if (kind) toast(`There is no ${kind} ${params.get(kind)} in the graph.`, true);
      else if (state.selection) this.selected(state.selection);
      else if (state.focus) this.refocused();
      else if (params.has('focus')) toast('Nothing is lit. Choose a topic, or draw a lasso around some articles.');
    };
    if (this.arrived) look(); else this.whenPlaced = look;
  }

  // The years are played for the whole graph, so it is in the picture when they begin
  moment(month) {
    const begins = this.month == null && month != null;
    this.month = month;
    if (!this.near) return; // the slider says where it stands while the page is built
    this.restate();
    if (begins && this.picked < 0) this.watch(this.all);
  }

  lightMonths(month) {
    const { out } = upTo(this.range, month), end = this.range.first + month;
    this.time.off();
    focus([...out].map(i => this.model.ids[i]), `published up to ${monthName(end)}`);
  }

  // ── From one point to another ──
  /** connect(null) puts the chain away. */
  connect(from, to) {
    if (from == null || from < 0 || to == null) this.path = null;
    else {
      const mode = this.settings.path;
      const chain = shortestPath(this.model.beside, this.usable(), from, to, COSTS[mode](this.model.links), mode === 'telling' ? TOLL : undefined)
        ?.map(({ point, layer }) => ({ point, layer: LAYER_NAMES[layer] ?? null })) ?? null;
      this.path = { from, to, mode, chain };
    }
    const act = this.actions();
    this.chain.replaceChildren(...(this.path ? [chainCard(this.model, this.path, act)] : []));
    this.start = -1;
    this.takeTool(this.settings.tool);
    this.restate();
    if (this.path) { const on = this.chainPoints; this.watch(() => this.fit(on)); }
  }
  repath() { if (this.path) this.connect(this.path.from, this.path.to); else this.restate(); }

  // The first and then the second end of a chain
  mark(i) {
    if (i < 0) return;
    const from = this.start >= 0 ? this.start : this.settings.tool === 'path' ? -1 : this.picked;
    if (from >= 0 && from !== i) { this.connect(from, i); return; }
    this.start = i;
    this.tools.hint(`From “${shorten(this.model.labels[i], 40)}” to … choose the second point`);
    this.wake();
  }

  takeTool(name) {
    this.settings.tool = name;
    this.tools.tool(name);
    this.start = -1;
    this.tools.hint({ select: '', lasso: 'Draw around the articles to light up', path: this.path ? '' : 'Choose two points, here or by name' }[name]);
    this.overlay.dataset.tool = name;
  }

  // ── The camera ──
  fit(points = this.labels.order) {
    const seen = points.filter(i => this.goals[i] !== OFF);
    return fitted(seen, this.goal, this.free(), seen.length < 200 ? { left_out: 0, most: 1.6 } : { left_out: this.alone ? 0.04 : 0.01 });
  }
  centred(i, scale) {
    const { left, right, top, bottom } = this.free();
    return { scale, x: (left + right) / 2 - this.goal[i * 2] * scale, y: (top + bottom) / 2 - this.goal[i * 2 + 1] * scale };
  }
  // Moves the picture just so far that nothing lies on the point
  uncover(i) {
    this.measure();
    const { left, right, top, bottom } = this.free(), { scale, x, y } = this.view;
    const px = this.at[i * 2] * scale + x, py = this.at[i * 2 + 1] * scale + y;
    const dx = Math.max(left + 20 - px, 0) + Math.min(right - 60 - px, 0), dy = Math.max(top - py, 0) + Math.min(bottom - 20 - py, 0);
    if (dx || dy) { this.follow = null; this.fly({ scale, x: x + dx, y: y + dy }); }
  }
  /** Moves to a view, and stays with it while the points still move. */
  watch(follow) { this.follow = follow; this.fly(follow()); }
  fly(to) {
    if (!to) return;
    this.measure();
    if (this.still) { this.view = to; this.flight = null; } else this.flight = { from: this.view, to, since: performance.now() };
    this.wake();
  }
  zoom(factor) {
    const { left, right, top, bottom } = this.free();
    this.follow = null;
    this.fly(zoomed(this.flight?.to ?? this.view, (left + right) / 2, (top + bottom) / 2, factor));
  }
  look(view) { this.follow = null; this.flight = null; this.view = view; this.wake(); }
  // Points shrink less than distances do, so that they can be seen from far away
  get magnify() { return this.view.scale < 1 ? this.view.scale ** 0.6 : this.view.scale; }

  // ── Pictures ── one is drawn only when something changed
  wake() { if (!this.request && !this.stopped) this.request = requestAnimationFrame(now => this.frame(now)); }

  frame(now) {
    this.request = null;
    if (!this.arrived) return;
    const share = this.still ? 1 : 0.3;
    if (this.moving) this.moving = ease(this.at, this.goal, share);
    const dimming = ease(this.levels, this.goals, this.still ? 1 : 0.16);
    const flying = this.advance(now);
    const busy = this.moving || dimming || flying || this.pointers.size > 0;
    this.draw(busy);
    if (this.moving || dimming || flying) this.wake();
    else if (busy || this.rough) { clearTimeout(this.sharpen); this.sharpen = setTimeout(() => this.draw(false), 120); }
  }

  advance(now) {
    if (this.flight) {
      const { from, since } = this.flight, to = this.follow?.() ?? this.flight.to, t = Math.min(Math.max((now - since) / FLIGHT, 0), 1), { left, right, top, bottom } = this.free();
      this.view = between(from, to, 1 - (1 - t) ** 3, (left + right) / 2, (top + bottom) / 2);
      if (t >= 1) this.flight = null;
      return t < 1;
    }
    if (this.follow && this.moving && this.arrived) {
      const to = this.follow(), part = this.still ? 1 : 0.12;
      if (to) this.view = Object.fromEntries(Object.keys(to).map(key => [key, this.view[key] + (to[key] - this.view[key]) * part]));
    }
    return false;
  }

  draw(quick) {
    if (this.stopped || !this.arrived) return;
    const from = performance.now(), { at, view, magnify, settings, path, picked } = this, quiet = !!path || picked >= 0;
    this.renderer.draw({
      at, levels: this.levels, view, magnify, quick, thickness: settings.thickness, layers: settings.layers, traceStrength: this.traceStrength,
      quiet: path ? 0.35 : this.alone ? 2 : picked >= 0 ? 0.4 : 1
    });
    this.labels.draw({
      at, goals: this.goals, view, magnify, shown: this.shown, alone: this.alone, grouped: settings.grouped && !this.alone, topic: this.topic, hoveredTopic: this.hoveredTopic,
      quiet, lit: this.lit, picked: Math.max(picked, -1), hovered: this.start >= 0 ? this.start : this.hovered, near: this.near, path: this.chainPoints, free: this.free()
    });
    if (this.loop) this.drawLasso();
    this.rough = quick && this.dpr > 1;
    stats.draw = performance.now() - from;
    stats.frames++;
  }

  drawLasso() {
    const { ink } = this.labels;
    ink.beginPath();
    for (let k = 0; k < this.loop.length; k += 2) ink.lineTo(this.loop[k], this.loop[k + 1]);
    ink.closePath();
    ink.fillStyle = 'rgba(51,140,237,.12)';
    ink.strokeStyle = '#84b9f3';
    ink.lineWidth = 1.5;
    ink.fill();
    ink.stroke();
  }

  // ── The pointer ──
  pointAt(px, py, slack = 4) {
    const { at, view: { scale, x, y }, goals, levels, model: { N, radius }, magnify } = this;
    let best = -1, least = Infinity;
    for (let i = 0; i < N; i++) {
      if (goals[i] === OFF) continue;
      const near = Math.max(radius[i] * magnify, 3) + slack, dx = at[i * 2] * scale + x - px, dy = at[i * 2 + 1] * scale + y - py;
      if (Math.abs(dx) > near || Math.abs(dy) > near) continue;
      const d = Math.hypot(dx, dy) / near + (levels[i] < 0.5 ? 0.5 : 0); // a lit point goes before a dim one
      if (d < 1 + (levels[i] < 0.5 ? 0.5 : 0) && d < least) { best = i; least = d; }
    }
    return best;
  }

  hover(px, py) {
    const i = px == null ? -1 : this.pointAt(px, py), topic = i < 0 && px != null && this.settings.grouped ? this.labels.topicAt(px, py) : -1;
    if (topic !== this.hoveredTopic) { this.hoveredTopic = topic; this.wake(); }
    if (i !== this.hovered) { this.hovered = i; this.trace(); this.wake(); }
    this.overlay.classList.toggle('over', i >= 0 || topic >= 0);
    this.tip.hidden = i < 0 && topic < 0;
    if (this.tip.hidden) return;
    this.tip.replaceChildren(...(i >= 0 ? this.about(i) : this.aboutTopic(topic)));
    this.tip.style.left = `${Math.min(px + 14, this.W - this.tip.offsetWidth - 8)}px`;
    this.tip.style.top = `${py + 16 + this.tip.offsetHeight > this.H ? py - this.tip.offsetHeight - 10 : py + 16}px`;
  }
  about(i) {
    const { model } = this, kind = model.kindOf[i], type = model.types.get(i), date = model.dates.get(i);
    const facts = [KINDS[kind].one, type && typeName(type), date?.slice(0, 7), kind === 'article' && plural(model.facts[i], 'proposition'), `${count(model.beside.start[i + 1] - model.beside.start[i])} lines`];
    return [h('div', shorten(model.labels[i], 220)), h('div.quiet', mark(kind), facts.filter(Boolean).join(', '))];
  }
  aboutTopic(c) { const { name, articles } = this.model.clusters[c]; return [h('div', name), h('div.quiet', mark('topic'), `Topic of ${plural(articles, 'article')}`)]; }

  place(event) { const box = this.overlay.getBoundingClientRect(); return [event.clientX - box.left, event.clientY - box.top]; }

  listen() {
    const { overlay, ctx } = this;
    const on = (type, handler, options) => overlay.addEventListener(type, handler, { signal: ctx.signal, ...options });
    ctx.on('selection', now => this.selected(now));
    ctx.on('focus', () => this.refocused());
    on('pointerdown', event => this.down(event));
    on('pointermove', event => this.move(event));
    for (const type of ['pointerup', 'pointercancel']) on(type, event => this.up(event));
    on('pointerleave', () => { if (!this.pointers.size) this.hover(); });
    on('wheel', event => {
      event.preventDefault();
      this.look(zoomed(this.view, ...this.place(event), Math.exp(-event.deltaY * (event.ctrlKey ? 0.01 : 0.0015))));
      this.hover();
    }, { passive: false });
    on('dblclick', event => { this.follow = null; this.fly(zoomed(this.view, ...this.place(event), 2)); });
    on('keydown', event => this.key(event));
    this.canvas.addEventListener('webglcontextlost', () => { if (!this.stopped) toast('The graphics card dropped the graph. Open the view again.', true); });
    // before the page's own Escape, which closes the drawer
    addEventListener('keydown', event => {
      if (event.key !== 'Escape' || document.querySelector('dialog[open]')) return;
      if (this.path || this.start >= 0) this.connect(null); else if (this.settings.tool !== 'select') this.takeTool('select'); else return;
      event.stopImmediatePropagation();
    }, { capture: true, signal: ctx.signal });
    this.start = -1;
    this.takeTool(this.settings.tool);
  }

  key(event) {
    if (event.metaKey || event.ctrlKey || event.altKey) return;
    const step = 80, shift = (dx, dy) => this.look({ ...this.view, x: this.view.x + dx, y: this.view.y + dy });
    const keys = {
      ArrowLeft: () => shift(step, 0), ArrowRight: () => shift(-step, 0), ArrowUp: () => shift(0, step), ArrowDown: () => shift(0, -step),
      '+': () => this.zoom(1.4), '=': () => this.zoom(1.4), '-': () => this.zoom(1 / 1.4), 0: () => this.watch(this.all)
    };
    if (!keys[event.key]) return;
    event.preventDefault();
    keys[event.key]();
  }

  down(event) {
    if (event.button) return;
    const [px, py] = this.place(event);
    this.overlay.setPointerCapture(event.pointerId);
    this.pointers.set(event.pointerId, [px, py]);
    if (this.pointers.size === 2) { this.press = null; this.release(); return; } // two fingers: zoom
    const lasso = this.settings.tool === 'lasso' || (event.shiftKey && this.pointAt(px, py) < 0);
    this.press = { px, py, point: this.pointAt(px, py, event.pointerType === 'touch' ? 12 : 4), shift: event.shiftKey, moved: false, lasso };
  }

  move(event) {
    const [px, py] = this.place(event), { press } = this;
    if (this.pointers.size === 2) return this.pinch(event, px, py);
    if (!press) { if (event.pointerType !== 'touch') this.hover(px, py); return undefined; }
    if (!press.moved && Math.hypot(px - press.px, py - press.py) < 4) return undefined;
    if (!press.moved) {
      press.moved = true;
      this.hover();
      this.overlay.classList.add('drag');
      if (press.lasso) this.loop = [press.px, press.py];
    }
    if (press.lasso) this.loop.push(px, py);
    else if (press.point >= 0) this.drag(press.point, px, py);
    else { this.look({ ...this.view, x: this.view.x + px - press.px, y: this.view.y + py - press.py }); press.px = px; press.py = py; }
    this.wake();
    return undefined;
  }

  drag(point, px, py) {
    const { scale, x, y } = this.view, place = [(px - x) / scale, (py - y) / scale];
    this.follow = null;
    this.held = point;
    this.at.set(place, point * 2);
    this.goal.set(place, point * 2);
    this.tell('hold', { point, x: place[0], y: place[1] });
  }

  pinch(event, px, py) {
    const [a, b] = this.pointers.values(), before = Math.hypot(a[0] - b[0], a[1] - b[1]), [mx, my] = [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2];
    this.pointers.set(event.pointerId, [px, py]);
    const [c, d] = this.pointers.values(), [nx, ny] = [(c[0] + d[0]) / 2, (c[1] + d[1]) / 2];
    const view = zoomed(this.view, mx, my, Math.hypot(c[0] - d[0], c[1] - d[1]) / (before || 1));
    this.look({ ...view, x: view.x + nx - mx, y: view.y + ny - my });
  }

  up(event) {
    const { press, loop } = this;
    this.pointers.delete(event.pointerId);
    this.press = null;
    this.release();
    if (!press || event.type !== 'pointerup') return;
    if (loop) this.caught(loop); else if (!press.moved) this.click(press);
  }
  release() {
    if (this.held >= 0) this.tell('hold', { point: -1 });
    this.held = -1;
    this.loop = null;
    this.overlay.classList.remove('drag');
    this.wake();
  }

  click({ point, px, py, shift }) {
    if (shift || this.settings.tool === 'path') { this.mark(point); return; }
    const topic = point < 0 && this.settings.grouped ? this.labels.topicAt(px, py) : -1;
    if (topic >= 0) this.chooseTopic(topic); else this.choose(point, 'canvas');
  }

  // The articles in the loop; without any, those of the other points in it
  caught(loop) {
    const { model, at, view: { scale, x, y } } = this, within = [];
    for (let i = 0; i < model.N; i++) if (this.goals[i] > OFF && inside(loop, at[i * 2] * scale + x, at[i * 2 + 1] * scale + y)) within.push(i);
    const own = within.filter(i => model.kindOf[i] === 'article');
    const articles = own.length ? own : [...new Set(within.map(i => model.owner[i]).filter(i => i >= 0))];
    if (this.settings.tool === 'lasso') this.takeTool('select');
    if (!articles.length) { toast('There are no articles in that loop.'); return; }
    focus(articles.map(i => model.ids[i]), 'drawn around in the graph');
  }

  stop() {
    this.stopped = true;
    cancelAnimationFrame(this.request);
    clearTimeout(this.sharpen);
    this.time?.stop();
    if (this.arrived) Object.assign(this.memory, { at: this.goal, view: this.follow === this.all ? null : this.view });
    this.settings.tool = 'select';
    this.renderer.stop();
  }
}
