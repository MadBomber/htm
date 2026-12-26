#!/usr/bin/env ruby
# frozen_string_literal: true

# PubMed Graph Demo - draw everything in htm_pubmed as a force-directed graph
#
# Reads the database that pubmed_rss.rb filled and writes pubmed_graph.html
# next to this file: one page with the data in it, that needs no server and no
# network. It only reads the database, and calls no model.
#
# What becomes a point:
#   articles and their propositions (nodes), entities, tags, robots
# What becomes a line:
#   Derived from   a proposition and its article     (node_links)
#   Mentions       a memory and an entity it names   (node_entities)
#   Tagged         a memory and its tag              (node_tags)
#   Same entities  two memories naming the same ones (node_relationships)
#   Similar text   two memories with close embeddings (node_relationships)
#   Remembered by  a robot and its memories          (robot_nodes)
#
# pubmed_clusters.rb groups the articles by topic; the page draws each group
# together, with an outline and a name.
#
# Deleted rows are left out. Aliases are listed with their entity.
#
# Prerequisites:
#   The htm_pubmed database: ruby examples/14_pubmed_rss/pubmed_rss.rb
#
# Run via:
#   asgard examples pubmed_graph
#   ruby examples/15_pubmed_graph/pubmed_graph.rb
#   open examples/15_pubmed_graph/pubmed_graph.html

if $PROGRAM_NAME == __FILE__
  EXAMPLES_ENV = 'pubmed' # examples_helper uses the database htm_pubmed
  require_relative '../examples_helper' # sets up the bundle, so it goes before json
end

require 'json'
require_relative 'pubmed_clusters'

# Turns the rows of an HTM database into a graph, and the graph into a page
module PubmedGraph
  TEMPLATE    = File.join(__dir__, 'pubmed_graph_template.html')
  OUTPUT      = File.join(__dir__, 'pubmed_graph.html')
  PLACEHOLDER = '__GRAPH_DATA__'

  # Layer of a node_relationships row, by its origin
  RELATIONSHIP_LAYERS = { 'embedding_similarity' => :similar, 'entity_cooccurrence' => :shared }.freeze

  ARTICLE_FIELDS = %w[url doi pmid pmcid journal authors].freeze

  module_function

  # @param db [Sequel::Database]
  # @param namespace [String] the Atlas keeps its own notes in another one
  # @return [Hash{Symbol => Array<Hash>}] the rows a graph is built from
  def rows(db, namespace: HTM::Namespace.home)
    kept  = { deleted_at: nil }
    named = { deleted_at: nil, namespace: }
    {
      memories: db[:nodes].where(named).order(:id).select(:id, :content, :metadata, :occurred_at).all,
      entities: db[:entities].where(named).order(:id).select(:id, :name, :entity_type, :merged_into_id).all,
      aliases: db[:entity_aliases].order(:id).select(:entity_id, :alias).all,
      tags: db[:tags].where(named).order(:id).select(:id, :name, :vocabulary_term_id).all,
      robots: db[:robots].exclude(Sequel.like(:name, 'Atlas%', 'htm-robots:%')).order(:id).select(:id, :name).all,
      links: db[:node_links].order(:id).select(:from_node_id, :to_node_id).all,
      mentions: db[:node_entities].distinct.select(:node_id, :entity_id).order(:node_id, :entity_id).all,
      taggings: db[:node_tags].where(kept).order(:id).select(:node_id, :tag_id).all,
      relationships: db[:node_relationships].order(:id).select(:source_id, :target_id, :origin, :weight).all,
      robot_nodes: db[:robot_nodes].where(kept).order(:id).select(:robot_id, :node_id).all
    }
  end

  # @param rows [Hash{Symbol => Array<Hash>}] see .rows
  # @return [Hash] points: an array of hashes; layers: name => flat array of
  #   point positions, two for each line; weights: of the similar layer's
  #   lines, which are in descending order of weight
  def build(rows)
    merged  = merges(rows[:entities])
    points  = points(rows)
    index   = points.each_with_index.to_h { |point, position| [point[:key], position] }
    related = rows[:relationships].group_by { RELATIONSHIP_LAYERS[it[:origin]] }
    similar = strongest(related[:similar], index)

    {
      points: points.map { { id: it[:key].last, **it.except(:key) } },
      layers: {
        derived: lines(rows[:links].map { [[:memory, it[:from_node_id]], [:memory, it[:to_node_id]]] }, index),
        mentions: lines(rows[:mentions].map { [[:memory, it[:node_id]], [:entity, survivor(it[:entity_id], merged)]] }, index),
        tagged: lines(rows[:taggings].map { [[:memory, it[:node_id]], [:tag, it[:tag_id]]] }, index),
        shared: strongest(related[:shared], index).flat_map(&:first),
        similar: similar.flat_map(&:first),
        robot: lines(rows[:robot_nodes].map { [[:robot, it[:robot_id]], [:memory, it[:node_id]]] }, index)
      },
      weights: similar.map { |_pair, weight| weight.floor(3) } # floor: 0.8996 is not "at least 0.9"
    }
  end

  # The page draws points in this order, so articles are on top of propositions
  #
  # @return [Array<Hash>] key:, kind:, label: and what the kind has besides
  def points(rows)
    articles, propositions = rows[:memories].partition { it[:metadata].to_h['source'] == 'pubmed' }
    aliases = rows[:aliases].group_by { it[:entity_id] }

    [
      *propositions.map { { key: [:memory, it[:id]], kind: 'proposition', label: it[:content] } },
      *rows[:tags].map { { key: [:tag, it[:id]], kind: 'tag', label: it[:name], mesh: !it[:vocabulary_term_id].nil? } },
      *rows[:entities].reject { it[:merged_into_id] }.map { entity_point(it, aliases.fetch(it[:id], [])) },
      *articles.map { article_point(it) },
      *rows[:robots].map { { key: [:robot, it[:id]], kind: 'robot', label: it[:name].to_s } }
    ]
  end

  def article_point(row)
    metadata = row[:metadata].to_h
    {
      key: [:memory, row[:id]], kind: 'article',
      label: metadata['title'] || row[:content].lines.first.to_s.strip,
      text: row[:content].sub(metadata['title'].to_s, '').strip,
      date: row[:occurred_at]&.strftime('%Y-%m-%d'),
      **metadata.slice(*ARTICLE_FIELDS).transform_keys(&:to_sym)
    }
  end

  def entity_point(row, aliases)
    { key: [:entity, row[:id]], kind: 'entity', label: row[:name], type: row[:entity_type], aliases: aliases.map { it[:alias] } }
  end

  # @return [Hash{Integer => Integer}] merged entity's id => the id it went into
  def merges(entities)
    entities.select { it[:merged_into_id] }.to_h { [it[:id], it[:merged_into_id]] }
  end

  # @return [Integer] the entity that +id+ is part of now
  def survivor(id, merged)
    seen = []
    while merged.key?(id) && !seen.include?(id)
      seen << id
      id = merged[id]
    end
    id
  end

  # @param pairs [Array<Array>] two point keys each
  # @param index [Hash] point key => position
  # @return [Array<Integer>] positions, two a line, without repeated lines and
  #   lines to a point that is not there
  def lines(pairs, index)
    pairs.map { |pair| index.values_at(*pair) }.select(&:all?).uniq.flatten
  end

  # A relationship is stored once in each direction; it is one line here
  #
  # @param relationships [Array<Hash>, nil]
  # @return [Array<Array>] [[position, position], weight], strongest first
  def strongest(relationships, index)
    relationships.to_a
                 .group_by { [it[:source_id], it[:target_id]].minmax }
                 .map { |ids, group| [index.values_at(*ids.map { |id| [:memory, id] }), group.map { it[:weight] }.max] }
                 .select { |pair, _weight| pair.all? }
                 .sort_by { |pair, weight| [-weight, pair] }
  end

  # @param graph [Hash] see .build
  # @param template [String] a page with PLACEHOLDER in a JSON script element
  # @return [String] the page. No "<" of the data is left as such, so that a
  #   title cannot end the script element.
  def page(graph, template)
    json = JSON.generate(graph).gsub('<', '\u003c')
    template.sub(PLACEHOLDER) { json }
  end
end

if $PROGRAM_NAME == __FILE__
  ExamplesHelper.require_database!

  rows = PubmedGraph.rows(HTM.db)
  abort 'ERROR: htm_pubmed is empty. Fill it with: ruby examples/14_pubmed_rss/pubmed_rss.rb' if rows[:memories].empty?

  graph = PubmedGraph.build(rows)
  graph.merge!(PubmedClusters.build(graph))
  graph[:database] = HTM.config.actual_database_name
  File.write(PubmedGraph::OUTPUT, PubmedGraph.page(graph, File.read(PubmedGraph::TEMPLATE)))

  puts <<~SUMMARY
    Points: #{graph[:points].map { it[:kind] }.tally.map { |kind, count| "#{count} #{kind}" }.join(', ')}
    Lines:  #{graph[:layers].map { |layer, ends| "#{ends.size / 2} #{layer}" }.join(', ')}
    Topics: #{graph[:clusters].size} clusters of articles
    Wrote #{PubmedGraph::OUTPUT} (#{(File.size(PubmedGraph::OUTPUT) / 1_048_576.0).round(1)} MB)
  SUMMARY
end
