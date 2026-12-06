# frozen_string_literal: true

class HTM
  class Config
    # Builds HTM's default logger, token counter and RubyLLM-backed callables
    # (embedding generator, tag extractor, proposition extractor, entity
    # extractor), and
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

      # One "- type: name; name" line per entity type that has names
      #
      # @param entities [Hash{String => Array<String>}, nil] known entity names by type
      # @return [Array<String>]
      def self.entity_lines(entities)
        entities.to_h.filter_map do |type, names|
          list = Array(names)
          "- #{type}: #{list.join('; ')}" unless list.empty?
        end
      end

      # Characters of the surrounding text an entity disambiguation prompt shows
      DISAMBIGUATION_CONTEXT_LENGTH = 2000

      # "- id 42: Alice Chen (also: Dr. Chen) - description" for one candidate entity
      #
      # @param candidate [Hash] id:, name:, aliases:, description:
      # @return [String]
      def self.candidate_line(candidate)
        known = Array(candidate[:aliases])
        also  = known.empty? ? '' : " (also: #{known.join(', ')})"
        about = candidate[:description].to_s.strip
        "- id #{candidate[:id]}: #{candidate[:name]}#{also}#{" - #{about}" unless about.empty?}"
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

      # The default entity extractor returns the model's reply as text;
      # HTM::EntityService parses and validates it
      def build_default_entity_extractor
        lambda do |text, existing_entities = {}|
          entity_reply(build_entity_system_prompt, build_entity_extraction_prompt(text, existing_entities))
        end
      end

      # The default entity disambiguator returns the model's reply as text (a
      # candidate's id, or NONE); HTM::EntityDisambiguator reads it
      def build_default_entity_disambiguator
        lambda do |mention, context, candidates|
          entity_reply(entity.disambiguation_system_prompt.to_s.strip,
                       build_entity_disambiguation_prompt(mention, context, candidates))
        end
      end

      # The entity model's reply to +prompt+, as text
      #
      # @param system_prompt [String]
      # @param prompt [String]
      # @return [String]
      def entity_reply(system_prompt, prompt)
        provider = entity_provider
        configure_ruby_llm(provider)

        chat = Builder.ruby_llm_context(entity_timeout).chat(model: entity_model, provider:)
        chat.with_instructions(system_prompt)
        Builder.extract_text(chat.ask(prompt))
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
          taxonomy_context: with_entity_note(taxonomy_context)
        }
      end

      # The tag prompt's taxonomy context; while entity extraction is enabled
      # it also tells the model to leave named people, organizations and
      # places to the entities
      #
      # @param taxonomy_context [String]
      # @return [String]
      def with_entity_note(taxonomy_context)
        note = entity.tag_prompt_note.to_s.strip
        return taxonomy_context if !extract_entities || note.empty?

        "#{taxonomy_context}\n\n#{note}"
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

      # @param text [String] the content to find entities in
      # @param existing_entities [Hash{String => Array<String>}] known entity names by type
      # @return [String]
      def build_entity_extraction_prompt(text, existing_entities = {})
        entity.user_prompt_template % {
          text:,
          types: entity_types.join(', '),
          entity_context: build_entity_context(existing_entities)
        }
      end

      # What the entity prompt says about the entities already known
      #
      # @param existing_entities [Hash{String => Array<String>}, nil]
      # @return [String]
      def build_entity_context(existing_entities)
        lines = Builder.entity_lines(existing_entities)
        return entity.context_empty.to_s if lines.empty?

        entity.context_existing % { known_entities: lines.join("\n") }
      end

      def build_entity_system_prompt
        entity.system_prompt.to_s.strip
      end

      # @param mention [Hash] name:, type:, surface_text: of the mention to resolve
      # @param context [String] the text the mention was found in
      # @param candidates [Array<Hash>] id:, name:, aliases:, description: of each known entity it may be
      # @return [String]
      def build_entity_disambiguation_prompt(mention, context, candidates)
        entity.disambiguation_prompt_template % {
          **mention.slice(:name, :type, :surface_text),
          context: context.to_s[0, DISAMBIGUATION_CONTEXT_LENGTH],
          candidates: candidates.map { Builder.candidate_line(it) }.join("\n")
        }
      end
    end
  end
end
