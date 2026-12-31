# The Biomedical Profile

HTM bundles one complete [domain profile](domains.md) beside `general`: `biomedical`, for papers about genes, diseases and drugs. It is also an example of what a profile for another field needs.

```ruby
HTM.configure do |config|
  config.domain.profiles = %w[biomedical general]
  config.entity.enabled  = true
end
```

It has nine entity types (`gene`, `disease`, `chemical`, `variant`, `species`, `cell_type`, `cell_line`, `anatomy`, `biological_process`) and ten predicates, all from the [Biolink Model](https://biolink.github.io/biolink-model/). Predicates are not extracted yet.

## Loading the standards

The profile works without any import, with the model finding tags and entities as usual. It gets better with the files it names, which you download from their publishers ([Published Standards](standards.md)):

```ruby
HTM::DomainImport.run(:mesh, "desc2026.gz", as: :vocabulary, name: "mesh")
HTM::DomainImport.run(:mesh, "desc2026.gz", as: :authority,  name: "mesh")
HTM::DomainImport.run(:tsv,  "hgnc_complete_set.txt", as: :authority, name: "hgnc",
                      id: "hgnc_id", label: "symbol", synonyms: %w[alias_symbol prev_symbol], type: "gene")
HTM::DomainImport.run(:obo,  "go-basic.obo", as: :authority, name: "go",
                      type: "biological_process", namespace: "biological_process")
```

| Import | What it does here |
|--------|-------------------|
| MeSH vocabulary | Tags, with `tag.mode` `controlled` or `mixed`; also the headings under `mesh_major` and `mesh` in a file's frontmatter |
| MeSH authority | One entity per disease, chemical, species, cell or part of the body, whatever it is called |
| HGNC authority | One entity per human gene: `HMG14` is `HMGN1` |
| Gene Ontology authority | One entity per biological process |

## PubTator

The `pubtator` profile makes HTM look papers up in PubTator by the `pmid` or `pmcid` in their frontmatter. **It sends that identifier to NCBI**, so it is a profile of its own that you add on purpose:

```ruby
config.domain.profiles = %w[biomedical pubtator general]
```

A paper PubTator knows then gets no LLM entity call. See [Document Annotations](annotations.md#annotation-services).

## Measuring it on your own files

`bench/bin/domain`, in the HTM repository and not in the gem, loads files under one configuration and prints figures as JSON. Run it once per configuration and compare:

```bash
export HTM_ENV=bench HTM_DATABASE__URL=postgresql://localhost/htm_bench

bench/bin/domain --clear --label before papers/*.md > before.json
bench/bin/domain --clear --label after --profiles biomedical,pubtator,general --tag-mode controlled \
  --import mesh:vocabulary:mesh:desc2026.gz --import mesh:authority:mesh:desc2026.gz \
  --import tsv:authority:hgnc:hgnc_complete_set.txt --import obo:authority:go:go-basic.obo \
  papers/*.md > after.json
```

It only runs against a database named `*_bench` or `*_test`, and `--clear` empties that database's memories (imported vocabularies and authorities stay). `--no-llm` counts the extractor calls without making them, which shows how many calls the headings and PubTator save, but not what a model would have found.

| Figure | Meaning |
|--------|---------|
| `calls` | Calls to each extractor. Divide by `nodes` to compare collections |
| `tags.used_once_share` | Share of tags on only one memory: they group nothing |
| `tags.most_common_share` | Share of memories with the most common tag: it separates nothing |
| `tags.of_one_file_only` | For each file, the tags no other file has. An empty list means the tags do not tell the file apart |
| `entities.with_identifier` | Entities an authority or PubTator identified |
| `entities.duplicate_pairs` | Pairs the [entity curator](robot-teams.md) would look at |
| `relations.*.two_or_more_entities` | Share of propositions that name two or more entities |
| `relations.*.a_predicate_allows` | Share that name two entities between which a predicate may hold. This is the most that relation extraction could find, not what it would find |

Relations are reported for the methods section and for the rest, since laboratory method names reagents and not findings. A chunk that ends inside the methods section counts as methods.

No comparison with a real model on a real collection has been published here yet.
