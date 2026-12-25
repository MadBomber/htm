# frozen_string_literal: true

class HTM
  class Config
    # The task prefix put before a text that is embedded: some models are
    # trained to be told whether they read a stored document or a query
    #
    # embedding.document_prefix and embedding.query_prefix set them; "" is no
    # prefix. A setting left unset (nil) takes the prefix the configured model
    # is known to need, and only when HTM's own generator calls that model: a
    # custom embedding_generator may call any model, whatever embedding.model says.
    module EmbeddingPrefixes
      # Model name pattern => the prefixes its documentation asks for
      MODEL_PREFIXES = {
        /nomic-embed-text/i => { document: 'search_document: ', query: 'search_query: ' }
      }.freeze

      # The prefixes a model is known to need
      #
      # @param model [String, nil] model name, as any provider spells it
      # @return [Hash{Symbol => String}] :document and :query; empty for an unknown model
      def self.for_model(model)
        MODEL_PREFIXES.find { |pattern, _| pattern.match?(model.to_s) }&.last || {}
      end

      # The prefix of a text embedded as +role+
      #
      # @param role [Symbol] :document (text that is stored, or compared with
      #   stored text) or :query (text searched for)
      # @return [String] "" for none
      # @raise [ArgumentError] for another role
      def embedding_prefix(role)
        configured = { document: embedding.document_prefix, query: embedding.query_prefix }
        raise ArgumentError, "embedding role must be :document or :query, got #{role.inspect}" unless configured.key?(role)

        (configured[role] || known_prefixes[role]).to_s
      end

      # @return [Boolean] true when embedding_generator is the one HTM built,
      #   which calls embedding.model, or a wrapper that equals it (one that
      #   only measures its calls, say)
      def bundled_embedding_generator? = embedding_generator == bundled_embedding_generator

      # @return [Proc] HTM's own generator, the same one every time
      def bundled_embedding_generator = @bundled_embedding_generator ||= build_default_embedding_generator

      private

      # @return [Hash{Symbol => String}]
      def known_prefixes = bundled_embedding_generator? ? EmbeddingPrefixes.for_model(embedding_model) : {}
    end
  end
end
