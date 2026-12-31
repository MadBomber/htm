// Asking the server. Every call throws an Error with a readable message.

const kept = new Map();

async function answer(response) {
  const body = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(body.error || `The server answered ${response.status}.`);
  return body;
}

const send = (url, method, body, signal) => fetch(url, {
  method, signal, headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body ?? {})
}).catch(error => { throw error.name === 'AbortError' ? error : new Error('The Atlas server does not answer. Is it still running?'); });

/** GET JSON. With {keep: true} the answer is kept until refresh(). */
export function get(url, { keep = false, signal } = {}) {
  if (keep && kept.has(url)) return kept.get(url);
  const asked = fetch(url, { signal })
    .catch(error => { throw error.name === 'AbortError' ? error : new Error('The Atlas server does not answer. Is it still running?'); })
    .then(answer);
  if (keep) { kept.set(url, asked); asked.catch(() => kept.delete(url)); }
  return asked;
}
export const post = (url, body, { signal } = {}) => send(url, 'POST', body, signal).then(answer);
export const refresh = () => kept.clear();

/** POST and read server-sent events: on(name, payload) for each. Resolves at the end.
 *  The server's "failure" event becomes a thrown Error. */
export async function events(url, body, on, { signal } = {}) {
  const response = await send(url, 'POST', body, signal);
  if (!response.ok) return answer(response);
  const reader = response.body.pipeThrough(new TextDecoderStream()).getReader();
  let rest = '';
  for (;;) {
    const { value, done } = await reader.read();
    if (done) return undefined;
    const parts = (rest + value).split('\n\n');
    rest = parts.pop();
    for (const part of parts) {
      const name = part.match(/^event: (.*)$/m)?.[1], data = part.match(/^data: (.*)$/m)?.[1];
      if (!name) continue;
      const payload = data ? JSON.parse(data) : {};
      if (name === 'failure') throw new Error(payload.error);
      on(name, payload);
    }
  }
}
