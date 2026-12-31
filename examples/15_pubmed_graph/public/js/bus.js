// What the views share.
//
//   selection  the one thing the drawer shows: { kind, id } or null
//   focus      a set of articles all views light up: { ids: Set, label } or null
//
// on(name, handler) returns the function that stops listening. A view keeps
// those and calls them in unmount; ctx.on (see main.js) does so by itself.

const target = new EventTarget();
export const state = { selection: null, focus: null };

export function on(name, handler) {
  const listen = event => handler(event.detail);
  target.addEventListener(name, listen);
  return () => target.removeEventListener(name, listen);
}
export const emit = (name, detail) => target.dispatchEvent(new CustomEvent(name, { detail }));

/** kind: article | proposition | entity | tag | topic. id: the database id (a topic's position). */
export function select(kind, id) {
  state.selection = kind == null ? null : { kind, id: Number(id) };
  emit('selection', state.selection);
}

/** Lights up these articles in every view; focus(null) stops it. */
export function focus(ids, label = '') {
  const set = ids && new Set([...ids].map(Number));
  state.focus = set && set.size ? { ids: set, label } : null;
  emit('focus', state.focus);
}
