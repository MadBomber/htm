# frozen_string_literal: true

require_relative 'write_gate/signals'
require_relative 'write_gate/secrets'

class HTM
  # The gate in front of memory: scores content as noise and finds secrets
  # in it before it is stored. Deterministic, patterns and arithmetic only:
  # no LLM call, the same answer every time.
  #
  # The noise score is the highest of the signals that fire, not their sum,
  # so several weak signals never add up to a rejection. A word that marks a
  # memory as worth keeping ("decision", "prefer", "convention", "always",
  # "never") caps the score below any sensible threshold. A secret, and a
  # match of the user's own write_gate.ignore_patterns, is never capped.
  #
  # Nothing here ever returns, logs or raises the text of a secret: only
  # its label ("aws_access_key").
  #
  # @example
  #   assessment = HTM::WriteGate.assess(content)
  #   assessment.score    # => 0.94
  #   assessment.reasons  # => ["looks like a stack trace"]
  #   assessment.secrets  # => []
  #
  # @see HTM::WriteGate::Secrets the secret shapes that ship
  #
  module WriteGate
    # write_gate.mode: off stores everything unexamined, warn stores and
    # logs, strict raises HTM::RejectedError
    MODES = %i[off warn strict].freeze

    # What is assessed: everything, secrets only (file chunks), or nothing
    SCOPES = %i[all secrets none].freeze

    # The noise signals, each a module with score(text) => 0.0..1.0
    NOISE_SIGNALS = {
      terminal_output: TerminalOutput,
      stack_trace: StackTrace,
      acknowledgement: Acknowledgement,
      dump: Dump
    }.freeze

    # A signal scoring below this has not fired
    FIRE_FLOOR = 0.3

    # The most a noise score can be when the content has a keep-word
    KEEP_CAP = 0.4

    # Words that mark a memory as worth keeping
    KEEP_WORDS = /\b(?:decisions?|decide[sd]?|prefer(?:s|red|ences?)?|conventions?|always|never)\b/i

    # Why each signal fired, in words that never quote the content
    REASONS = {
      terminal_output: 'looks like terminal or package-manager output',
      stack_trace: 'looks like a stack trace',
      acknowledgement: 'is a trivial acknowledgement',
      dump: 'is a long dump with few sentence breaks',
      ignore_pattern: 'matches one of write_gate.ignore_patterns'
    }.freeze

    # The metadata key a stored assessment lives under
    STAMP_KEY = 'write_gate'

    # What the gate found in one piece of content
    #
    # score:   0.0..1.0, the highest signal after the keep-word cap
    # signals: the signals that fired => their own scores (:secret is 1.0)
    # secrets: labels of the secrets found, never the secrets
    # capped:  whether a keep-word held the noise score down
    Assessment = Data.define(:score, :signals, :secrets, :capped) do
      # @return [Boolean] whether the content holds a secret
      def secret? = secrets.any?

      # @param threshold [Float]
      # @return [Boolean] whether the score reaches the threshold
      def noise?(threshold) = score >= threshold

      # @param threshold [Float]
      # @return [Boolean] whether the gate objects to the content: noise, or any secret
      def flagged?(threshold) = secret? || noise?(threshold)

      # @return [Array<String>] why, one phrase per signal that fired, strongest first
      def reasons
        signals.sort_by { |_, value| -value }.map do |name, _|
          name == :secret ? "contains a secret (#{secrets.join(', ')})" : REASONS.fetch(name)
        end
      end

      # @return [Hash] { score:, reasons:, secrets:, signals:, capped: }
      def to_h = { score:, reasons:, secrets:, signals:, capped: }

      # @param now [Time]
      # @return [Hash] what warn mode writes under metadata.write_gate (String keys, labels only)
      def stamp(now: Time.now)
        { 'score' => score, 'reasons' => reasons, 'secrets' => secrets, 'at' => now.utc.iso8601 }
      end
    end

    module_function

    # Assess content without storing or logging anything
    #
    # @param content [String]
    # @param scope [Symbol] :all, or :secrets to look for secrets only
    # @param ignore_patterns [Array<Regexp>] default: write_gate.ignore_patterns
    # @return [Assessment]
    #
    def assess(content, scope: :all, ignore_patterns: HTM.config.write_gate_ignore_patterns)
      text = content.to_s
      secrets = Secrets.labels(text)
      return build({}, {}, secrets, capped: false) if scope == :secrets

      noise = fired(NOISE_SIGNALS.transform_values { it.score(text) })
      ignored = fired(ignore_pattern: IgnorePatterns.score(text, ignore_patterns))
      build(noise, ignored, secrets, capped: noise.any? && keep?(text))
    end

    # Apply write_gate.mode to content about to be stored
    #
    # @param content [String]
    # @param scope [Symbol] :all, :secrets or :none (see SCOPES)
    # @param mode [Symbol] default: write_gate.mode
    # @param subject [String] what is being stored, for the message ("Content", "File notes.md")
    # @return [Assessment, nil] the assessment when warn mode let flagged content through, else nil
    # @raise [HTM::RejectedError] in strict mode, for noise or a secret
    # @raise [HTM::ConfigurationError] for a mode that is none of MODES (a typo must not pass as warn)
    #
    def screen(content, scope: :all, mode: HTM.config.write_gate_mode, subject: 'Content')
      raise HTM::ConfigurationError, "write_gate.mode must be one of: #{MODES.join(', ')} (got #{mode.inspect})" unless MODES.include?(mode)
      return if mode == :off || scope == :none

      assessment = assess(content, scope:)
      return unless assessment.flagged?(noise_threshold)

      message = "#{subject} #{verdict(assessment)}"
      raise HTM::RejectedError.new("#{message}; not stored", **assessment.to_h.slice(:reasons, :secrets, :score)) if mode == :strict

      HTM.logger.warn "WriteGate: #{message} (score #{assessment.score}); stored anyway (write_gate.mode: warn)"
      assessment
    end

    # @param metadata [Hash] a node's metadata
    # @param assessment [Assessment, nil] what #screen returned
    # @return [Hash] metadata, with the assessment under STAMP_KEY when there is one
    def stamped(metadata, assessment, now: Time.now)
      assessment ? metadata.merge(STAMP_KEY => assessment.stamp(now:)) : metadata
    end

    # @return [Symbol] the scope a loaded file's chunks are screened with: a
    #   document may hold a stack trace, so never :all
    def file_scope = HTM.config.write_gate_check_files ? :secrets : :none

    # @param text [String]
    # @return [Boolean] whether the text has a keep-word
    def keep?(text) = text.to_s.match?(KEEP_WORDS)

    # @param scores [Hash{Symbol => Float}]
    # @return [Hash{Symbol => Float}] the signals that fired
    def fired(scores) = scores.select { |_, value| value >= FIRE_FLOOR }

    # @param noise [Hash{Symbol => Float}] noise signals that fired (subject to the cap)
    # @param ignored [Hash{Symbol => Float}] the ignore_pattern signal, when it fired
    # @param secrets [Array<String>] labels
    # @param capped [Boolean] whether a keep-word caps the noise score
    # @return [Assessment]
    def build(noise, ignored, secrets, capped:)
      noise_score = noise.values.max || 0.0
      noise_score = [noise_score, KEEP_CAP].min if capped
      signals = noise.merge(ignored)
      secret = secrets.any?
      signals[:secret] = 1.0 if secret
      Assessment.new(score: [noise_score, *ignored.values, secret ? 1.0 : 0.0].max, signals:, secrets:, capped:)
    end

    # @return [Float] write_gate.noise_threshold
    def noise_threshold = HTM.config.write_gate_noise_threshold

    # @param assessment [Assessment]
    # @return [String] "was flagged by the write gate: <reasons>", labels only
    def verdict(assessment) = "was flagged by the write gate: #{assessment.reasons.join('; ')}"
  end
end
