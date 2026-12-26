# frozen_string_literal: true

require_relative 'tag_vocabulary'
require_relative 'tag_propagation'
require_relative 'enrichment_stamp'

class HTM
  # Tags from the subject headings in a file's frontmatter
  #
  # A domain profile says which frontmatter keys hold headings and of which
  # imported vocabulary. A chunk that gets a tag this way needs no LLM call
  # and is stamped as tagged (HTM::EnrichmentStamp::TAGS).
  # Without such a profile nothing is read.
  module HeadingTags
    # A heading's term, and whether it tags chunks that do not name it
    Heading = Data.define(:term, :every_chunk) do
      # @param text [String] a chunk's text as names are compared, with a space at both ends
      # @return [Boolean]
      def about?(text) = every_chunk || term.names.any? { text.include?(" #{it} ") }
    end

    class << self
      # Tag a file's chunk with the headings that apply to it
      #
      # @param node [HTM::Models::Node]
      # @return [Array<String>] the tags; [] when the frontmatter has none for this chunk
      def apply(node)
        source_id = node.source_id
        return [] unless source_id && rules.any?

        tag(node, headings(HTM::Models::FileSource[source_id]&.frontmatter))
      end

      # Tag every chunk of a file
      #
      # @param source [HTM::Models::FileSource]
      # @return [Integer] chunks tagged
      def apply_to_file(source)
        found = headings(source.frontmatter)
        found.empty? ? 0 : source.chunks.count { tag(it, found).any? }
      end

      # The headings of a frontmatter that are terms of their vocabulary
      #
      # @param frontmatter [Hash, nil]
      # @return [Array<Heading>]
      def headings(frontmatter)
        rules.flat_map do |rule|
          terms = rule.values(frontmatter).filter_map { TagVocabulary.heading(it, rule.tags) }
          terms.map { Heading.new(term: it, every_chunk: rule.every_chunk) }
        end
      end

      private

      # @return [Array<HTM::Domain::FrontmatterRule>]
      def rules = HTM.config.active_domain.frontmatter.select(&:tags)

      # @param node [HTM::Models::Node]
      # @param headings [Array<Heading>]
      # @return [Array<String>]
      def tag(node, headings)
        node_id = node.id
        text  = " #{Domain::Slug.fold(node.content)} "
        terms = headings.select { it.about?(text) }.map(&:term).uniq(&:path)
        paths = terms.map(&:path)
        return paths if paths.empty?

        store(node_id, terms, paths)
        TagPropagation.to_propositions(node_id) if HTM.config.proposition_tag_mode == :inherit
        paths
      end

      # Link the node to the terms' tags and stamp it as tagged
      def store(node_id, terms, names)
        HTM::Models::NodeTag.link_names(node_id:, names:)
        terms.each(&:claim_tag)
        EnrichmentStamp.mark(node_id, EnrichmentStamp::TAGS)
      end
    end
  end
end
