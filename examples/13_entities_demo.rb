#!/usr/bin/env ruby
# frozen_string_literal: true

# Entities Demo - who and what memory is about
#
# Turns on named entity extraction, remembers a few memories that write the
# same people and organizations in different ways, then lists the entities
# HTM found, recalls by entity, shows which entities appear together, merges
# two names of one person and prints that person's timeline.
#
# Prerequisites:
# 1. Set up examples database: asgard examples setup
# 2. Install dependencies: bundle install
# 3. LM Studio serving the embedding and tag models (ruby examples/00_lms_setup.rb).
#    Entity extraction uses the tag model unless entity.model is set.
#
# Run via:
#   asgard examples entities_demo
#   ruby examples/13_entities_demo.rb [--reset]

require_relative 'examples_helper'

# Helpers for the demo's output and its seeded memories
module EntitiesDemo
  # Metadata that marks this demo's memories, so a rerun replaces them
  MARK = { 'demo' => '13_entities_demo' }.freeze

  # What the demo remembers with extraction on: [content, when it happened]
  MEMORIES = [
    ['Alice Chen joined Globex as head of platform engineering in Berlin.', '2025-03-03'],
    ['Dr. Chen presented the Globex platform roadmap to the board.', '2025-11-12'],
    ['Bob Ruiz moved from Initech to Globex to work with Alice Chen.', '2026-02-10'],
    ['Globex chose PostgreSQL for its search service after a review led by Bob Ruiz.', '2026-04-01']
  ].freeze

  module_function

  # Asks the entity model for the entities of one sentence
  #
  # @return [String, nil] why extraction cannot run; nil when it answered
  def extraction_problem
    HTM.extract_entities('Alice Chen works at Globex.')
    nil
  rescue HTM::Error => e
    e.message
  end

  # Permanently deletes an earlier run's memories, and the entities that are
  # left with no mention, so every run resolves names from the same start
  #
  # @param db [Sequel::Database]
  # @return [Integer] memories deleted
  def start_over(db)
    removed = db[:nodes].where(Sequel.lit("metadata @> ?::jsonb", JSON.generate(MARK))).delete
    db[:entities].exclude(id: db[:node_entities].select(:entity_id)).delete
    removed
  end

  # @param node_id [Integer]
  # @return [String] the node's mentions, one "as written -> entity (type)" per line
  def mentions_of(node_id)
    lines = HTM::Models::NodeEntity.for_node(node_id).order(:start_offset).map do |mention|
      entity = mention.entity.canonical
      format('%<text>-12s -> %<name>s (%<type>s)', text: mention.surface_text.inspect, name: entity.name, type: entity.entity_type)
    end
    lines.empty? ? '(no entities found)' : lines.join("\n")
  end

  # @param summaries [Array<Hash>] entity summaries, as HTM#entities returns them
  # @return [String] one line per entity
  def table(summaries)
    summaries.map do |entity|
      also = entity[:aliases].empty? ? '' : "  also: #{entity[:aliases].join(', ')}"
      format('%<name>-20s %<type>-13s %<count>d mention(s)%<also>s', name: entity[:name], type: entity[:type],
                                                                    count: entity[:mention_count], also:)
    end.join("\n")
  end

  # @param code [String] the call being shown
  # @param lines [Array<String>] what it returned
  # @return [String] the call and its results, indented
  def report(code, lines)
    found = lines.empty? ? ['(nothing)'] : lines.map { "- #{it}" }
    "#{code}\n#{found.join("\n").gsub(/^/, '  ')}\n\n".gsub(/^(?=.)/, '  ')
  end

  # @param history [Hash, nil] one history, as HTM#timeline returns it
  # @return [Array<String>] its states as "date  content"
  def states(history)
    history.to_h.fetch(:entries, []).select { it[:type] == 'state' }
                                    .map { "#{it[:at].strftime('%Y-%m-%d')}  #{it[:content]}" }
  end
end

ExamplesHelper.reset_if_requested!
ExamplesHelper.require_database!

HTM.configure do |config|
  config.entity.enabled = true # off by default: one more LLM call per memory
  # Propositions would add nodes this demo neither marks nor shows
  config.proposition.enabled = false
end
HTM.logger.level = Logger::WARN # keep the background jobs' progress lines out of the output

puts <<~HEADER
  HTM Entities Demo
  =================

  Configuration:
    entity.enabled:    #{HTM.config.extract_entities}
    entity model:      #{HTM.config.entity_provider}/#{HTM.config.entity_model}
    entity.types:      #{HTM.config.entity_types.join(', ')}
    entity.resolution: #{HTM.config.entity_resolution}

HEADER

if (problem = EntitiesDemo.extraction_problem)
  abort <<~ERROR
    Cannot run the demo: entity extraction failed.

      #{problem}

    The demo needs the #{HTM.config.entity_provider} provider to serve #{HTM.config.entity_model}.
    For LM Studio, run: ruby examples/00_lms_setup.rb
  ERROR
end

removed = EntitiesDemo.start_over(HTM.db)
puts "Removed #{removed} memories from an earlier run of this demo.\n\n" if removed.positive?

htm  = HTM.new(robot_name: 'Entities Demo Robot')
mark = EntitiesDemo::MARK

begin
  # ───────────────────────────────────────────────────────────────────────────
  ExamplesHelper.section('1. Remember: extraction finds and resolves the names')

  puts "Storing memories (enrichment runs inline, so this takes a moment)...\n\n"
  EntitiesDemo::MEMORIES.each do |content, date|
    id = htm.remember(content, occurred_at: date, metadata: mark)
    puts <<~STORED
      [#{id}] #{content}
      #{EntitiesDemo.mentions_of(id).gsub(/^/, '       ')}

    STORED
  end

  # ───────────────────────────────────────────────────────────────────────────
  ExamplesHelper.section('2. Link entities yourself: remember(entities:)')

  puts <<~TEXT
    A colleague's note spells a name another way. The caller says who the
    note is about; this works with extraction off, too. With the default
    resolution (exact), "A. Chen" is a new entity: HTM never merges a name
    it is not sure about.

  TEXT
  HTM.configure { |config| config.entity.enabled = false }
  note = htm.remember('A. Chen signed the Initech support contract.',
                      occurred_at: '2026-06-15', metadata: mark,
                      entities: [{ name: 'A. Chen', type: :person }, { name: 'Initech', type: :organization }])
  HTM.configure { |config| config.entity.enabled = true }
  puts <<~STORED
    [#{note}] A. Chen signed the Initech support contract.
    #{EntitiesDemo.mentions_of(note).gsub(/^/, '       ')}
  STORED

  # ───────────────────────────────────────────────────────────────────────────
  ExamplesHelper.section('3. The entities memory knows: htm.entities')

  puts EntitiesDemo.table(htm.entities(limit: 50))

  # ───────────────────────────────────────────────────────────────────────────
  ExamplesHelper.section('4. Recall by entity')

  recall = ->(topic, **options) { htm.recall(topic, strategy: :hybrid, metadata: mark, **options) }
  print EntitiesDemo.report('htm.recall("roadmap", entity: "Alice Chen")', recall.call('roadmap', entity: 'Alice Chen'))
  print EntitiesDemo.report('htm.recall("Globex", entities: ["Alice Chen", "Bob Ruiz"], entity_match: :all)',
                            recall.call('Globex', entities: ['Alice Chen', 'Bob Ruiz'], entity_match: :all))
  print EntitiesDemo.report('htm.recall("engineering", entity_type: :location)   # mentions any location',
                            recall.call('engineering', entity_type: :location))
  print EntitiesDemo.report('htm.recall("roadmap", entity: "Nobody Known")   # an unknown entity matches nothing',
                            recall.call('roadmap', entity: 'Nobody Known'))

  puts <<~TEXT
    Hybrid search also ranks by the entities a query names, with no filter:
    entity_matches counts how many of them each memory mentions.

  TEXT
  rows = recall.call('What did Alice Chen do at Globex', raw: true, limit: 5)
  print EntitiesDemo.report('htm.recall("What did Alice Chen do at Globex", strategy: :hybrid, raw: true)',
                            rows.map { "entity_matches #{it['entity_matches']}  #{it['content']}" })

  # ───────────────────────────────────────────────────────────────────────────
  ExamplesHelper.section('5. Who appears with whom: htm.related_entities')

  related = htm.related_entities('Alice Chen')
  print EntitiesDemo.report('htm.related_entities("Alice Chen")',
                            related.map { "#{it[:name]} (#{it[:type]}), shared memories: #{it[:weight]}" })

  # ───────────────────────────────────────────────────────────────────────────
  ExamplesHelper.section('6. Merge two names of one person: htm.merge_entities')

  waiting = HTM::Robots.status(%w[entity_curator]).fetch('entity_curator')
  before  = htm.entity('Alice Chen')
  merged  = htm.merge_entities('A. Chen', into: 'Alice Chen')
  puts <<~TEXT
    "A. Chen" and "Alice Chen" may be the same person. The entity_curator
    robot team finds such pairs (an initial and a surname contained in a
    full name) and has a robot decide; HTM::Robots.status counts #{waiting}
    pair(s) waiting for it. Here the merge is made by hand:

      htm.merge_entities("A. Chen", into: "Alice Chen")

      before: #{EntitiesDemo.table([before])}
      after:  #{EntitiesDemo.table([merged])}

    Nothing was rewritten: the merge set merged_into_id on "A. Chen", and
    htm.unmerge_entity("A. Chen") undoes it. Both names now find her:

  TEXT
  print EntitiesDemo.report('htm.recall("contract", entity: "Alice Chen")', recall.call('contract', entity: 'Alice Chen'))

  # ───────────────────────────────────────────────────────────────────────────
  ExamplesHelper.section('7. An entity in time: htm.timeline(entity:)')

  print EntitiesDemo.report('htm.timeline(entity: "Dr. Chen")   # any of her names',
                            EntitiesDemo.states(htm.timeline(entity: 'Dr. Chen').first))

  first = htm.first_mention('Globex')
  puts <<~TEXT
    htm.first_mention("Globex")
      entity:   #{first[:entity]&.values_at(:name, :type)&.join(', ')}
      earliest: #{first[:earliest_known]&.strftime('%Y-%m-%d')} (#{first[:matches]} memories mention it)
  TEXT
rescue HTM::NotFoundError, HTM::EntityError => e
  abort <<~ERROR

    The demo stopped: #{e.message}

    It relies on the model finding "Alice Chen", "Bob Ruiz" and "Globex" in
    the memories above. Extraction quality depends on the model; try a larger
    one with HTM_ENTITY__MODEL.
  ERROR
end

puts <<~WRAPUP

  Summary
  -------
  entity.enabled (HTM_ENTITY__ENABLED)  extraction for every new memory; off by default
  remember(entities: [{ name:, type: }]) link entities yourself, extraction on or off
  entities, entity, entity_nodes        what memory knows about whom
  recall(entity:, entities:, entity_match:, entity_type:)
  related_entities                      who is mentioned together
  merge_entities / unmerge_entity       reversible; alias_entity adds a spelling
  timeline(entity:), first_mention      an entity's history
  entity_report, forget_entity          everything held about an entity; soft delete

  See docs/guides/entities.md
WRAPUP
