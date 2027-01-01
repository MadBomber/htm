# frozen_string_literal: true

require_relative '../proposition_reply'
require_relative '../tag_batch'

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

      # The propositions of a model's reply (see HTM::PropositionReply.lines)
      #
      # @param text [String]
      # @return [Array<String>]
      def self.parse_propositions(text) = HTM::PropositionReply.lines(text)

      # What a proposition prompt placeholder shows when its value is missing
      PROPOSITION_BLANKS = { preceding_context: '(none)', observed_on: '(unknown)', speaker: '(unknown)',
                             existing: '(none)' }.freeze

      # The values of the proposition prompt's context placeholders, each as
      # the text the prompt shows
      #
      # @param context [Hash, nil] preceding_context:, observed_on:, speaker:,
      #   existing: (see HTM::PropositionContext); Symbol or String keys, any may be missing
      # @return [Hash{Symbol => String}] one entry per key of PROPOSITION_BLANKS
      def self.proposition_prompt_values(context)
        given = context.to_h.transform_keys(&:to_sym)
        shown = { preceding_context: given[:preceding_context].to_s.strip, observed_on: observed_on(given[:observed_on]),
                  speaker: given[:speaker].to_s.strip, existing: bullet_lines(given[:existing]) }
        PROPOSITION_BLANKS.to_h { |key, blank| [key, shown[key].then { it.empty? ? blank : it }] }
      end

      # A date as the proposition prompt shows it, with its weekday so that
      # "last Friday" can be counted from it
      #
      # @param date [Time, Date, String, nil] a String is shown as given
      # @return [String] e.g. "2026-12-15 (Tuesday)"; "" for nil
      def self.observed_on(date) = date.respond_to?(:strftime) ? date.strftime('%Y-%m-%d (%A)') : date.to_s.strip

      # One "- item" line per non-blank item
      #
      # @param items [Array<String>, String, nil]
      # @return [String]
      def self.bullet_lines(items)
        Array(items).map { it.to_s.strip }.reject(&:empty?).map { "- #{it}" }.join("\n")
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

      # Gives a callable a second way to be called, `batch`, that handles
      # several texts with one request to the provider
      #
      # @param callable [Proc] handles one text
      # @param batch [Proc] takes the texts (and what else the callable takes)
      # @return [Proc] callable
      def self.with_batch(callable, &)
        callable.define_singleton_method(:batch, &)
        callable
      end

      # The default embedding generator; its `batch` embeds an Array of texts
      # with one request and returns their vectors in order
      def build_default_embedding_generator
        config = self
        Builder.with_batch(single_embedding_generator) { |texts| config.embed_with_ruby_llm(texts).vectors }
      end

      # @param input [String, Array<String>] a text, or several for one request
      # @return [RubyLLM::Embedding]
      def embed_with_ruby_llm(input)
        configure_ruby_llm(embedding_provider)
        Builder.ruby_llm_context(embedding_timeout).embed(input, model: embedding_model, provider: embedding_provider)
      end

      # @return [Proc] embeds one text
      def single_embedding_generator
        lambda do |text|
          embedding = Builder.extract_embedding(embed_with_ruby_llm(text))

          unless embedding.is_a?(Array) && embedding.all?(Numeric)
            raise HTM::EmbeddingError, "Invalid embedding response format from #{embedding_provider}"
          end

          embedding
        end
      end

      # The default tag extractor. Its `batch` tags several texts with one
      # call and returns the reply as text, which HTM::TagBatch reads.
      def build_default_tag_extractor
        config = self
        single = lambda do |text, existing_ontology = []|
          reply = tag_reply(build_tag_system_prompt, build_tag_extraction_prompt(text, existing_ontology))
          # HTM::TagService checks vocabulary terms itself: tag.max_depth is not for them
          existing_ontology.is_a?(HTM::Domain::TermNames) ? reply : parse_tag_response(reply)
        end
        Builder.with_batch(single) do |texts, existing_ontology = []|
          config.tag_reply(config.tag.batch_system_prompt.to_s.strip, config.build_tag_batch_prompt(texts, existing_ontology))
        end
      end

      # The tag model's reply to +prompt+, as text
      #
      # @param system_prompt [String]
      # @param prompt [String]
      # @return [String]
      def tag_reply(system_prompt, prompt)
        provider = tag_provider
        configure_ruby_llm(provider)

        chat = Builder.ruby_llm_context(tag_timeout).chat(model: tag_model, provider:)
        chat.with_instructions(system_prompt)
        Builder.extract_text(chat.ask(prompt))
      end

      # The default proposition extractor. Its second argument is what
      # HTM::PropositionContext knows about the text (preceding_context:,
      # observed_on:, speaker:, existing:); it fills the prompt's placeholders.
      def build_default_proposition_extractor
        lambda do |text, context = {}|
          configure_ruby_llm(proposition_provider)

          prompt = build_proposition_extraction_prompt(text, context)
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

      # Stored text as it goes into a prompt: what prompt_text_filter makes of
      # it. The builders pass it every text, name and fact that was stored, and
      # the robot teams those of their cases. Names of tags and of vocabulary
      # terms are left as they are, for the model has to answer with them.
      #
      # @param value [Object] a String, or a list or Hash of them
      # @return [Object] the same, with each String in it filtered; what is no text stays as it is
      def prompt_text(value)
        filter = prompt_text_filter or return value

        within = method(:prompt_text)
        case value
        when String then filter.call(value).to_s
        when Array  then value.map(&within)
        when Hash   then value.transform_values(&within)
        else value
        end
      end

      # @param text [String]
      # @param existing_ontology [Array<String>] existing tags, or the vocabulary
      #   terms to choose from (HTM::Domain::TermNames)
      # @return [String]
      def build_tag_extraction_prompt(text, existing_ontology)
        text = prompt_text(text)
        return build_vocabulary_tag_prompt(text, existing_ontology) if existing_ontology.is_a?(HTM::Domain::TermNames)

        tag.user_prompt_template % { text:, **tag_prompt_values(existing_ontology) }
      end

      # @param text [String]
      # @param terms [HTM::Domain::TermNames]
      # @return [String] the controlled prompt, or in mixed mode the free one that also offers the terms
      def build_vocabulary_tag_prompt(text, terms)
        candidates = terms.join("\n")
        return tag.user_prompt_template % { text:, **tag_context_values(tag.mixed_context % { candidates: }) } if tag_mode == :mixed

        tag.controlled_prompt_template % { text:, candidates: }
      end

      # The prompt that asks for the tags of several texts at once
      #
      # @param texts [Array<String>]
      # @param existing_ontology [Array<String>] names of existing tags
      # @return [String]
      def build_tag_batch_prompt(texts, existing_ontology)
        tag.batch_prompt_template % { texts: HTM::TagBatch.numbered(prompt_text(texts)), count: texts.size, **tag_prompt_values(existing_ontology) }
      end

      # What both tag prompts say besides the text
      #
      # @param existing_ontology [Array<String>] names of existing tags; up to 20 are shown
      # @return [Hash{Symbol => Object}] max_depth:, taxonomy_context:
      def tag_prompt_values(existing_ontology)
        context = if existing_ontology.any?
                    tag.taxonomy_context_existing % { sample_tags: existing_ontology.sample(20).join(', ') }
                  else
                    tag.taxonomy_context_empty
                  end
        tag_context_values(context)
      end

      # @param context [String] what is said about the taxonomy
      # @return [Hash{Symbol => Object}] max_depth:, taxonomy_context:
      def tag_context_values(context)
        { max_depth: max_tag_depth, taxonomy_context: with_entity_note(context) }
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

      # The proposition prompt for +text+. A template that leaves a
      # placeholder out (a prompt written before the placeholder existed, with
      # only %{text}) is filled just the same: the unused values are ignored.
      #
      # @param text [String] the content to extract propositions from
      # @param context [Hash, nil] see Builder.proposition_prompt_values
      # @return [String]
      def build_proposition_extraction_prompt(text, context = {})
        proposition.user_prompt_template % { text: prompt_text(text), **Builder.proposition_prompt_values(prompt_text(context)) }
      end

      def build_proposition_system_prompt
        proposition.system_prompt.to_s.strip
      end

      # @param text [String] the content to find entities in
      # @param existing_entities [Hash{String => Array<String>}] known entity names by type
      # @return [String]
      def build_entity_extraction_prompt(text, existing_entities = {})
        entity.user_prompt_template % {
          text: prompt_text(text),
          types: build_entity_type_list,
          entity_context: build_entity_context(prompt_text(existing_entities))
        }
      end

      # The entity types as the prompt lists them: their names, and what
      # they mean for the types an active domain profile explains. The
      # general profile explains none, so by default this is the names only.
      #
      # @return [String]
      def build_entity_type_list
        types     = entity_types
        described = HTM::Domain.active(self).described_types.select { types.include?(it.name) }
        names     = types.join(', ')
        return names if described.empty?

        "#{names}\n\n#{entity.described_types % { descriptions: described.map { "- #{it.to_line}" }.join("\n") }}"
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
          **prompt_text(mention.slice(:name, :type, :surface_text)),
          context: prompt_text(context.to_s[0, DISAMBIGUATION_CONTEXT_LENGTH]),
          candidates: prompt_text(candidates).map { Builder.candidate_line(it) }.join("\n")
        }
      end
    end
  end
end
