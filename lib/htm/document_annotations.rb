# frozen_string_literal: true

require_relative 'annotators'
require_relative 'entity_service'

class HTM
  # The entities a published file is already annotated with, used in place of
  # an LLM call for each of its chunks
  #
  # The annotator an active domain profile names is asked once per file; the
  # answer is kept on the file source. Without such a profile, and for a node
  # that is not a file's chunk, nothing is read and nothing is asked.
  module DocumentAnnotations
    class << self
      # @return [Boolean] whether a profile names an annotator and entities are extracted at all
      def enabled? = HTM.config.extract_entities && annotators.any?

      # The mentions of a chunk, for HTM::EntityResolver.link_mentions
      #
      # @param node [HTM::Models::Node]
      # @return [Array<Hash>, nil] [] for a chunk with none of its document's
      #   entities; nil when no annotator knows the document: ask the extractor
      def mentions(node)
        source_id = node.source_id
        return unless source_id && enabled?

        found = for_source(HTM::Models::FileSource[source_id])
        located(found, node.content) if found.any?
      end

      # What the first annotator that knows the file says, with the entity
      # types of the profiles. A type that maps to none of them is left out.
      #
      # @param source [HTM::Models::FileSource, nil]
      # @return [Array<Hash>]
      def for_source(source)
        return [] unless source && enabled?

        annotators.lazy.map { typed(stored_or_fetched(source, it.name), it) }.find(&:any?) || []
      end

      private

      # @return [Array<HTM::Domain::AnnotatorSource>]
      def annotators = HTM.config.active_domain.annotators

      # @param source [HTM::Models::FileSource]
      # @param name [String] an annotator
      # @return [Array<Hash>] as the annotator returns them; [] also when it could not be asked
      def stored_or_fetched(source, name)
        annotator = Annotators.fetch(name)
        id        = annotator.document_id(source.frontmatter.to_h) or return []
        stored    = source.annotations.to_h[name]
        return stored['annotations'] if stored && stored['id'] == id

        annotator.fetch(id).tap { source.keep_annotations(name, id, it) }
      rescue HTM::EntityError, HTM::CircuitBreakerOpenError => e
        HTM.logger.warn "DocumentAnnotations: #{name} was not asked about file source #{source.id}, using the extractor: #{e.message}"
        []
      end

      # @param found [Array<Hash>]
      # @param annotator [HTM::Domain::AnnotatorSource]
      # @return [Array<Hash>] with entity types that are configured
      def typed(found, annotator)
        types = Annotators.fetch(annotator.name).types.merge(annotator.types)
        known = HTM.config.entity_types
        found.filter_map do |mention|
          type = types[mention['type']]
          mention.merge('type' => type) if known.include?(type)
        end
      end

      # @param found [Array<Hash>]
      # @param content [String]
      # @return [Array<Hash>] the valid mentions whose text the content has, with offsets and identifiers
      def located(found, content)
        identifiers = found.to_h { [EntityText.normalize_name(it['text']), it['identifiers']] }
        mentions    = found.map { it.merge('canonical_name' => it['name']) }
        EntityService.validate_and_filter(mentions, content:).map { it.merge(identifiers: identifiers.fetch(it[:text], {})) }
      end
    end
  end
end
