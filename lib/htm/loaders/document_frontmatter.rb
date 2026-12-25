# frozen_string_literal: true

require_relative 'frontmatter_people'
require_relative 'frontmatter_entities'
require_relative '../document_annotations'
require_relative '../heading_tags'

class HTM
  module Loaders
    # What a file's frontmatter does besides being kept: people, entities and
    # tags for the file's chunks
    module DocumentFrontmatter
      module_function

      # Store the frontmatter, and what an annotator knows about the document,
      # before the file's chunks: the jobs of a new chunk read both
      #
      # @param source [HTM::Models::FileSource] new or saved
      # @param frontmatter [Hash]
      # @return [HTM::Models::FileSource] saved
      def store(source, frontmatter)
        source.set(frontmatter:)
        source.save_changes
        HTM::DocumentAnnotations.for_source(source)
        source
      end

      # Link what the frontmatter names to the file's chunks
      #
      # @param htm [HTM] the instance the file is loaded through
      # @param source [HTM::Models::FileSource]
      # @return [void]
      def link(htm, source)
        FrontmatterPeople.link(htm, source, source.frontmatter)
        FrontmatterEntities.link(source)
        HTM::HeadingTags.apply_to_file(source)
      end
    end
  end
end
