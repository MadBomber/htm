# frozen_string_literal: true

class HTM
  module Loaders
    # The people a file's YAML frontmatter names, such as its authors.
    #
    # Chunk text never holds the frontmatter (MarkdownLoader keeps it on the
    # file source), so entity extraction cannot see who wrote a file. While
    # entity extraction is enabled and person is an entity type, the loader
    # links each person named under one of the entity.frontmatter_people
    # keys (default: author, authors) to the file's first chunk, as a
    # mention without offsets. `htm entities rebuild` links them again
    # (GenerateEntitiesJob.rebuild asks .mentions).
    #
    # A value is a name, a list of names, or a list of hashes with a "name".
    module FrontmatterPeople
      PERSON = 'person'

      class << self
        # Whether frontmatter people are linked at all
        #
        # @param config [HTM::Config]
        # @return [Boolean]
        def enabled?(config = HTM.config) = config.extract_entities && config.entity_types.include?(PERSON)

        # The people a frontmatter names, in order, each once
        #
        # @param frontmatter [Hash, nil] string keys, as MarkdownLoader parses it
        # @param config [HTM::Config] where keys and max_length come from
        # @param keys [Array<String>] the frontmatter keys that hold people
        # @param max_length [Integer] longer names are dropped
        # @return [Array<String>] normalized names
        def names(frontmatter, config: HTM.config, keys: config.entity_frontmatter_people,
                  max_length: config.entity_max_name_length)
          values = keys.flat_map { Array(frontmatter.to_h[it.to_s]) }
          values.filter_map { name_of(it, max_length) }.uniq(&:downcase)
        end

        # A frontmatter value as a person's name
        #
        # @param value [String, Hash, Object] a name, or a hash with a "name"
        # @param max_length [Integer]
        # @return [String, nil] nil for a blank, generic or too long name
        def name_of(value, max_length)
          text = value.is_a?(Hash) ? value['name'] || value[:name] : value
          name = HTM::EntityText.normalize_name(text)
          name unless name.empty? || name.length > max_length || HTM::EntityText.generic_reference?(name)
        end

        # Links the frontmatter's people to the first chunk of a file source
        #
        # @param htm [HTM] the instance the file is loaded through
        # @param source [HTM::Models::FileSource]
        # @param frontmatter [Hash, nil]
        # @return [Integer] people linked (0 when disabled or the file has no chunk)
        def link(htm, source, frontmatter)
          return 0 unless enabled?

          node = source.chunks.first or return 0
          people = names(frontmatter)
          people.each { htm.add_entity(node.id, it, type: PERSON) }
          people.size
        end

        # The frontmatter people of a node, as mentions for
        # HTM::EntityResolver.link_mentions: none unless the node is the
        # first chunk of a file source
        #
        # @param node [HTM::Models::Node]
        # @return [Array<Hash>] { text:, canonical_name:, type:, confidence: }
        def mentions(node)
          source = first_chunk_source(node)
          return [] unless source && enabled?

          names(source.frontmatter).map { { text: it, canonical_name: it, type: PERSON, confidence: 1.0 } }
        end

        private

        # @return [HTM::Models::FileSource, nil] the node's file source when
        #   the node is that file's first chunk
        def first_chunk_source(node)
          source_id = node.source_id or return nil
          source = HTM::Models::FileSource[source_id]
          source if source && source.chunks.first&.id == node.id
        end
      end
    end
  end
end
