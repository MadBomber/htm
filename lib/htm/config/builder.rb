# frozen_string_literal: true

class HTM
  class Config
    # Builds HTM's default logger, token counter and RubyLLM-backed callables
    # (embedding generator, tag extractor, proposition extractor), and
    # parses the LLM responses they get back
    module Builder
      # Messages that yield an embedding from a response object, tried in
      # order, each with how to finish the value it returns
      EMBEDDING_READERS = {
        vectors: ->(vectors) { Builder.first_vector(vectors) },
        to_a: :itself.to_proc,
        embedding: :itself.to_proc
      }.freeze

      # Messages that yield the text of a chat response, tried in order
      TEXT_READERS = %i[content text].freeze

      # The embedding in an embed response
      #
      # @param response [Array, #vectors, #to_a, #embedding, Object, nil]
      # @return [Array, nil]
      # @raise [HTM::EmbeddingError] when no embedding can be found
      def self.extract_embedding(response)
        return nil unless response
        return response if response.is_a?(Array)

        reader = reader_for(response, EMBEDDING_READERS.keys)
        return EMBEDDING_READERS[reader].call(response.public_send(reader)) if reader

        embedding_from_ivar(response)
      end

      # The first vector of a batch, or the vectors themselves when not nested
      #
      # @param vectors [Object]
      # @return [Object]
      def self.first_vector(vectors)
        first = vectors.first if vectors.is_a?(Array)
        first.is_a?(Array) ? first : vectors
      end

      # Last resort for response objects that expose no reader: their
      # @vectors instance variable
      #
      # @param response [Object]
      # @return [Array]
      # @raise [HTM::EmbeddingError] when there is no usable @vectors
      def self.embedding_from_ivar(response)
        vectors = response.instance_variable_get(:@vectors)
        return first_vector(vectors) if vectors.is_a?(Array)

        raise HTM::EmbeddingError, "Cannot extract embedding from response: #{response.class}"
      end

      # The first of +readers+ that +response+ answers
      #
      # @param response [Object]
      # @param readers [Enumerable<Symbol>]
      # @return [Symbol, nil]
      def self.reader_for(response, readers)
        readers.find { Validator.implements?(response, it) }
      end

      # Per-call ruby_llm context, so concurrent embedding, tag and proposition
      # calls don't overwrite each other's global request_timeout
      def self.ruby_llm_context(timeout)
        RubyLLM.context do |config|
          config.request_timeout = timeout if timeout.positive?
        end
      end

      # The text of a chat response
      #
      # @param response [String, #content, #text, Object, nil]
      # @return [String]
      def self.extract_text(response)
        return '' unless response
        return response if response.is_a?(String)

        reader = reader_for(response, TEXT_READERS)
        (reader ? response.public_send(reader) : response).to_s
      end

      # One proposition per non-empty line, without list bullets
      #
      # @param text [String]
      # @return [Array<String>]
      def self.parse_propositions(text)
        text.to_s
            .split("\n")
            .map(&:strip)
            .map { |line| line.sub(/^[-*]\s*/, '') }
            .map(&:strip)
            .reject(&:empty?)
      end

      def build_default_logger
        logger = Logger.new($stdout)
        logger.level = log_level
        logger.formatter = proc do |severity, datetime, _progname, msg|
          "[#{datetime.strftime('%Y-%m-%d %H:%M:%S')}] #{severity} -- HTM: #{msg}\n"
        end
        logger
      end

      def build_default_token_counter
        lambda do |text|
          require 'tiktoken_ruby' unless defined?(Tiktoken)
          encoder = Tiktoken.encoding_for_model("gpt-3.5-turbo")
          encoder.encode(text).length
        end
      end

      def build_default_embedding_generator
        lambda do |text|
          configure_ruby_llm(embedding_provider)
          response = Builder.ruby_llm_context(embedding_timeout).embed(text, model: embedding_model, provider: embedding_provider)
          embedding = Builder.extract_embedding(response)

          unless embedding.is_a?(Array) && embedding.all?(Numeric)
            raise HTM::EmbeddingError, "Invalid embedding response format from #{embedding_provider}"
          end

          embedding
        end
      end

      def build_default_tag_extractor
        lambda do |text, existing_ontology = []|
          configure_ruby_llm(tag_provider)

          prompt = build_tag_extraction_prompt(text, existing_ontology)
          system_prompt = build_tag_system_prompt

          chat = Builder.ruby_llm_context(tag_timeout).chat(model: tag_model, provider: tag_provider)
          chat.with_instructions(system_prompt)
          response = chat.ask(prompt)

          parse_tag_response(Builder.extract_text(response))
        end
      end

      def build_default_proposition_extractor
        lambda do |text|
          configure_ruby_llm(proposition_provider)

          prompt = build_proposition_extraction_prompt(text)
          system_prompt = build_proposition_system_prompt

          chat = Builder.ruby_llm_context(proposition_timeout).chat(model: proposition_model, provider: proposition_provider)
          chat.with_instructions(system_prompt)
          response = chat.ask(prompt)

          Builder.parse_propositions(Builder.extract_text(response))
        end
      end

      def parse_tag_response(text)
        tags = text.to_s.split("\n").map(&:strip).reject(&:empty?)
        valid_tags = tags.grep(/^[a-z0-9-]+(:[a-z0-9-]+)*$/)
        valid_tags.select { |tag| tag.count(':') < max_tag_depth }
      end

      # ==========================================================================
      # Prompt Builders
      # ==========================================================================

      def build_tag_extraction_prompt(text, existing_ontology)
        taxonomy_context = if existing_ontology.any?
                             sample_tags = existing_ontology.sample([existing_ontology.size, 20].min)
                             tag.taxonomy_context_existing % { sample_tags: sample_tags.join(', ') }
                           else
                             tag.taxonomy_context_empty
                           end

        tag.user_prompt_template % {
          text: text,
          max_depth: max_tag_depth,
          taxonomy_context: taxonomy_context
        }
      end

      def build_tag_system_prompt
        tag.system_prompt.to_s.strip
      end

      def build_proposition_extraction_prompt(text)
        proposition.user_prompt_template % { text: text }
      end

      def build_proposition_system_prompt
        proposition.system_prompt.to_s.strip
      end
    end
  end
end
