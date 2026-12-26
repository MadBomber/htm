// The answer as text to read: paragraphs and lists, with a chip for each
// memory it cites and a mark on each statement that did not hold up whole.
import { h, mark, plural } from '../ui.js';
import { select } from '../bus.js';

const CITED = /(\[\s*(?:chart\s*)?#?\d+(?:\s*[,;]\s*(?:chart\s*)?#?\d+)*\s*\])/i;
export const STATUS = { asserted: 'asserted: the article says it itself', extracted: 'extracted: one fact taken from the article', inferred: 'inferred: concluded, not read', hypothesis: 'a hypothesis' };
const MARKS = { partly: 'partly supported', corrected: 'corrected', unchecked: 'not checked' };
// The sentence that is the crew's own, not the writer's
const UNKNOWN = 'The memory does not answer this.';

/** Articles get small numbers in the order they are cited; memories of one article share its number.
 *  The server's numbers, which the Markdown has as well, replace those given while the answer was written. */
export function numbering(sources) {
  let numbers = new Map();
  const key = id => sources.get(id)?.article_id ?? id;
  return {
    of: id => numbers.get(key(id)) ?? numbers.set(key(id), numbers.size + 1).get(key(id)),
    known: id => numbers.has(key(id)),
    use(given) { numbers = new Map(Object.entries(given || {}).map(([id, number]) => [key(Number(id)), number])); }
  };
}

/** What the writer has written so far, before the server has taken it apart */
export function draft(text) {
  const blocks = [];
  for (const part of text.split(/\n\s*\n/)) for (const line of part.split('\n').map(l => l.trim()).filter(Boolean)) {
    const item = line.match(/^(?:[-*•]|\d+[.)])\s+(.*)/);
    // A citation that is only half there is not shown yet
    const words = (item ? item[1] : line).replace(/\[[^\]]*$/, '');
    if (item) blocks.push({ type: 'li', claims: [{ text: words }] });
    else if (words) blocks.push({ type: 'p', claims: [{ text: words }] });
  }
  return blocks;
}

/** ctx: { numbers, sources: Map id → card, pop, draft: Boolean, chart: number => void } */
export function answerBody(blocks, ctx) {
  const parts = [];
  for (const block of blocks) {
    const content = block.claims.flatMap((claim, i) => [i ? ' ' : null, statement(claim, ctx)]);
    if (block.type === 'li') {
      if (parts.at(-1)?.tagName !== 'UL') parts.push(h('ul'));
      parts.at(-1).append(h('li', content));
    } else parts.push(h(block.type === 'h' ? 'h2' : 'p', content));
  }
  return parts;
}

function statement(claim, ctx) {
  const flaw = ctx.draft || claim.verdict === 'supported' || claim.text === UNKNOWN ? null : claim.verdict || 'unchecked';
  const el = h(`span.statement${flaw ? `.${flaw}` : ''}`, h('span.said', words(claim, ctx)));
  if (flaw && !ctx.checking) el.append(' ', flawMark(flaw, claim, ctx));
  return el;
}

function flawMark(flaw, claim, ctx) {
  const lines = {
    unchecked: () => [h('p.head', 'Nobody checked this.'), h('p', claim.cites?.length || claim.charts?.length ? 'The skeptic did not get to it, or gave no verdict. Read the source before you rely on it.' : 'It cites nothing it could be held against.')],
    partly: () => [h('p.head', 'The skeptic: its sources say this only in part.'), claim.why && h('p', claim.why)],
    corrected: () => [h('p.head', 'The skeptic put this right, and checked it again.'), claim.why && h('p', claim.why),
      claim.was && claim.was !== UNKNOWN && h('p.was', 'It said: ', h('s', claim.was.replaceAll(new RegExp(CITED, 'gi'), '').replaceAll('**', '')))]
  }[flaw];
  return ctx.pop.attach(h('button.flaw', { type: 'button' }, MARKS[flaw]), () => lines().filter(Boolean), { click: true });
}

/** Text with **bold** and [12] turned into nodes. The chips stay on the line of the word before them. */
function words(claim, ctx) {
  const nodes = [], pieces = claim.text.split(CITED);
  for (let i = 0; i < pieces.length; i += 2) {
    let piece = pieces[i];
    const [, end] = i > 0 && piece.match(/^([.,;:)]*)/) || [];
    if (end) piece = piece.slice(end.length);
    let cites = pieces[i + 1] ? [...pieces[i + 1].matchAll(/(chart\s*)?#?(\d+)/gi)] : [];
    // [12][13] is split in two with nothing between
    while (pieces[i + 2] === '' && pieces[i + 3]) { cites = cites.concat([...pieces[i + 3].matchAll(/(chart\s*)?#?(\d+)/gi)]); i += 2; }
    cites = [...cites.filter(([, chart]) => chart).map(([, , id]) => chartChip(Number(id), ctx)), ...chips(cites.filter(([, chart]) => !chart).map(([, , id]) => Number(id)), claim, ctx)];
    const last = cites.length ? piece.match(/[^\s*]+\s*$/)?.[0] ?? '' : '';
    if (end) nodes.at(-1).append(end);
    nodes.push(...bold(piece.slice(0, piece.length - last.length)));
    if (cites.length) nodes.push(h('span.held', last, cites));
  }
  return nodes;
}

const bold = text => text.split(/\*\*(.+?)\*\*/).map((run, j) => j % 2 ? h('strong', run) : run.replaceAll('**', '')).filter(Boolean);

/** One chip for each article, with what each of its cited memories says about this claim */
function chips(ids, claim, ctx) {
  const known = ids.map(id => ctx.sources.get(id)).filter(Boolean); // a number the crew never found; the server drops it, too
  return [...Map.groupBy(known, source => ctx.numbers.of(source.id)).values()].map(group =>
    citation(group[0], ctx, [...new Set(group.map(source => claim.quotes?.[source.id] || source.sentence))]));
}

/** The chip of one source. Also used in the evidence list. */
export function citation(source, { numbers, pop }, sentences = [source.sentence]) {
  const el = h(`button.cite.${source.kind}`, { type: 'button', 'data-id': source.id, 'aria-label': `Source ${numbers.of(source.id)}`, onclick: () => open(source) }, String(numbers.of(source.id)));
  return pop.attach(el, () => sourceCard(source, sentences));
}

export const open = source => select(source.kind, source.id);

function sourceCard(source, sentences) {
  return [...sentences.map(sentence => h('p.sentence', sentence)), h('p.from', mark('article'), source.title),
    h('p.how', [source.journal, source.year].filter(Boolean).join(', '), h('span', STATUS[source.status]), h('span', `memory ${source.id}`))];
}

function chartChip(number, ctx) {
  return h('button.cite.chart-chip', { type: 'button', onclick: () => ctx.chart(number) }, ctx.many ? `chart ${number}` : 'chart');
}

/** What the checks found, in words and counts: a single number would claim more than anyone knows */
export function tally({ counts }) {
  const sound = counts.supported + counts.corrected;
  const parts = [`${sound} of ${plural(counts.stated, 'statement')} checked against ${counts.stated === 1 ? 'its' : 'their'} sources and supported`];
  if (counts.corrected) parts[0] += ` (${counts.corrected} after a correction)`;
  if (counts.partly) parts.push(`${counts.partly} only in part`);
  if (counts.unchecked) parts.push(`${counts.unchecked} not checked`);
  if (counts.removed) parts.push(`${counts.removed} removed`);
  return parts.join(', ');
}
