# frozen_string_literal: true

require_relative '../lib/atlas/crew'

# The crew with robots that follow a script, so there is no model and no database
module CrewFakes
  PLAN   = { plan: [{ question: 'What treats leukemia?', searches: ['treats leukemia', 'exercise strength'], names: ['leukemia'], chart: false }] }.freeze
  Tokens = Data.define(:input, :output)
  Said   = Data.define(:reply)
  Chunk  = Data.define(:content)

  # Can be told to give up, as RubyLLM's chat can
  class Chat
    attr_reader :cancelled

    def cancel = @cancelled = true
  end

  # Calls the tools its script names, then says its text word by word
  class Robot
    attr_reader :name, :chat

    # @param script [Proc] gets the message; gives { tools: { name => [arguments] }, text: String, wait: Boolean }
    def initialize(name, tools, script)
      @name   = name
      @tools  = tools
      @script = script
      @chat   = Chat.new
    end

    def tokens = Tokens.new(input: 100, output: 10)

    def run(message, network:, **)
      part = @script.call(message)
      part[:tools].to_h.each { |tool, calls| calls.each { call(tool, network, **it) } }
      text = part[:text].to_s
      text.split(/(?<= )/).each { yield Chunk.new(content: it) }
      (sleep 0.01 until chat.cancelled) if part[:wait]
      sleep if part[:silent]
      raise RubyLLM::CancelledError, 'cancelled' if chat.cancelled

      Said.new(reply: text)
    end

    private

    def call(name, network, **arguments)
      tool = @tools.find { it.name == name.to_s } or raise "#{@name} has no tool #{name}"
      tool.robot ||= self
      RobotLab.with_hook_scope([RobotLab.hooks, network.hooks], nil) { tool.call(**arguments) }
    end
  end

  # Stands in for Atlas::Crew::Model
  class Model
    attr_reader :asked

    def initialize(gone: nil, **scripts)
      @gone    = gone
      @scripts = scripts
      @asked   = Hash.new { |hash, key| hash[key] = [] }
    end

    def name   = 'fake'
    def turn   = yield
    def check! = (raise Atlas::Crew::Model::Unreachable, @gone if @gone)

    def robot(name:, tools: [], **)
      script = @scripts.fetch(name.to_sym) { ->(_) { {} } }
      Robot.new(name, tools, ->(message) { @asked[name.to_sym] << message; script.call(message) })
    end
  end

  # Finds what the dataset has by its words, without a database
  class Library < Atlas::Crew::Library
    def initialize(data) = super(data, kept: nil)

    def search(query, limit: 10)
      ids = @data.articles.map(&:id) + [11, 12, 21]
      ids.filter_map { Atlas::Crew::Evidence.of(it, @data) }.select { Atlas::Crew::Text.shared(it.text, query).positive? }.first(limit)
    end

    def search_words(query, **) = search(query)
    def kept(_question) = []
    def entity(...) = nil
  end
end
