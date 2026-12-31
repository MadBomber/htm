import { h, plural, thing } from '../ui.js';
import { articleList, entityThing, go, lightUp, list, section, upper, years } from './parts.js';

const percent = (part, whole) => whole ? part / whole * 100 : 0;
// Two bars: how much of the topic has it, and how much of everything else
const compare = (made, most) => one => h('div.compare', made(one),
  h('span.pair', { title: `${one.here} of the ${one.here_of} articles here, ${one.there} of the ${one.there_of} others` },
    h('i.here', { style: { width: `${percent(one.here, one.here_of) / most}%` } }), h('i.there', { style: { width: `${percent(one.there, one.there_of) / most}%` } })),
  h('small.num', `${one.here} of ${one.here_of}`));
// The longest bar fills its place
const most = all => Math.max(.01, ...all.flatMap(one => [one.here / one.here_of, one.there / (one.there_of || 1)]));
const key = h => h('p.key', h('i.here'), 'of the articles here', h('i.there'), 'of all others');

export function topic(it) {
  const ids = it.articles.map(article => article.id), mesh = it.tags.filter(tag => tag.mesh), tags = mesh.length ? mesh : it.tags;
  return {
    name: upper(it.name), kindNote: plural(ids.length, 'article'),
    actions: [lightUp(ids, upper(it.name)), go(`#/graph?topic=${it.id}`, 'Show in graph'), go(`#/ask?q=${encodeURIComponent(`What do the articles about ${it.name} say?`)}`, 'Ask about it')],
    parts: [
      section('What sets it apart', 'entities', it.entities.length > 0 && [key(h), list(it.entities, compare(entityThing, most(it.entities)), { first: 8, className: 'bars' })]),
      section('Typical tags', mesh.length ? 'MeSH' : null, list(tags, compare(tag => h('span', { title: tag.path.map(upper).join(' › ') }, thing('tag', tag.id, upper(tag.name))), most(tags)), { first: 8, className: 'bars' })),
      section('Articles over the years', null, years(it.years)),
      section('Articles', ids.length, articleList(it.articles, 8))
    ]
  };
}
