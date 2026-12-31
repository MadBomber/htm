import { count, h, plural, thing } from '../ui.js';
import { articleList, facts, go, lightUp, list, section, upper, years } from './parts.js';

// A tag below or beside this one, with the levels between them
const branch = tag => h('div.tag-row', h('span', tag.via.length > 0 && h('small.via', `${tag.via.map(upper).join(' › ')} › `), thing('tag', tag.id, upper(tag.name))), h('small.num', count(tag.articles)));

export function tag(it) {
  const ids = it.articles.map(article => article.id), term = it.term;
  return {
    kindNote: it.mesh ? 'MeSH heading' : 'made by HTM',
    actions: [lightUp(ids, it.name), go(`#/graph?tag=${it.id}`, 'Show in graph'), go(`#/search?q=${encodeURIComponent(it.name)}`, 'Search for it')],
    parts: [
      section(it.mesh ? 'Place in the MeSH tree' : 'Place in the tag tree', 'articles here and below', h('ol.tree', it.path.map((level, i) => {
        const here = i === it.path.length - 1;
        return h('li', { style: { '--level': i }, 'aria-current': here && 'true' }, level.id != null && !here ? thing('tag', level.id, upper(level.label)) : h('span.level', upper(level.label)), h('small.num', count(level.articles)));
      }))),
      section('Below it', it.children.length, list(it.children, branch, { first: 8, className: 'tags' })),
      section('Beside it', it.siblings.length, list(it.siblings, branch, { first: 6, className: 'tags' })),
      term && section('In MeSH', null, facts([
        ['Heading', h('a', { href: `https://meshb.nlm.nih.gov/record/ui?ui=${encodeURIComponent(term.code)}`, target: '_blank', rel: 'noopener' }, term.code)],
        ['Also called', term.synonyms.join('; ')]
      ]), term.elsewhere.length > 0 && h('p.quiet.small', term.elsewhere.length === 1 ? 'It is in one more place of the tree:' : `It is in ${term.elsewhere.length} more places of the tree:`),
      h('ul.elsewhere', term.elsewhere.map(path => h('li', path.map(upper).join(' › '))))),
      section('Articles over the years', null, years(it.years)),
      section('Articles', plural(ids.length, 'article'), articleList(it.articles))
    ]
  };
}
