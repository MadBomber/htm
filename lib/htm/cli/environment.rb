# frozen_string_literal: true

require "thor"

class HTM
  class CLI < Thor
    # The configuration environment variables, for `htm env`. Each names a
    # key in lib/htm/config/defaults.yml (test/cli_test.rb checks).
    ENVIRONMENT_HELP = <<~TEXT
      HTM configuration environment variables. Nested settings use double
      underscores (e.g., HTM_EMBEDDING__PROVIDER).

      Environment:
        HTM_ENV                       Environment name: development, test, production
                                      (priority: HTM_ENV > RAILS_ENV > RACK_ENV > 'development')

      Command line:
        HTM_ROBOT_NAME                Robot the memory commands act as (default: htm_cli)

      Database:
        HTM_DATABASE__URL             PostgreSQL connection URL (preferred)
                                      Example: postgresql://user:pass@localhost:5432/htm_development
        HTM_DATABASE__HOST            Database host (default: localhost)
        HTM_DATABASE__PORT            Database port (default: 5432)
        HTM_DATABASE__NAME            Database name
        HTM_DATABASE__USER            Database username
        HTM_DATABASE__PASSWORD        Database password
        HTM_DATABASE__SSLMODE         SSL mode (default: prefer)
        HTM_DATABASE__POOL_SIZE       Connection pool size (default: 10)

      Embedding:
        HTM_EMBEDDING__PROVIDER       Provider (default: lms)
        HTM_EMBEDDING__MODEL          Model (default: text-embedding-nomic-embed-text-v1.5)
        HTM_EMBEDDING__DIMENSIONS     Dimensions (default: 768)
        HTM_EMBEDDING__TIMEOUT        Timeout seconds (default: 120)
        HTM_EMBEDDING__MAX_DIMENSION  Max dimensions (default: 2000)

      Tag Extraction:
        HTM_TAG__PROVIDER             Provider (default: lms)
        HTM_TAG__MODEL                Model (default: google/gemma-3-4b)
        HTM_TAG__TIMEOUT              Timeout seconds (default: 180)
        HTM_TAG__MAX_DEPTH            Max hierarchy depth (default: 4)

      Proposition Extraction:
        HTM_PROPOSITION__PROVIDER     Provider (default: lms)
        HTM_PROPOSITION__MODEL        Model (default: google/gemma-3-4b)
        HTM_PROPOSITION__TIMEOUT      Timeout seconds (default: 180)
        HTM_PROPOSITION__ENABLED      Enable extraction (default: true)

      Chunking:
        HTM_CHUNKING__CHUNK_SIZE      Max chars per chunk (default: 1024)
        HTM_CHUNKING__CHUNK_OVERLAP   Chunk overlap chars (default: 64)

      Job Backend:
        HTM_JOB__BACKEND              Backend: fiber (default), thread, inline, active_job, sidekiq

      Provider API Keys:
        HTM_PROVIDERS__LMS__URL              LM Studio URL (default: http://localhost:1234/v1)
        HTM_PROVIDERS__LMS__API_KEY          LM Studio API key (only if the server requires auth)
        HTM_PROVIDERS__APFEL__URL            apfel URL (unset: the apfel gem's own base URL)
        HTM_PROVIDERS__OPENAI__API_KEY       OpenAI API key
        HTM_PROVIDERS__ANTHROPIC__API_KEY    Anthropic API key
        HTM_PROVIDERS__GEMINI__API_KEY       Google Gemini API key
        HTM_PROVIDERS__AZURE__API_KEY        Azure OpenAI API key
        HTM_PROVIDERS__AZURE__ENDPOINT       Azure OpenAI endpoint

      Other:
        HTM_LOG_LEVEL                 Log level (default: info)
        HTM_CONNECTION_TIMEOUT        Connection timeout seconds (default: 60)
        HTM_TELEMETRY_ENABLED         Enable OpenTelemetry (default: false)

    TEXT
  end
end
