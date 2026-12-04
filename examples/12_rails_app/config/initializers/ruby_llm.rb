# frozen_string_literal: true

require 'ruby_llm'

# Loads RubyLLM plus the provider gems HTM depends on (lms, apfel,
# claude_code, codex, copilot) so they are registered before configuration.
HTM::Config.load_ruby_llm!

RubyLLM.configure do |config|
  # Logging - use INFO level in production, DEBUG for troubleshooting
  config.logger = Rails.logger
  config.log_level = Rails.env.development? ? Logger::INFO : Logger::WARN

  # Default chat model
  config.default_model = ENV.fetch('CHAT_MODEL', 'google/gemma-3-4b')

  # Cloud provider API keys
  config.openai_api_key = ENV['OPENAI_API_KEY']
  config.anthropic_api_key = ENV['ANTHROPIC_API_KEY']
  config.xai_api_key = ENV['XAI_API_KEY']

  # LM Studio (local provider) - OpenAI-compatible base URL ending in /v1.
  # Uses HTM's setting (HTM_PROVIDERS__LMS__URL, default http://localhost:1234/v1).
  config.lms_api_base = HTM::Config.openai_api_base(HTM.config.lms_url)
end

# Include ActiveRecord support directly since railtie hook doesn't always fire correctly
Rails.application.config.to_prepare do
  require 'ruby_llm/active_record/acts_as'
  ActiveRecord::Base.include RubyLLM::ActiveRecord::ActsAs unless ActiveRecord::Base.respond_to?(:acts_as_chat)
end
