# frozen_string_literal: true

require_relative "sections"

class HTM
  module Bench
    # What a domain profile did to a loaded collection, read from the database
    #
    # Every figure but the number of calls comes from here, so a collection
    # loaded in another way can be measured as well.
    class DomainFigures
      # Most candidate pairs of duplicates counted
      MAX_PAIRS = 100_000

      # @param sources [Array<HTM::Models::FileSource>]
      def initialize(sources = HTM::Models::FileSource.order(:file_path).all)
        @sources = sources
      end

      # @return [Hash{String => Object}]
      def to_h = { "files" => @sources.size, "tags" => tags, "entities" => entities, "relations" => relations }

      # @return [Hash{String => Object}] how the tags are spread, and those of
      #   each file, with the ones no other file has
      def tags
        usage = HTM::Models::Tag.usage
        nodes = HTM::Models::Node.count
        by_file = tags_by_file
        counts  = by_file.values.flatten.tally
        { "distinct" => usage[:tags], "used_once_share" => usage[:used_once_share], "from_vocabulary" => usage[:from_vocabulary],
          "most_common_share" => share(TagSpread.most_common_nodes, nodes),
          "of_one_file_only" => by_file.transform_values { |names| names.select { counts[it] == 1 } } }
      end

      # @return [Hash{String => Integer}] entities, those with an identifier,
      #   and the pairs the entity curator would look at
      def entities
        canonical = HTM::Models::Entity.canonical
        pairs = HTM::Robots::Teams::EntityCurator.new.pending(MAX_PAIRS)
        { "distinct" => canonical.count, "with_identifier" => HTM::Models::EntityIdentifier.by_entity(canonical.select_map(:id)).size,
          "duplicate_pairs" => pairs.size, "duplicate_pairs_by_identifier" => pairs.count { it[:same_identifier] } }
      end

      # How many propositions could state a relation. Whether one does needs
      # relation extraction (ADR-021), so this is the most there can be.
      #
      # @return [Hash{String => Hash}] "methods" and "other" text => figures
      def relations
        parts = nodes_by_part
        types = types_by_node
        parts.transform_values do |ids|
          named = ids.map { types.fetch(it, []) }
          { "propositions" => ids.size, "two_or_more_entities" => share(named.count { it.size > 1 }, ids.size),
            "a_predicate_allows" => share(named.count { allowed?(it) }, ids.size) }
        end
      end

      # @param types [Array<String>] the entity type of each entity a proposition names
      # @return [Boolean] whether a predicate of the active profiles may hold between two of them
      def allowed?(types)
        types.permutation(2).to_a.uniq.any? do |subject, object|
          HTM::Domain.predicates.any? { it.allows?(subject, object) }
        end
      end

      private

      # @return [Float, nil]
      def share(count, total) = total.zero? ? nil : count.fdiv(total).round(3)

      # @return [Hash{String => Array<String>}] file name => its chunks' tags
      def tags_by_file
        @sources.to_h do |source|
          names = HTM::Models::Tag.join(:node_tags, tag_id: :id).where(node_id: source.nodes_dataset.select(:id),
                                                                       Sequel[:node_tags][:deleted_at] => nil)
          [File.basename(source.file_path), names.distinct.select_order_map(Sequel[:tags][:name])]
        end
      end

      # @return [Hash{String => Array<Integer>}] the propositions derived from each part of the files
      def nodes_by_part
        parts = @sources.flat_map { |source| chunk_parts(source.chunks) }.group_by(&:last)
        %w[methods other].to_h do |part|
          chunks = parts.fetch(part, []).map(&:first)
          [part, HTM::Models::Node.extracted_propositions.from_sources(chunks).select_map(:id)]
        end
      end

      # @param chunks [Array<HTM::Models::Node>]
      # @return [Array(Integer, String)] node id and part
      def chunk_parts(chunks)
        flags = Sections.methods(chunks.map(&:content))
        chunks.map(&:id).zip(flags.map { it ? "methods" : "other" })
      end

      # @return [Hash{Integer => Array<String>}] node id => the type of each entity it names
      def types_by_node
        HTM.db[:node_entities].join(:entities, id: :entity_id).distinct
           .select_map(%i[node_id entity_id entity_type])
           .group_by(&:first).transform_values { |rows| rows.map(&:last) }
      end
    end
  end
end
