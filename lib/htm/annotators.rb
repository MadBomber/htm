# frozen_string_literal: true

require_relative 'errors'
require_relative 'annotators/pub_tator'

class HTM
  # Services that already know the entities of a published document
  #
  # An annotator is asked only when an active domain profile names it. It has
  #
  # - document_id(frontmatter): what the service calls the document, as a
  #   String; nil when the frontmatter does not say
  # - fetch(document_id): an Array of Hashes with String keys "text" (as
  #   written), "type" (the service's own), "name" and "identifiers" (an
  #   authority's name => the identifier); [] for a document the service does
  #   not know. It raises HTM::EntityError or HTM::CircuitBreakerOpenError
  #   when the service cannot be asked.
  # - types: the service's types => entity types
  module Annotators
    @registered = { 'pubtator' => PubTator }

    class << self
      # @param name [String, Symbol] what profiles call it
      # @param annotator [Object] see above
      # @return [void]
      def register(name, annotator) = @registered[name.to_s] = annotator

      # @param name [String, Symbol]
      # @return [Object]
      # @raise [HTM::DomainError] for a name nothing is registered as
      def fetch(name)
        @registered.fetch(name.to_s) do
          raise HTM::DomainError, "Unknown annotator #{name.inspect} (known: #{@registered.keys.join(', ')})"
        end
      end
    end
  end
end
