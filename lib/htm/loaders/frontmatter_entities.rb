# frozen_string_literal: true

class HTM
  module Loaders
    # The entities a file's frontmatter names under a key that a domain
    # profile maps to an entity type, such as genes: [HMGN1, GATA1]
    #
    # Each is linked to the chunks that name it, or to the file's first chunk
    # when none does. FrontmatterPeople does the same for authors, which no
    # chunk is expected to name.
    module FrontmatterEntities
      class << self
        # The entities a frontmatter names
        #
        # @param frontmatter [Hash, nil]
        # @param max_length [Integer] longer names are dropped
        # @return [Array<Hash>] mentions for HTM::EntityResolver.link_mentions
        def named(frontmatter, max_length: HTM.config.entity_max_name_length)
          rules.flat_map do |rule|
            names = rule.values(frontmatter).filter_map { FrontmatterPeople.name_of(it, max_length) }
            names.uniq.map { { text: it, canonical_name: it, type: rule.entities, confidence: 1.0 } }
          end
        end

        # Link a file's frontmatter entities to its chunks
        #
        # @param source [HTM::Models::FileSource]
        # @return [Integer] mentions linked
        def link(source)
          found = named(source.frontmatter)
          return 0 if found.empty?

          placed(found, source.chunks).sum { |node, mentions| HTM::EntityResolver.link_mentions(node, mentions).size }
        end

        # The frontmatter entities of one chunk
        #
        # @param node [HTM::Models::Node]
        # @return [Array<Hash>]
        def mentions(node)
          source_id = node.source_id
          return [] unless source_id && rules.any?

          source = HTM::Models::FileSource[source_id]
          found  = named(source&.frontmatter)
          return [] if found.empty?

          placed(found, source.chunks).find { |chunk, _| chunk.id == node.id }&.last || []
        end

        private

        # @return [Array<HTM::Domain::FrontmatterRule>]
        def rules
          config = HTM.config
          return [] unless config.extract_entities

          config.active_domain.frontmatter.select { config.entity_types.include?(it.entities) }
        end

        # @param found [Array<Hash>] mentions
        # @param chunks [Array<HTM::Models::Node>]
        # @return [Array(HTM::Models::Node, Array<Hash>)] every chunk with its mentions
        def placed(found, chunks)
          nodes = chunks.map { |chunk| [chunk, found.select { HTM::EntityText.occurrence(chunk.content, it[:text]) }] }
          nodes.first&.last&.concat(found - nodes.flat_map(&:last))
          nodes
        end
      end
    end
  end
end
