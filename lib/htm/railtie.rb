# frozen_string_literal: true

require 'rails/railtie'

class HTM
  # Rails Railtie for automatic HTM configuration in Rails applications
  #
  # This railtie automatically configures HTM when Rails boots:
  # - Sets logger to Rails.logger
  # - Sets job backend to :active_job
  # - Configures test environment for synchronous jobs
  #
  # HTM's maintenance tasks are asgard tasks, not Rake tasks: see
  # docs/using_asgard_tasks_in_your_app.md.
  #
  # @example Rails application
  #   # HTM is automatically configured on Rails boot
  #   # No additional setup required
  #
  # @example Custom configuration
  #   # config/initializers/htm.rb
  #   HTM.configure do |config|
  #     config.embedding_model = 'custom-model'
  #     config.tag_model = 'custom-tag-model'
  #   end
  #
  class Railtie < Rails::Railtie
    railtie_name :htm

    # Configure HTM before Rails initializers run
    initializer "htm.configure" do |_app|
      HTM.configure do |config|
        # Use Rails logger
        config.logger = Rails.logger

        # Use ActiveJob for background jobs in Rails
        config.job.backend = :active_job unless Rails.env.test?

        # Use inline execution in test environment for synchronous behavior
        config.job.backend = :inline if Rails.env.test?
      end

      HTM.logger.info "HTM initialized for Rails application"
    end

    # Add middleware for connection management (if needed)
    initializer "htm.middleware" do |app|
      # Middleware can be added here if needed for connection cleanup
      # app.middleware.use HTM::Middleware
    end

    # Optionally verify database connection on boot (development only)
    config.after_initialize do
      if Rails.env.development?
        begin
          HTM::SequelConfig.establish_connection! unless HTM::SequelConfig.db
          HTM::SequelConfig.verify_extensions!
          HTM.logger.info "HTM database connection verified"
        rescue StandardError => e
          HTM.logger.warn "HTM database connection check failed: #{e.message}"
          HTM.logger.warn "Set HTM_DATABASE__URL environment variable"
        end
      end
    end
  end
end
