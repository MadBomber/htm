import { day, h, mark, plural, thing, typeName, ENTITY_TYPES } from '../ui.js';
import { select } from '../bus.js';
import { entityThing, go, lightUp, list, marked, memoryPart, name, paragraphs, section, typeColor, typesOf, upper } from './parts.js';

const out = (href, text) => h('a', { href, target: '_blank', rel: 'noopener' }, text);

function people(authors) {
  if (authors.length <= 4) return h('p.people', authors.join(', '));
  const line = h('p.people', `${authors.slice(0, 3).join(', ')} and `,
    h('button.link', { type: 'button', onclick: () => { line.textContent = authors.join(', '); } }, `${authors.length - 3} others`));
  return line;
}

const byType = entities => Object.keys(ENTITY_TYPES).concat('other').map(type =>
  [type, entities.filter(entity => (ENTITY_TYPES[entity.type] ? entity.type : 'other') === type)]).filter(([, found]) => found.length);

const tagRow = tag => h('div.tag-row', thing('tag', tag.id, tag.name), h('small.num', tag.articles),
  h('span.path', tag.path.map(upper).join(' › ')));

export function article(it) {
  const types = typesOf(it.entities);
  const mesh = it.tags.filter(tag => tag.mesh), free = it.tags.filter(tag => !tag.mesh);
  return {
    before: [
      people(it.authors),
      h('p.quiet', [it.journal, day(it.date)].filter(Boolean).join(', ')),
      h('p.links', it.pmid && out(`https://pubmed.ncbi.nlm.nih.gov/${it.pmid}/`, `PubMed ${it.pmid}`),
        it.doi && out(`https://doi.org/${encodeURI(it.doi)}`, 'DOI'), it.pmcid && out(`https://pmc.ncbi.nlm.nih.gov/articles/${it.pmcid}/`, 'Full text'))
    ],
    actions: [lightUp([it.id], it.name), it.similar.length > 0 && lightUp([it.id, ...it.similar.map(other => other.id)], `like “${it.name}”`, 'With similar ones'), go(`#/graph?article=${it.id}`, 'Show in graph')],
    parts: [
      section('Abstract', null, h('div.abstract', paragraphs(it.abstract, types))),
      it.topic && section('Topic', plural(it.topic.size, 'article'), thing('topic', it.topic.id, upper(it.topic.name))),
      section('Propositions', it.propositions.length, list(it.propositions, one =>
        h('button.sentence', { type: 'button', onclick: () => select('proposition', one.id) }, marked(one.text, types, false)), { first: 5, className: 'sentences' })),
      section('Entities', it.entities.length, byType(it.entities).map(([type, found]) =>
        h('div.by-type', h('h4', mark('entity', typeColor(type)), upper(typeName(type))), h('div.flow', found.map(entityThing))))),
      section('MeSH headings', mesh.length, list(mesh, tagRow, { first: 8, className: 'tags' })),
      section('Other tags', free.length, list(free, tagRow, { first: 5, className: 'tags' })),
      section('Similar articles', null, list(it.similar, other => [
        thing('article', other.id, other.name),
        h('div.why', other.text != null && h('span.close', { title: 'How close the embeddings of the two texts are, from 0 to 1' }, h('i', { style: { width: `${other.text * 40}px` } }), `text ${other.text.toFixed(2)}`),
          other.shared.length > 0 && h('span', 'both name ', other.shared.map((entity, i) => [i > 0 && ', ', name(entity.id, entity.name, entity.type)])))
      ], { first: 6, className: 'similar' })),
      memoryPart(it.memory, day)
    ]
  };
}
