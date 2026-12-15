# frozen_string_literal: true

require "yaml"
require_relative "corpus"

class HTM
  module Bench
    # Dataset adapters: each turns one dataset format into a Corpus.
    #
    # An adapter is any object with
    #
    #   load(path) # => HTM::Bench::Corpus
    #
    # that reads the file or directory at +path+ and returns the corpus,
    # validated. That is the whole interface. To plug in a published
    # benchmark, write an adapter that maps its conversations to Sessions
    # and Turns (keeping the dataset's own timestamps as Turn#time and its
    # own ids as Turn#id), its questions to Questions (its question date as
    # reference_date, its evidence ids as evidence, its category as one of
    # KINDS), and register it:
    #
    #   HTM::Bench::Adapters.register(:my_benchmark, MyBenchmarkAdapter.new)
    #
    # The data itself stays outside the repository; `asgard bench run
    # --adapter my_benchmark --corpus /path/to/download` reads it from
    # where it was downloaded. A dataset in which each question has its own
    # conversations is one Corpus per question: give +path+ a way to name
    # one, and run them one after another.
    module Adapters
      @registry = {}

      class << self
        # @param name [Symbol, String]
        # @param adapter [#load]
        # @return [#load] the adapter
        # @raise [ArgumentError] unless it has #load
        def register(name, adapter)
          raise ArgumentError, "adapter #{name} must respond to load(path)" unless adapter.respond_to?(:load)

          @registry[name.to_sym] = adapter
        end

        # @param name [Symbol, String]
        # @return [#load]
        # @raise [ArgumentError] for a name nothing is registered under
        def fetch(name)
          @registry.fetch(name.to_sym) { raise ArgumentError, "unknown adapter #{name.inspect}; known: #{names.join(', ')}" }
        end

        # @return [Array<Symbol>] the registered names
        def names = @registry.keys

        # @param name [Symbol, String] adapter
        # @param path [String] the dataset
        # @return [Corpus]
        def load(name, path) = fetch(name).load(path)
      end

      # The harness's own format: one YAML file. See bench/corpus/larkspur.yml
      # and docs/development/benchmark.md.
      #
      #   name: larkspur
      #   version: "1"
      #   description: ...
      #   tuning_subset: tune
      #   taxonomy: { "fleet:maintenance": [gimbal, propeller] }
      #   entities: [{ name: Mara Ellison, type: person, aliases: [Mara] }]
      #   sessions:
      #     - id: s01
      #       date: 2026-01-05
      #       turns:
      #         - { id: s01-1, speaker: Mara, text: "..." }   # time: optional
      #   questions:
      #     - { id: q01, kind: single_fact, subset: tune, reference_date: 2026-03-01,
      #         question: "...", answer: "...", evidence: [s01-1] }   # time_phrase: optional
      #
      # A turn without a time is one minute after the one before it,
      # starting at 09:00 UTC on the session's date.
      class Native
        FIRST_TURN_SECONDS = 9 * 3600
        TURN_SECONDS = 60

        # @param path [String] the YAML file
        # @return [Corpus] validated
        # @raise [ArgumentError] for a corpus with problems
        def load(path)
          source = File.read(path)
          build(YAML.safe_load(source, permitted_classes: [Date, Time]), fingerprint: Digest::SHA256.hexdigest(source))
        end

        # @param data [Hash] the parsed file
        # @param fingerprint [String] SHA-256 of the file
        # @return [Corpus] validated
        def build(data, fingerprint:)
          Corpus.new(name: data.fetch("name"), version: data.fetch("version").to_s, description: data["description"].to_s,
                     sessions: data.fetch("sessions").map { session(it) },
                     questions: data.fetch("questions").map { question(it) },
                     tuning_subset: data["tuning_subset"], taxonomy: data["taxonomy"] || {},
                     entities: data["entities"] || [], fingerprint:).validate!
        end

        # @param data [Hash] "id", "date", "turns"
        # @return [Session]
        def session(data)
          id = data.fetch("id")
          date = day(data.fetch("date"))
          start = Time.utc(date.year, date.month, date.day) + FIRST_TURN_SECONDS
          turns = data.fetch("turns").each_with_index.map { |turn, index| turn(turn, id, start + (index * TURN_SECONDS)) }
          Session.new(id:, turns:)
        end

        # @param data [Hash] "id", "speaker", "text" and maybe "time"
        # @param session_id [String]
        # @param default_time [Time] its time when it gives none
        # @return [Turn]
        def turn(data, session_id, default_time)
          Turn.new(id: data.fetch("id"), session_id:, speaker: data.fetch("speaker"),
                   time: data["time"] ? moment(data["time"]) : default_time, text: data.fetch("text"))
        end

        # @param data [Hash] "id", "kind", "question", "reference_date", "answer"
        #   and maybe "subset" ("held_out" without one), "time_phrase", "evidence"
        # @return [Question]
        def question(data)
          Question.new(id: data.fetch("id"), kind: data.fetch("kind"), subset: data.fetch("subset", "held_out"),
                       text: data.fetch("question"), reference_date: day(data.fetch("reference_date")),
                       time_phrase: data["time_phrase"], answer: data.fetch("answer").to_s, evidence: data["evidence"] || [])
        end

        # @param value [Date, String]
        # @return [Date]
        def day(value) = value.is_a?(Date) ? value : Date.iso8601(value.to_s)

        # @param value [Time, String]
        # @return [Time] UTC
        def moment(value) = (value.is_a?(Time) ? value : Time.iso8601(value.to_s)).utc
      end

      register(:native, Native.new)
    end
  end
end
