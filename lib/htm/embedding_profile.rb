# frozen_string_literal: true

require_relative 'enrichment_stamp'

class HTM
  # What a stored embedding was made with: the model and the document
  # prefix. Vectors made with another model or prefix are not comparable
  # with the ones made now, so each node records it (the :embedding
  # HTM::EnrichmentStamp, metadata.enrichment.embedding), written whenever
  # HTM::Models::Node stores a new embedding on an existing node.
  #
  # An embedding without the record was stored before HTM kept one, when no
  # prefix was ever sent. It counts as stale only when a prefix is sent now.
  #
  # @example Nodes to embed again
  #   HTM::EmbeddingProfile.stale.count
  #
  module EmbeddingProfile
    # The kind of the HTM::EnrichmentStamp
    STAMP = :embedding

    # The model recorded for a custom embedding_generator, which HTM cannot name
    CUSTOM = 'custom'

    # Embedded nodes .stale? looks at, oldest first
    SAMPLE = 1000

    @warned = Set.new
    @mutex = Mutex.new

    class << self
      # @param config [HTM::Config]
      # @return [Hash{String => String}] "model" and "prefix" of the embeddings made now
      def current(config = HTM.config)
        { 'model' => config.bundled_embedding_generator? ? config.embedding_model.to_s : CUSTOM,
          'prefix' => config.embedding_prefix(:document) }
      end

      # What a query embedding depends on, for cache keys
      #
      # @param config [HTM::Config]
      # @return [Array<String>]
      def query_key(config = HTM.config) = [*current(config).values, config.embedding_prefix(:query)]

      # A query's embedding, made as a query when the service tells queries
      # from stored text (HTM does). The first one also checks that the stored
      # embeddings are comparable with it (.warn_if_stale).
      #
      # @param service [#embed_query, #embed]
      # @param query [String]
      # @return [Object] what the service returned
      def embed_query(service, query)
        return service.embed(query) unless HTM::Config::Validator.implements?(service, :embed_query)

        warn_if_stale
        service.embed_query(query)
      end

      # Records on node +node_id+ that its embedding was made now
      #
      # @param node_id [Integer]
      # @return [Integer] rows updated
      def record(node_id) = HTM::EnrichmentStamp.mark(node_id, STAMP, details: current)

      # @param config [HTM::Config]
      # @return [Sequel::Dataset] active nodes whose embedding was made with
      #   another model or document prefix than the ones used now
      def stale(config = HTM.config)
        profile = current(config)
        HTM::Models::Node.with_embeddings.where(
          Sequel.lit("CASE WHEN jsonb_typeof(#{RECORD}) = 'object' THEN NOT #{RECORD} @> ?::jsonb ELSE ? END",
                     profile.to_json, !profile['prefix'].empty?)
        )
      end

      # Whether stored embeddings need rebuilding, judged by the oldest
      # embedded nodes, the ones a change of model or prefix leaves behind,
      # so that the cost does not grow with the database
      #
      # @param config [HTM::Config]
      # @param sample [Integer] nodes looked at
      # @return [Boolean]
      def stale?(config = HTM.config, sample: SAMPLE)
        oldest = HTM::Models::Node.with_embeddings.order(:id).limit(sample).select(:id)
        !stale(config).where(id: oldest).empty?
      end

      # Logs a warning when .stale?, checked once per process for each model
      # and prefix. It never raises: a search must not fail over it.
      #
      # @param config [HTM::Config]
      # @return [Boolean] true when it warned
      def warn_if_stale(config = HTM.config)
        profile = current(config)
        return false unless first_check?([profile, HTM::Namespace.home]) && stale?(config)

        HTM.logger.warn "Stored embeddings were made with another model or prefix than the one in use " \
                        "(#{profile['model']}, document prefix #{profile['prefix'].inspect}). Vector search compares " \
                        "incompatible vectors until you run: htm db rebuild_embeddings"
        true
      rescue Sequel::Error => e
        HTM.logger.debug "EmbeddingProfile: could not check stored embeddings: #{e.message}"
        false
      end

      # Forgets which profiles were checked, so .warn_if_stale checks again
      #
      # @return [void]
      def reset_warnings! = @mutex.synchronize { @warned.clear }

      private

      # @param profile [Hash]
      # @return [Boolean] true the first time +profile+ is given
      def first_check?(key) = @mutex.synchronize { !@warned.add?(key).nil? }
    end

    # SQL: a node's record
    RECORD = "(nodes.metadata #> '{#{HTM::EnrichmentStamp::KEY},#{STAMP}}')".freeze
    private_constant :RECORD
  end
end
