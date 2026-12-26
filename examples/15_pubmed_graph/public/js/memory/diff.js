// Which words two texts have in common. Pure: no page needed.

/** Words, and what stands between them: 'a-b c' → ['a', '-', 'b', ' ', 'c'] */
export const words = text => text.match(/[\p{L}\p{N}]+(?:['’.][\p{L}\p{N}]+)*|[^\p{L}\p{N}]/gu) || [];
const isWord = token => /[\p{L}\p{N}]/u.test(token);
const same = token => token.toLowerCase();

/** Longest common run of words. Returns two arrays of booleans: is the word shared? */
function common(a, b) {
  const wide = b.length + 1, table = new Uint16Array((a.length + 1) * wide);
  for (let i = a.length - 1; i >= 0; i--) {
    for (let j = b.length - 1; j >= 0; j--) {
      table[i * wide + j] = a[i] === b[j] ? table[(i + 1) * wide + j + 1] + 1 : Math.max(table[(i + 1) * wide + j], table[i * wide + j + 1]);
    }
  }
  const inA = a.map(() => false), inB = b.map(() => false);
  for (let i = 0, j = 0; i < a.length && j < b.length;) {
    if (a[i] === b[j]) { inA[i++] = true; inB[j++] = true; }
    else if (table[(i + 1) * wide + j] >= table[i * wide + j + 1]) i++; else j++;
  }
  return [inA, inB];
}

/** Pieces of a and of b: [{ text, own }], own when the other text lacks these words.
 *  Spaces and signs between two own words belong to them. */
export function wordDiff(a, b) {
  const tokens = [words(a), words(b)];
  const shared = common(...tokens.map(list => list.filter(isWord).map(same)));
  return tokens.map((list, side) => pieces(list, shared[side]));
}

function pieces(list, shared) {
  const made = [];
  let at = 0, between = '';
  const add = (text, own) => {
    const last = made.at(-1);
    if (last && last.own === own) last.text += between + text;
    else { if (between) { if (last && !last.own) last.text += between; else made.push({ text: between, own: false }); } made.push({ text, own }); }
    between = '';
  };
  for (const token of list) if (isWord(token)) add(token, !shared[at++]); else between += token;
  if (between) { const last = made.at(-1); if (last && !last.own) last.text += between; else made.push({ text: between, own: false }); }
  return made.reduce((joined, piece) => {
    const last = joined.at(-1);
    if (last && last.own === piece.own) last.text += piece.text; else joined.push(piece);
    return joined;
  }, []);
}
