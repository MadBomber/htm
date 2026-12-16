# frozen_string_literal: true

require "digest"
require "json"
require_relative "adapters"

class HTM
  module Bench
    module Adapters
      # LoCoMo (Maharana et al., "Evaluating Very Long-Term Conversational
      # Memory of LLM Agents", ACL 2024): ten long two-person conversations
      # with annotated questions.
      #
      # LICENCE: the data is released under Creative Commons
      # Attribution-NonCommercial 4.0 (CC BY-NC 4.0;
      # https://github.com/snap-research/locomo/blob/main/LICENSE.txt). Use
      # it for non-commercial purposes only, and credit the authors. It is
      # never copied into this repository: `asgard bench fetch` downloads
      # data/locomo10.json from https://github.com/snap-research/locomo
      # when it is needed (see Dataset).
      #
      # Each conversation is its own corpus, ingested on its own, and its
      # questions' subset is its sample_id. The path names the file, and
      # after a "#" the conversations to run, comma-separated
      # (locomo10.json#conv-26,conv-30); without one, every conversation.
      #
      # The mapping:
      # - a session's turns start at its session_N_date_time, one minute apart
      # - a turn that shares a photo gets the photo's caption in brackets
      # - a turn whose content repeats an earlier one is left out (HTM stores
      #   one node per content), and evidence naming it names the earlier one
      # - categories: 1 (multi-hop) multi_session, 2 temporal, 3 open_domain,
      #   4 single_fact, 5 (adversarial) abstention, without evidence
      # - evidence is the dialog ids ("D3:12") found in the annotation;
      #   ids the conversation does not have are dropped, and a question left
      #   with no evidence is left out
      # - every question is asked the day after the last session, with no
      #   time phrase (the questions ask about dates rather than within them)
      class Locomo
        CATEGORIES = { 1 => "multi_session", 2 => "temporal", 3 => "open_domain", 4 => "single_fact", 5 => "abstention" }.freeze
        LICENCE = "CC BY-NC 4.0 (non-commercial use only): https://github.com/snap-research/locomo/blob/main/LICENSE.txt"
        NOT_MENTIONED = "Not mentioned in the conversation"
        DATE_TIME = /(?<hour>\d{1,2}):(?<minute>\d{2})\s*(?<half>am|pm)\s+on\s+(?<day>\d{1,2})\s+(?<month>[A-Za-z]+),?\s+(?<year>\d{4})/i
        DIALOG_ID = /D\d+:\d+/

        # @param path [String] "locomo10.json", or "locomo10.json#ID,ID..." for
        #   some of its conversations
        # @return [Array<Corpus>] one per conversation, in the order named
        #   (the file's order without a "#"), each validated
        # @raise [ArgumentError] for a conversation the file does not have
        def load(path)
          file, wanted = path.split("#", 2)
          source = File.read(file)
          samples = JSON.parse(source).to_h { [it["sample_id"], it] }
          ids = wanted.to_s.split(",").map(&:strip).reject(&:empty?)
          unknown = ids - samples.keys
          raise ArgumentError, "#{file} has no conversation #{unknown.join(', ')}; it has #{samples.keys.join(', ')}" if unknown.any?

          fingerprint = Digest::SHA256.hexdigest(source)
          (ids.empty? ? samples.values : samples.values_at(*ids)).map { build(it, fingerprint:) }
        end

        # @param sample [Hash] one entry of locomo10.json
        # @param fingerprint [String] SHA-256 of the file
        # @return [Corpus] validated
        def build(sample, fingerprint:)
          conversation = sample.fetch("conversation")
          sessions, aliases = sessions(conversation)
          known = sessions.flat_map(&:turns).to_set(&:id)
          id = sample.fetch("sample_id")
          questions = sample.fetch("qa").each_with_index.filter_map do |qa, index|
            question(qa, "#{id}/q#{index + 1}", id, aliases:, known:, sessions:)
          end
          people = conversation.values_at("speaker_a", "speaker_b").compact.uniq.map { { "name" => it, "type" => "person" } }
          Corpus.new(name: "locomo-#{id}", version: "locomo10", description: "LoCoMo, #{LICENCE}", taxonomy: {},
                     sessions:, questions:, fingerprint:, entities: people,
                     left_out: sample.fetch("qa").size - questions.size).validate!
        end

        # @param conversation [Hash]
        # @return [Array(Array<Session>, Hash{String => String})] the sessions
        #   in order, and dialog id => the id of the earlier turn with the same content
        def sessions(conversation)
          seen = {}
          aliases = {}
          numbers = conversation.keys.filter_map { it[/\Asession_(\d+)\z/, 1]&.to_i }.sort
          sessions = numbers.map do |number|
            start = moment(conversation.fetch("session_#{number}_date_time"))
            turns = conversation.fetch("session_#{number}").each_with_index.filter_map do |data, index|
              turn = Turn.new(id: data.fetch("dia_id"), session_id: "session_#{number}", speaker: data.fetch("speaker"),
                              time: start + (index * 60), text: text(data))
              if (earlier = seen[turn.content])
                aliases[turn.id] = earlier
                next
              end

              seen[turn.content] = turn.id
              turn
            end
            Session.new(id: "session_#{number}", turns:)
          end
          [sessions, aliases]
        end

        # @param qa [Hash] "question", "answer" (or "adversarial_answer"), "evidence", "category"
        # @param id [String]
        # @param conversation [String] its sample_id: the question's subset
        # @param aliases [Hash{String => String}]
        # @param known [Set<String>] the turn ids
        # @param sessions [Array<Session>]
        # @return [Question, nil] nil when it has no evidence the conversation holds
        def question(qa, id, conversation, aliases:, known:, sessions:)
          kind = CATEGORIES.fetch(qa.fetch("category"))
          abstention = kind == "abstention"
          evidence = abstention ? [] : evidence(qa["evidence"], aliases, known)
          return nil if !abstention && evidence.empty?

          Question.new(id:, kind:, subset: conversation, text: qa.fetch("question"),
                       reference_date: sessions.last.turns.last.time.to_date + 1,
                       time_phrase: nil, answer: abstention ? NOT_MENTIONED : qa.fetch("answer").to_s, evidence:)
        end

        # @param annotations [Array<String>, nil] as the file has them ("D8:6; D9:17" happens)
        # @param aliases [Hash{String => String}]
        # @param known [Set<String>]
        # @return [Array<String>] the turn ids, each once
        def evidence(annotations, aliases, known)
          Array(annotations).flat_map { it.to_s.scan(DIALOG_ID) }.map { aliases.fetch(it, it) }.select { known.include?(it) }.uniq
        end

        # @param data [Hash] a turn: "text" and maybe "blip_caption"
        # @return [String]
        def text(data)
          caption = data["blip_caption"]
          caption ? "#{data.fetch('text')} [shares a photo: #{caption}]" : data.fetch("text")
        end

        # @param value [String] "1:56 pm on 8 May, 2023"
        # @return [Time] UTC
        # @raise [ArgumentError] for any other form
        def moment(value)
          match = DATE_TIME.match(value.to_s) or raise ArgumentError, "unknown LoCoMo date: #{value.inspect}"
          hour = (match[:hour].to_i % 12) + (match[:half].casecmp?("pm") ? 12 : 0)
          Time.utc(match[:year].to_i, Date::MONTHNAMES.index(match[:month].capitalize), match[:day].to_i, hour, match[:minute].to_i)
        end
      end

      register(:locomo, Locomo.new)
    end
  end
end
