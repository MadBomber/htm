# frozen_string_literal: true

class HTM
  module Bench
    # Counts and times the calls HTM makes to its extractors while a run
    # stores its turns: what enrichment costs, by type. With configured
    # enrichment each is one model call; the deterministic stand-ins are
    # counted the same way, so the number of calls can be compared without a
    # model.
    class CallMeter
      # type => the configuration setting that holds its callable
      SETTINGS = { "embedding" => :embedding_generator, "tag" => :tag_extractor, "proposition" => :proposition_extractor,
                   "entity" => :entity_extractor }.freeze

      # A callable whose every call is measured. It can do what the one it
      # stands in for can: it answers `batch` only when that one does, and
      # shows the same parameters.
      class Metered
        # @param inner [#call]
        # @param measure [#call] runs a block and records it
        def initialize(inner, measure)
          @inner = inner
          @measure = measure
          define_singleton_method(:batch) { |*args| measure.call { inner.batch(*args) } } if inner.respond_to?(:batch)
        end

        def call(*) = @measure.call { @inner.call(*) }

        # Equal to what it stands in for, so HTM still knows its own embedding
        # generator and sends that one's task prefixes
        def ==(other) = @inner == other

        # @return [Array<Array>] the parameters of the inner callable
        def parameters = (@inner.respond_to?(:parameters) ? @inner : @inner.method(:call)).parameters
      end

      # The cost of each type of call in a result
      #
      # @param ingest [Hash] a result's "ingest"
      # @return [Hash{String => Hash}] type => "calls", "per turn", "s per call"
      #   and "seconds"; only the types that were called
      def self.costs(ingest)
        turns = ingest["turns"].to_i
        SETTINGS.keys.filter_map do |type|
          calls, seconds = ingest.values_at("#{type}_calls", "#{type}_seconds")
          next unless calls.to_i.positive? && turns.positive?

          [type, { "calls" => calls, "per turn" => calls.fdiv(turns).round(3), "s per call" => seconds.fdiv(calls).round(4),
                   "seconds" => seconds }]
        end.to_h
      end

      # @param clock [#call] monotonic seconds
      def initialize(clock: -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) })
        @clock = clock
        @calls = Hash.new(0)
        @seconds = Hash.new(0.0)
      end

      # Runs the block with the extractors measured, then puts them back
      #
      # @param config [HTM::Config]
      # @return [Object] the block's value
      def measuring(config = HTM.config)
        originals = SETTINGS.values.to_h { [it, config.public_send(it)] }
        SETTINGS.each { |type, setting| config.public_send(:"#{setting}=", metered(type, originals[setting])) }
        yield
      ensure
        originals&.each { |setting, callable| config.public_send(:"#{setting}=", callable) }
      end

      # @param type [String] a key of SETTINGS
      # @param callable [#call]
      # @return [Metered]
      def metered(type, callable) = Metered.new(callable, ->(&call) { measure(type, &call) })

      # Runs the block as one call of +type+, counted whether or not it fails
      #
      # @param type [String]
      # @return [Object] the block's value
      def measure(type)
        started = @clock.call
        yield
      ensure
        @calls[type] += 1
        @seconds[type] += @clock.call - started
      end

      # @return [Hash{String => Numeric}] "TYPE_calls" and "TYPE_seconds" of
      #   every type, flat so that the runs of several corpora can be summed
      def to_h
        SETTINGS.keys.flat_map { [["#{it}_calls", @calls[it]], ["#{it}_seconds", @seconds[it].round(3)]] }.to_h
      end
    end
  end
end
