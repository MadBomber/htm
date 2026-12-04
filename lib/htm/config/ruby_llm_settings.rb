# frozen_string_literal: true

class HTM
  class Config
    # Copies a provider's settings from HTM's config into a RubyLLM configuration
    #
    # @example
    #   RubyLLM.configure { |llm| HTM::Config::RubyLlmSettings.apply(llm, HTM.config, :openai) }
    #
    module RubyLlmSettings
      # provider => { RubyLLM option => HTM::Config reader (Symbol) or value builder (Proc) }
      OPTIONS = {
        openai: { openai_api_key: :openai_api_key, openai_organization_id: :openai_organization,
                  openai_project_id: :openai_project },
        anthropic: { anthropic_api_key: :anthropic_api_key },
        gemini: { gemini_api_key: :gemini_api_key },
        azure: { azure_api_key: :azure_api_key, azure_api_base: :azure_endpoint, azure_api_version: :azure_api_version },
        lms: { lms_api_base: ->(config) { Config.openai_api_base(config.lms_url) }, lms_api_key: :lms_api_key },
        apfel: { apfel_api_base: ->(config) { config.apfel_url&.then { Config.openai_api_base(it) } } },
        huggingface: { huggingface_api_key: :huggingface_api_key },
        openrouter: { openrouter_api_key: :openrouter_api_key },
        bedrock: { bedrock_api_key: :bedrock_access_key, bedrock_secret_key: :bedrock_secret_key,
                   bedrock_region: :bedrock_region },
        deepseek: { deepseek_api_key: :deepseek_api_key }
      }.freeze

      module_function

      # The RubyLLM options HTM has values for
      #
      # @param htm_config [HTM::Config]
      # @param provider [Symbol, String, nil]
      # @return [Hash{Symbol => Object}] RubyLLM option => value (unset values left out)
      #
      def values(htm_config, provider)
        OPTIONS.fetch(provider.to_s.to_sym, {}).each_with_object({}) do |(option, source), values|
          value = source.to_proc.call(htm_config)
          values[option] = value if value
        end
      end

      # Set a provider's options on a RubyLLM configuration, skipping any
      # option the installed RubyLLM does not declare
      #
      # @param llm_config [RubyLLM::Configuration]
      # @param htm_config [HTM::Config]
      # @param provider [Symbol, String, nil]
      # @return [void]
      #
      def apply(llm_config, htm_config, provider)
        declared = llm_config.class.options
        values(htm_config, provider).each do |option, value|
          llm_config.public_send(:"#{option}=", value) if declared.include?(option)
        end
      end
    end
  end
end
