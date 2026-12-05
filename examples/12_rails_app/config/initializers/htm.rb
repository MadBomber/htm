# frozen_string_literal: true

# Configure HTM for the Rails chatbot app
HTM.configure do |config|
  # Use the examples database, which holds the knowledge base. HTM checks
  # that the name matches its environment, so run with HTM_ENV=examples
  # (set in this app's .envrc).
  config.database.url = ENV.fetch('HTM_CHATBOT_DATABASE_URL', 'postgresql://localhost:5432/htm_examples')

  # Use fiber-based async jobs for better responsiveness
  config.job.backend = :fiber
end

Rails.logger.info "HTM initialized for Rails application"
Rails.logger.info "HTM database: #{HTM.configuration.database_url}"
