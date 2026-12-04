# frozen_string_literal: true

class MessagesController < ApplicationController
  def create
    @chat = Chat.find(params[:chat_id])
    user_content = params[:content]
    provider = @chat.model&.provider || 'lms'

    # Configure provider once at request start (clean slate)
    configure_provider_cleanly(provider)

    # Retrieve context from HTM (RAG)
    context_results = fetch_htm_context(user_content)
    context_text = format_context(context_results)
    Rails.logger.info "Built context (#{context_text.length} chars): #{context_text[0..200]}..."

    # Build system prompt with HTM context
    system_prompt = build_system_prompt(context_text)

    # Ensure chat has a valid Model record
    ensure_model_record(@chat)

    # Use acts_as_chat - the chat object handles its own LLM configuration
    @chat.assume_model_exists = true
    # RubyLLM 2.x: with_instructions replaces any existing system prompt by default
    @chat.with_instructions(system_prompt)

    begin
      @chat.ask(user_content)
    rescue RubyLLM::Error => e
      handle_llm_error(@chat, user_content, e)
    end

    redirect_to chat_path(@chat)
  end

  private

  def fetch_htm_context(query)
    settings = htm_settings

    # If HTM is disabled, return empty context
    if settings[:strategy] == 'off'
      Rails.logger.info 'HTM context disabled (strategy: off)'
      return []
    end

    # Build recall options from settings
    recall_options = {
      strategy: settings[:strategy].to_sym
    }

    # Handle limit - 'all' means no limit (use a large number)
    if settings[:limit] == 'all'
      recall_options[:limit] = 10_000
    else
      recall_options[:limit] = settings[:limit].to_i
    end

    # Add tag filter if specified
    recall_options[:tags] = settings[:tag_filter] if settings[:tag_filter].present?

    # Add metadata filter for propositions if enabled
    if settings[:propositions]
      # Include both regular nodes and proposition nodes
      Rails.logger.info 'Including proposition nodes in HTM context'
    elsif settings[:tags_only]
      # Only search by tags, not content
      Rails.logger.info 'Using tags-only search mode'
    end

    results = htm.recall(query, **recall_options)
    limit_display = settings[:limit] == 'all' ? 'all' : settings[:limit]
    Rails.logger.info "HTM recall (#{settings[:strategy]}, limit: #{limit_display}) returned #{results.size} results"
    results
  rescue StandardError => e
    Rails.logger.warn "HTM recall failed: #{e.class}: #{e.message}"
    []
  end

  def htm_settings
    defaults = {
      strategy: 'hybrid',
      limit: 5,
      propositions: false,
      tags_only: false,
      tag_filter: nil
    }
    stored = session[:htm_settings] || {}
    defaults.merge(stored.symbolize_keys)
  end

  def format_context(results)
    return 'No relevant context found.' if results.empty?

    results.map.with_index do |r, i|
      content = case r
                when String then r
                when Hash then r[:content] || r['content']
                else r.respond_to?(:content) ? r.content : r.to_s
                end
      "[#{i + 1}] #{content&.truncate(500)}"
    end.join("\n\n")
  end

  def build_system_prompt(context)
    settings = htm_settings

    if settings[:strategy] == 'off'
      <<~PROMPT
        You are a helpful assistant.
        Answer questions based on your training knowledge.
      PROMPT
    else
      <<~PROMPT
        You are a helpful assistant with access to a knowledge base.

        Use the following context from the knowledge base to answer questions.
        If the context doesn't contain relevant information, acknowledge that
        and provide your best answer based on your training.

        === Knowledge Base Context ===
        #{context}
        === End Context ===
      PROMPT
    end
  end

  def ensure_model_record(chat)
    stored_value = chat[:model_id]

    # Already a valid Model record ID
    if stored_value.to_s =~ /^\d+$/
      return if Model.exists?(id: stored_value)
    end

    # Create Model record from string name
    model_name = stored_value.presence || ENV.fetch('CHAT_MODEL', 'google/gemma-3-4b')
    model = Model.find_or_create_by!(model_id: model_name, provider: 'lms') do |m|
      m.name = model_name
    end

    chat.update_column(:model_id, model.id)
    chat.reload
  end

  def handle_llm_error(chat, user_content, error)
    chat.messages.create!(role: 'user', content: user_content)
    chat.messages.create!(
      role: 'assistant',
      content: "**Error from #{chat.model&.provider || 'provider'}:** #{error.message}"
    )
    Rails.logger.error "LLM Error: #{error.class}: #{error.message}"
    Rails.logger.error error.backtrace.first(5).join("\n")
  end

  # Configure provider with a clean slate - no residual config from previous requests
  def configure_provider_cleanly(provider)
    Rails.logger.info "=== Configuring provider: #{provider} ==="

    case provider
    when 'lms'
      configure_lms
    when 'gpustack'
      configure_gpustack
    else
      configure_cloud_provider(provider)
    end
  end

  # LM Studio has its own RubyLLM provider (:lms), so it no longer borrows
  # the OpenAI settings. HTM.config.lms_url comes from HTM_PROVIDERS__LMS__URL.
  def configure_lms
    base_url = HTM::Config.openai_api_base(HTM.config.lms_url)
    RubyLLM.config.lms_api_base = base_url
    Rails.logger.info "  LM Studio API: #{base_url}"
  end

  def configure_gpustack
    base_url = ENV.fetch('GPUSTACK_API_BASE', 'http://localhost:8080')
    RubyLLM.config.gpustack_api_base = base_url
    Rails.logger.info "  GPUStack API: #{base_url}"
  end

  def configure_cloud_provider(provider)
    provider_class = RubyLLM.providers.find { |p| p.slug == provider }
    return unless provider_class

    provider_class.configuration_requirements.each do |config_key|
      env_var = config_key.to_s.upcase
      if ENV[env_var].present?
        RubyLLM.config.send("#{config_key}=", ENV[env_var])
        Rails.logger.info "  Set #{config_key} from #{env_var}"
      end
    end
  end
end
