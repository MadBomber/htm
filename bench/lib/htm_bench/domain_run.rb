# frozen_string_literal: true

require "json"
require "optparse"
require_relative "runner"
require_relative "domain_figures"

class HTM
  module Bench
    # Loads a collection of files under one configuration and measures it, so
    # that a domain profile can be compared with the general one
    class DomainRun
      # What is loaded, and how
      Options = Data.define(:files, :profiles, :tag_mode, :imports, :llm, :clear, :label)

      # What a run empties: memories, never imported vocabularies and authorities
      MEMORY_TABLES = %i[nodes robots tags entities file_sources].freeze

      # Stands in for each extractor when no model is asked: every call is
      # counted and answers nothing
      NO_ANSWER = { tag_extractor: ->(_text, _tags) { [] }, entity_extractor: ->(_text, _entities) { [] },
                    proposition_extractor: ->(_text) { [] } }.freeze

      # @param argv [Array<String>]
      # @return [Options]
      # @raise [OptionParser::ParseError]
      def self.parse(argv)
        values = { profiles: %w[general], tag_mode: "free", imports: [], llm: true, clear: false, label: nil }
        files = parser(values).parse(argv)
        raise OptionParser::MissingArgument, "the files to load" if files.empty?

        Options.new(files:, **values)
      end

      # @param values [Hash] filled by the options
      # @return [OptionParser]
      def self.parser(values)
        OptionParser.new("Usage: bench/bin/domain [options] FILE...") do |opts|
          opts.on("--profiles LIST", Array, "domain.profiles (general)") { values[:profiles] = it }
          opts.on("--tag-mode MODE", %w[free controlled mixed], "tag.mode (free)") { values[:tag_mode] = it }
          opts.on("--import SPEC", "FORMAT:vocabulary|authority:NAME:FILE; may be given again") { values[:imports] << it.split(":", 4) }
          opts.on("--no-llm", "count the extractor calls without making them") { values[:llm] = false }
          opts.on("--clear", "empty the memories of the database first") { values[:clear] = true }
          opts.on("--label TEXT", "a name for the result") { values[:label] = it }
        end
      end

      # @param options [Options]
      def initialize(options)
        @options = options
        @meter = CallMeter.new
      end

      # @return [Hash{String => Object}] the result, for JSON
      # @raise [HTM::Error] for a database that is not named *_bench or *_test, or holds memories
      def call
        prepare_database
        configure
        import
        @meter.measuring { load_files }
        { "label" => @options.label, "profiles" => @options.profiles, "tag_mode" => @options.tag_mode, "llm" => @options.llm,
          "nodes" => Database.node_count, "calls" => @meter.to_h, **DomainFigures.new.to_h }
      end

      private

      def prepare_database
        Database.require_benchable!
        HTM.db[*MEMORY_TABLES].truncate(cascade: true, restart: true) if @options.clear
        Database.require_empty!
      end

      def configure
        HTM.configure do |config|
          config.job.backend = :inline
          config.domain.profiles = @options.profiles
          config.tag.mode = @options.tag_mode
          config.entity.enabled = true
          config.proposition.enabled = true
          without_model(config) unless @options.llm
        end
      end

      # @param config [HTM::Config]
      def without_model(config)
        config.embedding.dimensions = LexicalEmbedding::DIMENSIONS
        config.embedding_generator = LexicalEmbedding.generator
        NO_ANSWER.each { |setting, callable| config.public_send(:"#{setting}=", callable) }
      end

      def import
        @options.imports.each do |format, as, name, file|
          HTM::DomainImport.run(format, file, as: as.to_sym, name:, **(as == "authority" ? IMPORT_OPTIONS.fetch(name, {}) : {}))
        end
      end

      # What HGNC's and Gene Ontology's files do not say themselves, for an authority
      IMPORT_OPTIONS = {
        "hgnc" => { id: "hgnc_id", label: "symbol", synonyms: %w[alias_symbol prev_symbol], type: "gene" },
        "go" => { type: "biological_process", namespace: "biological_process" }
      }.freeze
      private_constant :IMPORT_OPTIONS

      def load_files
        htm = HTM.new(robot_name: "htm-bench")
        @options.files.each { htm.load_file(it) }
      end
    end
  end
end
