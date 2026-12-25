# frozen_string_literal: true

# HTM Sinatra Integration
#
# Optional integration for using HTM with Sinatra web applications.
# This file is NOT loaded automatically - require it explicitly:
#
#   require 'htm'
#   require 'htm/integrations/sinatra'
#
# Provides:
# - HTM::Sinatra::Helpers - Request helpers (init_htm, htm, remember, recall)
# - HTM::Sinatra::Middleware - Connection pool management
# - Sinatra::Base.register_htm - One-line setup
#

require 'sinatra/base'

class HTM
  # Sinatra helpers for HTM integration
  #
  # Provides convenient helper methods for using HTM in Sinatra applications.
  #
  # @example Basic usage
  #   require 'htm/integrations/sinatra'
  #
  #   class MyApp < Sinatra::Base
  #     register_htm
  #
  #     before do
  #       init_htm(robot_name: session[:user_id] || 'guest')
  #     end
  #
  #     post '/remember' do
  #       node_id = remember(params[:content])
  #       json status: 'ok', node_id: node_id
  #     end
  #
  #     get '/recall' do
  #       memories = recall(params[:topic], limit: 10)
  #       json memories: memories
  #     end
  #   end
  #
  module Sinatra
    # Request helpers mixed into a Sinatra app by register_htm: one HTM
    # instance per request, plus remember/recall shortcuts and a JSON helper
    module Helpers
      # Initialize HTM instance for current request
      #
      # @param robot_name [String] Robot identifier (typically user/session ID)
      # @param working_memory_size [Integer] Token limit for working memory
      # @param namespace [String, nil] Namespace of this request's memory (see HTM.new)
      # @param session [String, nil] Conversation this request belongs to (see HTM.new)
      # @return [HTM] HTM instance for this request
      #
      def init_htm(robot_name: 'guest', working_memory_size: 128_000, namespace: nil, session: nil)
        @htm = HTM.new(robot_name:, working_memory_size:, namespace:, session:)
      end

      # Get current HTM instance
      #
      # @return [HTM] HTM instance for this request
      # @raise [RuntimeError] If HTM not initialized (call init_htm first)
      #
      def htm
        @htm || raise("HTM not initialized. Call init_htm in a before filter.")
      end

      # Remember information (convenience method)
      #
      # @param content [String] Content to remember
      # @param options [Hash] HTM#remember options (tags, metadata, occurred_at, valid_from, ...)
      # @return [Integer] Node ID
      #
      def remember(content, **)
        htm.remember(content, **)
      end

      # Recall memories (convenience method)
      #
      # @param topic [String] Topic to search for
      # @param options [Hash] Recall options (timeframe, limit, strategy, etc.)
      # @return [Array<Hash>] Matching memories
      #
      def recall(topic, **)
        htm.recall(topic, **)
      end

      # JSON response helper
      #
      # @param data [Hash] Data to convert to JSON
      # @return [String] JSON response
      #
      def json(data)
        content_type :json
        data.to_json
      end
    end

    # Rack middleware for HTM connection management
    #
    # Ensures database connections are properly managed across requests.
    # With Sequel's fiber-safe connection pooling, this is largely automatic.
    #
    # @example Use in Sinatra app
    #   class MyApp < Sinatra::Base
    #     use HTM::Sinatra::Middleware
    #   end
    #
    class Middleware
      def initialize(app, options = {})
        @app = app
        @options = options
      end

      def call(env)
        # Ensure connection is available
        ensure_connection!

        # Process request
        status, headers, body = @app.call(env)

        # Return response
        [status, headers, body]
      end

      # Store the connection config at startup (called from register_htm)
      def self.store_config!
        # With Sequel, connection is established globally via HTM::SequelConfig
        # No additional per-request config storage needed
      end

      private

      def ensure_connection!
        # Sequel handles connection pooling automatically
        # Just verify the connection is available
        HTM::SequelConfig.establish_connection! unless HTM.db
      rescue StandardError => e
        HTM.logger.error "Failed to ensure connection: #{error_summary(e)}"
        raise
      end

      # "Class - message" for a logged error
      def error_summary(error) = "#{error.class} - #{error.message}"
    end

    # Configures HTM for a Sinatra app: the app's logger when one is given,
    # and Sidekiq for background jobs when it is loaded (threads otherwise)
    #
    # @param logger [Logger, nil] Logger HTM should write to
    def self.configure!(logger: nil)
      HTM.configure do |config|
        config.logger = logger if logger
        config.job.backend = job_backend
      end
    end

    # :sidekiq when Sidekiq is loaded, :thread otherwise
    def self.job_backend = defined?(::Sidekiq) ? :sidekiq : :thread

    # Establishes the initial connection (Sequel handles pooling automatically)
    def self.connect!
      Middleware.store_config!
      HTM::SequelConfig.establish_connection!
      HTM.logger.info "HTM database connection established"
    rescue StandardError => e
      HTM.logger.error "Failed to establish HTM database connection: #{e.message}"
      raise
    end
  end
end

# Extend Sinatra::Base with HTM registration helper
module ::Sinatra
  # Sinatra's base application class, reopened to add register_htm
  class Base
    # Register HTM with Sinatra application
    #
    # Automatically configures HTM for Sinatra apps:
    # - Adds helpers
    # - Adds middleware
    # - Configures the logger (when given) and the job backend
    #
    # @example
    #   class MyApp < Sinatra::Base
    #     set :logger, Logger.new($stdout)
    #     register_htm logger: logger
    #
    #     post '/remember' do
    #       remember(params[:content])
    #     end
    #   end
    #
    # @param logger [Logger, nil] Logger for HTM; nil leaves HTM's own
    #
    def self.register_htm(logger: nil)
      helpers HTM::Sinatra::Helpers
      use HTM::Sinatra::Middleware

      HTM::Sinatra.configure!(logger:)
      HTM::Sinatra.connect!

      HTM.logger.info "HTM registered with Sinatra application"
    end
  end
end
