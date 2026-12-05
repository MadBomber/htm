# frozen_string_literal: true

require 'ruby_llm'

# Loads RubyLLM plus the provider gems HTM depends on (lms, apfel,
# claude_code, codex, copilot) so they are registered before configuration.
HTM::Config.load_ruby_llm!

RubyLLM.configure do |config|
  # Logging - use INFO level in production, DEBUG for troubleshooting
  config.logger = Rails.logger
  config.log_level = Rails.env.development? ? Logger::INFO : Logger::WARN

  # Default chat model: CHAT_MODEL, else HTM's tag model
  config.default_model = ENV.fetch('CHAT_MODEL', HTM.config.tag_model)

  # Share of the context window a tool result or a whole request may use
  config.context_budget = { per_result: 0.25, per_request: 0.7 }

  # Cloud provider API keys
  config.openai_api_key = ENV['OPENAI_API_KEY']
  config.anthropic_api_key = ENV['ANTHROPIC_API_KEY']
  config.xai_api_key = ENV['XAI_API_KEY']

  # LM Studio (local provider) - OpenAI-compatible base URL ending in /v1.
  # Uses HTM's setting (HTM_PROVIDERS__LMS__URL, default http://localhost:1234/v1).
  config.lms_api_base = HTM::Config.openai_api_base(HTM.config.lms_url)
end

