// How bright each point is. A line is as bright as the dimmer of its ends, and
// from 1 on both of them glow, so lit things also light the lines between them.
export const OFF = 0, DIM = 0.13, PLAIN = 1, WARM = 1.4, LIT = 2;

/**
 * shown      1 for the points of the kinds that are on
 * lit        brightness from belongings or published, or null when nothing is lit
 * isolate    Map of the only points to draw, or null
 * path       points of the chain, or null
 * picked     the selected point, or -1; near: its neighbours
 * topic      the selected topic, or -1
 */
export function brightness(model, { shown, lit = null, isolate = null, path = null, picked = -1, near = [], topic = -1 }, into = new Float32Array(model.N)) {
  const { N, member } = model;
  const quiet = path || picked >= 0;
  for (let i = 0; i < N; i++) {
    if (!shown[i] || (isolate && !isolate.has(i))) { into[i] = OFF; continue; }
    if (isolate) into[i] = lit ? Math.max(lit[i], 0.5) : PLAIN;
    else if (lit) into[i] = quiet ? Math.min(lit[i], 0.55) : lit[i];
    else if (quiet) into[i] = DIM;
    else into[i] = topic >= 0 && member[i] !== topic ? DIM : PLAIN;
  }
  const raise = (i, to) => { if (into[i] > OFF) into[i] = Math.max(into[i], to); };
  if (path) for (const i of path) raise(i, LIT);
  else if (picked >= 0) for (const i of near) raise(i, PLAIN);
  if (picked >= 0) raise(picked, LIT);
  return into;
}

/** Brightness of everything when only these articles are lit: theirs glows, the rest recedes. */
export function belongings({ N, owner, layers, kinds }, articles) {
  const lit = new Float32Array(N).fill(DIM);
  for (let i = 0; i < N; i++) if (owner[i] >= 0 && articles.has(owner[i])) lit[i] = owner[i] === i ? LIT : WARM;
  for (const { ends } of [layers.mentions, layers.tagged]) {
    for (let e = 0; e < ends.length; e += 2) {
      const [memory, term] = [ends[e], ends[e + 1]];
      if (owner[memory] >= 0 && articles.has(owner[memory])) lit[term] = Math.max(lit[term], WARM - 0.15);
    }
  }
  if (kinds.robot) lit.fill(0.3, kinds.robot.from, kinds.robot.from + kinds.robot.size);
  return lit;
}

/** Brightness at a moment: what is out by then shows, what has just come out glows. */
export function published(model, out, recent) {
  const old = belongings(model, out), fresh = belongings(model, recent);
  return old.map((level, i) => Math.max(Math.min(level, PLAIN), fresh[i]));
}

/** Moves each value towards its goal. True while any is still on its way. */
export function ease(values, goals, share) {
  let moving = false;
  for (let i = 0; i < values.length; i++) {
    const rest = goals[i] - values[i];
    if (!rest) continue;
    if (Math.abs(rest) < 0.01) values[i] = goals[i]; else { values[i] += rest * share; moving = true; }
  }
  return moving;
}
