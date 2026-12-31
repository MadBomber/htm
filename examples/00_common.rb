# frozen_string_literal: true

# The model setups the examples can run with. examples_helper requires this
# file after loading HTM and applies the chosen setup, so every example that
# requires examples_helper uses it, and so do 00_lms_setup.rb and
# 00_cc_setup.rb, which get the chosen models ready.
#
# Choose a setup (the first one given wins):
#
#   ruby examples/01_basic_usage.rb --models claude_code    # one run
#   EXAMPLES_MODELS=claude_code ruby examples/01_basic_usage.rb
#   ExampleModels::DEFAULT below                            # every run
#
# Setups:
#
#   config       HTM's own configuration (config files and HTM_* variables), unchanged
#   lms          everything in LM Studio, HTM's shipped models
#   qwen         as lms, with tags, propositions and entities by Qwen 4 35B
#   claude_code  tags, propositions and entities through the Claude Code CLI;
#                embeddings and the robot teams stay in LM Studio
#
# The claude_code provider is chat only, so it cannot make embeddings, and
# it does not accept RubyLLM tools, which the robot teams need. Those two
# roles stay in LM Studio in every setup.
#
# Get a setup's models ready first:
#
#   ruby examples/00_lms_setup.rb --models lms
#   ruby examples/00_cc_setup.rb  --models claude_code   # also needs LM Studio for embeddings

# Model setups for the examples: which provider and model each HTM role uses
module ExampleModels
  # The setup used when neither --models nor EXAMPLES_MODELS names one
  DEFAULT = 'config'

  # The environment variable that names a setup
  ENV_VAR = 'EXAMPLES_MODELS'

  LMS_EMBEDDING = { provider: :lms, model: 'text-embedding-nomic-embed-text-v1.5' }.freeze
  LMS_CHAT = { provider: :lms, model: 'google/gemma-3-4b' }.freeze
  LMS_QWEN = { provider: :lms, model: 'qwen4-35b-a3b-mlx' }.freeze
  # The robot teams need a model that makes tool calls
  LMS_TOOLS = { provider: :lms, model: 'openai/gpt-oss-20b' }.freeze
  CLAUDE_HAIKU = { provider: :claude_code, model: 'claude-haiku-5-5' }.freeze

  # Setup name => { role => { provider:, model: } }. A role left out keeps
  # what HTM is configured with.
  SETUPS = {
    'config' => {}.freeze,
    'lms' => {
      embedding: LMS_EMBEDDING, tag: LMS_CHAT, proposition: LMS_CHAT, entity: LMS_CHAT, robots: LMS_TOOLS
    }.freeze,
    'qwen' => {
      embedding: LMS_EMBEDDING, tag: LMS_QWEN, proposition: LMS_QWEN, entity: LMS_QWEN, robots: LMS_TOOLS
    }.freeze,
    'claude_code' => {
      embedding: LMS_EMBEDDING, tag: CLAUDE_HAIKU, proposition: CLAUDE_HAIKU, entity: CLAUDE_HAIKU, robots: LMS_TOOLS
    }.freeze
  }.freeze

  module_function

  # The setup asked for, removing --models NAME (or --models=NAME) from
  # +argv+ so an example's own option parser never sees it
  #
  # @param argv [Array<String>] changed in place
  # @param env [Hash{String => String}]
  # @return [String] a setup name, not yet checked
  def selected(argv = ARGV, env = ENV)
    from_args(argv) || env[ENV_VAR] || DEFAULT
  end

  # @param argv [Array<String>] changed in place
  # @return [String, nil] the value of --models, removed with it
  def from_args(argv)
    index = argv.index { it == '--models' || it.start_with?('--models=') }
    return unless index

    flag = argv.delete_at(index)
    flag.include?('=') ? flag.split('=', 2).last : argv.delete_at(index)
  end

  # @param name [String]
  # @return [Hash{Symbol => Hash}] the roles the setup sets
  # @raise [ArgumentError] for a setup that does not exist
  def roles(name)
    SETUPS.fetch(name) { raise ArgumentError, "unknown model setup #{name.inspect}; choose one of #{SETUPS.keys.join(', ')}" }
  end

  # Sets the provider and model of each role the setup names
  #
  # @param config [HTM::Config]
  # @param name [String]
  # @return [void]
  def apply(config, name)
    roles(name).each do |role, choice|
      section = config.public_send(role)
      section.provider = choice.fetch(:provider)
      section.model = choice.fetch(:model)
    end
  end

  # @param name [String]
  # @return [String] one line naming the setup and its chat models
  def describe(name)
    chosen = roles(name)
    return "#{name} (HTM's configuration)" if chosen.empty?

    "#{name} (#{chosen.map { |role, choice| "#{role}: #{choice[:provider]}/#{choice[:model]}" }.join(', ')})"
  end

  # The models +provider+ serves, with the roles that use each
  #
  # @param roles [Array<Symbol>]
  # @param provider [String]
  # @yieldparam role [Symbol]
  # @yieldreturn [Array(String, String)] the role's provider and model
  # @return [Hash{String => Array<Symbol>}] model => roles
  def wanted(roles, provider:)
    roles.each_with_object({}) do |role, models|
      role_provider, model = yield(role)
      (models[model] ||= []) << role if role_provider.to_s == provider && model
    end
  end

  # Asks a yes/no question on the terminal
  #
  # @param assume_yes [Boolean] true answers yes without asking
  # @return [Boolean] false when there is no terminal to ask on
  def confirmed?(question, assume_yes: false, input: $stdin)
    return true if assume_yes
    return false unless input.tty?

    print "#{question} (y/N) "
    %w[y yes].include?(input.gets.to_s.strip.downcase)
  end
end
