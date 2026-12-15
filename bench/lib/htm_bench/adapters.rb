# frozen_string_literal: true

require_relative "corpus"

class HTM
  module Bench
    # Dataset adapters: each turns one dataset format into corpora.
    #
    # An adapter is any object with
    #
    #   load(path) # => Array<HTM::Bench::Corpus>
    #
    # that reads the downloaded data at +path+ and returns its corpora,
    # validated: one per set of conversations that is ingested into an
    # empty database on its own. That is the whole interface. To plug in
    # another published benchmark, write an adapter that maps its
    # conversations to Sessions and Turns (keeping the dataset's own
    # timestamps as Turn#time and its own ids as Turn#id), its questions to
    # Questions (its question date as reference_date, its evidence ids as
    # evidence, its category as one of KINDS), and register it:
    #
    #   HTM::Bench::Adapters.register(:my_benchmark, MyBenchmarkAdapter.new)
    #
    # No benchmark data is kept in this repository: a dataset is downloaded
    # when it is needed (see Dataset), and `asgard bench run --adapter
    # my_benchmark --corpus /path/to/download` reads it from there. Support
    # only data whose licence allows free non-commercial use.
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
        # @return [Array<Corpus>]
        def load(name, path) = fetch(name).load(path)
      end
    end
  end
end
