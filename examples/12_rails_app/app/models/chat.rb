# frozen_string_literal: true

class Chat < ApplicationRecord
  acts_as_chat

  # Override to_llm to pass assume_model_exists for cloud providers
  # This allows using models that may not be in RubyLLM's local registry
  def to_llm
    model_record = model_association
    api_provider = model_record.provider.to_sym

    Rails.logger.info "Chat#to_llm: provider=#{model_record.provider} -> #{api_provider}, model=#{model_record.model_id}"

    # Create fresh chat object each request to respect current provider config
    @chat = (context || RubyLLM).chat(
      model: model_record.model_id,
      provider: api_provider,
      assume_model_exists: true
    )

    @chat.reset_messages!
    messages_association.each { |msg| @chat.add_message(msg.to_llm) }
    setup_persistence_callbacks
  end
end
