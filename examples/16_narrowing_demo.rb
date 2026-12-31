#!/usr/bin/env ruby
# frozen_string_literal: true

# Narrowing Demo - counting and narrowing a search, step by step
#
# Stores three short documents as several memories each, with tags and
# metadata, then does what a search page does: counts the matches, shows how
# they spread over tags, metadata values and years, narrows by one of them,
# pages through the results, and counts documents instead of memories.
#
# Everything here uses the full-text strategy, so no model reads a query.
# The memories go to a namespace of their own, "narrowing-demo".
#
# Prerequisites:
# 1. Set up examples database: asgard examples setup
# 2. Install dependencies: bundle install
# 3. Optional: LM Studio serving the embedding model. Without it the
#    embeddings are missing, which this demo does not need.
#
# Run via:
#   asgard examples narrowing_demo
#   ruby examples/16_narrowing_demo.rb [--reset]

require_relative 'examples_helper'

# Helpers for the demo's output and its seeded memories
module NarrowingDemo
  # The namespace the demo's memories live in, so a rerun replaces only them
  NAMESPACE = 'narrowing-demo'

  # The documents: their metadata, their tags and the parts each is stored as
  DOCUMENTS = [
    { metadata: { 'document_id' => 'doc-1', 'journal' => 'Sleep Notes', 'kind' => 'review' },
      tags: %w[health:sleep], occurred_at: '2024-05-02',
      parts: ['Sleep and memory: deep sleep moves what was learned during the day into long-term memory.',
              'Sleep and memory: a short nap after learning keeps more of it than staying awake.',
              'Sleep and memory: caffeine late in the day shortens deep sleep.'] },
    { metadata: { 'document_id' => 'doc-2', 'journal' => 'Sleep Notes', 'kind' => 'study' },
      tags: %w[health:sleep health:exercise], occurred_at: '2025-03-11',
      parts: ['Exercise and sleep: a morning run lengthens deep sleep the following night.',
              'Exercise and sleep: hard training late in the evening delays falling asleep.'] },
    { metadata: { 'document_id' => 'doc-3', 'journal' => 'Kitchen Review', 'kind' => 'study' },
      tags: %w[health:diet], occurred_at: '2025-09-20',
      parts: ['Diet and memory: a heavy dinner makes sleep lighter and recall worse the next morning.',
              'Diet and memory: regular meals keep attention steady through the afternoon.'] }
  ].freeze

  module_function

  # Permanently deletes an earlier run's memories
  #
  # @param db [Sequel::Database]
  # @return [Integer] memories deleted
  def start_over(db) = db[:nodes].where(namespace: NAMESPACE).delete

  # Stores every part of every document
  #
  # @param htm [HTM]
  # @return [Integer] memories stored
  def store(htm)
    DOCUMENTS.sum do |document|
      document[:parts].each { htm.remember(it, **document.slice(:metadata, :tags, :occurred_at)) }
      document[:parts].size
    end
  end

  # @param code [String] the call being shown
  # @param result [Object] what it returned
  # @return [String] the call and its result, indented
  def report(code, result)
    lines = result.is_a?(Array) ? result.map { "- #{it}" } : [result.to_s]
    lines = ['(nothing)'] if lines.empty?
    "#{code}\n#{lines.join("\n").gsub(/^/, '  ')}\n\n".gsub(/^(?=.)/, '  ')
  end

  # @param counts [Hash] value => count, as a facet gives them
  # @return [Array<String>] one "count  value" per line
  def counts(counts) = counts.map { |value, count| format('%<count>3d  %<value>s', count:, value:) }

  # @param rows [Array<Hash>] raw recall rows
  # @return [Array<String>] each row's id and content
  def rows(rows) = rows.map { "[#{it['id']}] #{it['content']}" }
end

ExamplesHelper.reset_if_requested!
ExamplesHelper.require_database!

HTM.configure do |config|
  config.proposition.enabled = false               # they would add memories of their own to the counts
  config.tag_extractor = ->(_text, _ontology) { [] } # only the tags given here, so the counts are the same every run
end
HTM.logger.level = Logger::ERROR # keep the background jobs' lines out of the output

puts <<~HEADER
  HTM Narrowing Demo
  ==================

HEADER

removed = NarrowingDemo.start_over(HTM.db)
puts "Removed #{removed} memories from an earlier run of this demo.\n\n" if removed.positive?

htm = HTM.new(robot_name: 'Narrowing Demo Robot', namespace: NarrowingDemo::NAMESPACE)
puts "Stored #{NarrowingDemo.store(htm)} memories, the parts of #{NarrowingDemo::DOCUMENTS.size} documents.\n"

text = { strategy: :fulltext } # exact counts, and no model reads the query

# ─────────────────────────────────────────────────────────────────────────────
ExamplesHelper.section('1. How many match: htm.count')

print NarrowingDemo.report('htm.count   # everything in the namespace', htm.count)
print NarrowingDemo.report('htm.count("sleep", strategy: :fulltext)', htm.count('sleep', **text))
print NarrowingDemo.report('htm.count("sleep", strategy: :fulltext, tags: ["health:exercise"])',
                           htm.count('sleep', **text, tags: ['health:exercise']))
print NarrowingDemo.report('htm.count(nil, tags: ["health"])   # no topic: what the filter keeps; a tag covers those below it',
                           htm.count(nil, tags: ['health']))

# ─────────────────────────────────────────────────────────────────────────────
ExamplesHelper.section('2. How the matches spread: htm.facets')

by     = { tags: { under: 'health' }, metadata: %w[journal kind], time: :year }
facets = htm.facets('sleep', **text, by:)
puts <<~TEXT
  htm.facets("sleep", strategy: :fulltext,
             by: { tags: { under: "health" }, metadata: %w[journal kind], time: :year })

    total: #{facets[:total]} (#{facets[:total_is]})

TEXT
print NarrowingDemo.report('tags', NarrowingDemo.counts(facets[:tags]))
facets[:metadata].each { |key, counts| print NarrowingDemo.report("metadata #{key}", NarrowingDemo.counts(counts)) }
print NarrowingDemo.report('time', NarrowingDemo.counts(facets[:time]))

# ─────────────────────────────────────────────────────────────────────────────
ExamplesHelper.section('3. Narrow, and keep the other choices: except:')

puts <<~TEXT
  Someone picks the journal "Sleep Notes". Counted with that filter, the
  journals show only the one chosen. With except: :metadata each key is
  counted as if its own filter were off, so the page can still show what
  choosing another journal would give.

TEXT
chosen = { metadata: { 'journal' => 'Sleep Notes' } }
print NarrowingDemo.report('htm.facets("sleep", metadata: { journal: "Sleep Notes" }, by: { metadata: "journal" })[:metadata]',
                           NarrowingDemo.counts(htm.facets('sleep', **text, **chosen, by: { metadata: 'journal' })[:metadata]['journal']))
print NarrowingDemo.report('... the same with except: :metadata',
                           NarrowingDemo.counts(htm.facets('sleep', **text, **chosen, by: { metadata: 'journal' },
                                                                             except: :metadata)[:metadata]['journal']))
print NarrowingDemo.report('htm.count("sleep", metadata: { journal: ["Sleep Notes", "Kitchen Review"] })   # a list: one of its values',
                           htm.count('sleep', **text, metadata: { 'journal' => ['Sleep Notes', 'Kitchen Review'] }))

# ─────────────────────────────────────────────────────────────────────────────
ExamplesHelper.section('4. Pages that only look: limit:, offset:, observe: false')

before = htm.working_memory.node_count
page = ->(offset) { htm.recall('sleep', **text, limit: 2, offset:, observe: false, raw: true) }
print NarrowingDemo.report('htm.recall("sleep", strategy: :fulltext, limit: 2, offset: 0, observe: false, raw: true)',
                           NarrowingDemo.rows(page.call(0)))
print NarrowingDemo.report('... offset: 2', NarrowingDemo.rows(page.call(2)))
puts <<~TEXT
  observe: false leaves working memory, access counts and the recall log as
  they are: looking at a results page is not remembering.

    working memory before the two pages: #{before} memories; after: #{htm.working_memory.node_count}

TEXT

# ─────────────────────────────────────────────────────────────────────────────
ExamplesHelper.section('5. Documents, not memories: distinct:')

puts <<~TEXT
  Each document is stored as several memories that share a document_id.
  distinct: counts and lists documents: one result per value of that key,
  the best matching memory of each.

TEXT
print NarrowingDemo.report('htm.count("sleep", strategy: :fulltext)', htm.count('sleep', **text))
print NarrowingDemo.report('htm.count("sleep", strategy: :fulltext, distinct: "document_id")',
                           htm.count('sleep', **text, distinct: 'document_id'))
print NarrowingDemo.report('htm.recall("sleep", strategy: :fulltext, distinct: "document_id", observe: false, raw: true)',
                           NarrowingDemo.rows(htm.recall('sleep', **text, distinct: 'document_id', observe: false, raw: true)))
print NarrowingDemo.report('htm.facets("sleep", distinct: "document_id", by: { metadata: "kind" }, ids: true)',
                           htm.facets('sleep', **text, distinct: 'document_id', by: { metadata: 'kind' }, ids: true)
                              .slice(:total, :metadata, :ids))

# ─────────────────────────────────────────────────────────────────────────────
ExamplesHelper.section('6. Filters alone: recall without a topic')

print NarrowingDemo.report('htm.recall(nil, tags: ["health:sleep", "health:exercise"], tag_match: :all, observe: false)   # newest first',
                           htm.recall(nil, tags: ['health:sleep', 'health:exercise'], tag_match: :all, observe: false))

puts <<~WRAPUP

  Summary
  -------
  count(topic, **filters)            how many memories a search matches
  facets(topic, by:, except:, ids:)  how they spread over tags, metadata, entities and time
  recall(tags:, tag_match:)          only memories under these tags
  recall(metadata: { key: [a, b] })  a list means one of its values
  recall(limit:, offset:)            pages; count gives the total
  recall(observe: false)             only look: nothing joins working memory
  distinct: "document_id"            count and list documents stored as several memories
  recall(nil, ...)                   what the filters keep, newest first

  strategy: :fulltext counts exactly and asks no model. :vector and :hybrid
  embed the query, and facets then says whether a total is :exact or :capped.

  The same from the command line: htm count, htm facets, htm recall --tag
  --offset --distinct --no-observe (htm-cli's examples/19_narrowing.sh).
WRAPUP
