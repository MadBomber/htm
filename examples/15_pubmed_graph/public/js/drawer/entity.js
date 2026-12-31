import { count, h, mark, plural, typeName } from '../ui.js';
import { select } from '../bus.js';
import { articleList, entityThing, go, lightUp, list, section, typeColor, upper, years } from './parts.js';

export function entity(it) {
  const together = it.goes_with.reduce((sum, group) => sum + group.sentences, 0), most = Math.max(1, ...it.related.map(other => other.weight));
  const ids = it.articles.map(article => article.id);
  return {
    kindNote: typeName(it.type), color: typeColor(it.type),
    before: [it.aliases.length > 0 && h('p.quiet', 'Also written ', it.aliases.join(', '))],
    actions: [h('a.btn.primary', { href: `#/knowledge?entity=${it.id}` }, 'Centre in knowledge graph'), lightUp(ids, it.name), go(`#/graph?entity=${it.id}`, 'Show in graph'),
      go(`#/ask?q=${encodeURIComponent(`What is known about ${it.name}?`)}`, 'Ask about it')],
    parts: [
      section('Articles over the years', null, years(it.years)),
      together > 0 && section('What it is named with', 'in the same sentence',
        h('div.share', { role: 'img', 'aria-label': it.goes_with.map(group => `${typeName(group.type)} ${group.sentences}`).join(', ') },
          it.goes_with.map(group => h('i', { title: `${upper(typeName(group.type))}: ${group.sentences}`, style: { 'flex-grow': group.sentences, background: typeColor(group.type) } }))),
        h('dl.with', it.goes_with.map(group => h('div', h('dt', mark('entity', typeColor(group.type)), upper(typeName(group.type)), h('small.num', count(group.entities))), h('dd.flow', group.top.map(entityThing)))))),
      section('Related entities', 'memories that name both', list(it.related, other =>
        h('div.bar-row', entityThing(other), h('span.track', h('i', { style: { width: `${other.weight / most * 100}%`, background: typeColor(other.type) } })), h('small.num', count(other.weight))), { first: 8, className: 'bars' })),
      section('Propositions that name it', count(it.propositions.length), list(it.propositions, one =>
        h('button.sentence', { type: 'button', onclick: () => select('proposition', one.id) }, one.text), { first: 5, className: 'sentences' })),
      section('Articles', plural(ids.length, 'article'), articleList(it.articles))
    ]
  };
}
