# frozen_string_literal: true

require "digest"

class HTM
  module Bench
    # The two prompts of tier 2. The judge prompt is fixed: it is stored
    # beside its SHA-256, a prompt that no longer matches is refused, and the
    # checksum goes into every result, so two results are known to have been
    # judged the same way.
    module Prompts
      DIRECTORY = File.expand_path("../../prompts", __dir__)

      class << self
        # @param directory [String]
        # @return [Hash] answer:, judge: (the templates) and judge_sha256:
        # @raise [RuntimeError] when the judge prompt does not match its checksum
        def load(directory = DIRECTORY)
          judge = File.read(File.join(directory, "judge.txt"))
          recorded = File.read(File.join(directory, "judge.sha256")).strip
          actual = checksum(judge)
          raise "the judge prompt has changed: its SHA-256 is #{actual}, the recorded one is #{recorded}" unless actual == recorded

          { answer: File.read(File.join(directory, "answer.txt")), judge:, judge_sha256: actual }
        end

        # @param text [String]
        # @return [String] its SHA-256, in hexadecimal
        def checksum(text) = Digest::SHA256.hexdigest(text)

        # @param directory [String]
        # @return [String] the recorded checksum of the judge prompt
        def judge_sha256(directory = DIRECTORY) = File.read(File.join(directory, "judge.sha256")).strip
      end
    end

    # Tier 2: an answer made from what recall returned and nothing else,
    # then a verdict on it
    class Answering
      # @param answer [#call] takes a prompt, returns the answer model's text
      # @param judge [#call] takes a prompt, returns the judge model's text
      # @param prompts [Hash] see Prompts.load
      def initialize(answer:, judge:, prompts: Prompts.load)
        @answer = answer
        @judge = judge
        @prompts = prompts
      end

      # @param question [Question]
      # @param context [Array<Hash>] what recall returned: "date" and "content" of each result
      # @return [Hash] answer:, verdict: (the judge's reply) and correct:
      #   (nil when the reply is neither verdict)
      def call(question, context)
        answer = @answer.call(answer_prompt(question, context)).to_s.strip
        verdict = @judge.call(judge_prompt(question, answer)).to_s.strip
        { answer:, verdict:, correct: Answering.correct?(verdict) }
      end

      # @param question [Question]
      # @param context [Array<Hash>]
      # @return [String] the prompt the answer model is given: the question,
      #   its reference date and the recalled memories
      def answer_prompt(question, context)
        format(@prompts.fetch(:answer), reference_date: question.reference_date.iso8601,
                                        memories: Answering.memories(context), question: question.text)
      end

      # @param question [Question]
      # @param answer [String] the answer to grade
      # @return [String] the prompt the judge model is given
      def judge_prompt(question, answer)
        format(@prompts.fetch(:judge), question: question.text, reference: question.answer, answer:)
      end

      class << self
        # @param context [Array<Hash>] "date" and "content" of each result
        # @return [String] one numbered line per memory; "(none)" for no memory
        def memories(context)
          return "(none)" if context.empty?

          context.each_with_index.map { |memory, index| "#{index + 1}. [#{memory['date']}] #{memory['content']}" }.join("\n")
        end

        # @param verdict [String] the judge's reply; markup before the word
        #   ("**CORRECT**") is ignored
        # @return [Boolean, nil] true for CORRECT, false for INCORRECT, nil for anything else
        def correct?(verdict)
          case verdict.to_s.upcase.sub(/\A[^A-Z]+/, "")
          when /\AINCORRECT\b/ then false
          when /\ACORRECT\b/ then true
          end
        end
      end
    end

    # A chat model as a callable, through RubyLLM as HTM configures it
    module Chat
      class << self
        # @param spec [String] "provider/model" ("lms/google/gemma-3-4b")
        # @return [Array(Symbol, String)] provider and model
        # @raise [ArgumentError] unless it names both
        def parse(spec)
          provider, model = spec.to_s.split("/", 2)
          raise ArgumentError, "a model is named provider/model, not #{spec.inspect}" if provider.to_s.empty? || model.to_s.empty?

          [provider.to_sym, model]
        end

        # @param spec [String] "provider/model"
        # @param timeout [Integer] seconds
        # @return [Proc] takes a prompt, returns the model's reply as text
        def build(spec, timeout: 300)
          provider, model = parse(spec)
          lambda do |prompt|
            HTM.config.configure_ruby_llm(provider)
            chat = HTM::Config::Builder.ruby_llm_context(timeout).chat(model:, provider:)
            HTM::Config::Builder.extract_text(chat.ask(prompt))
          end
        end
      end
    end
  end
end
