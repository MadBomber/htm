# frozen_string_literal: true

class HTM
  module WriteGate
    # Secrets in content, by label. Only specific, well-known shapes: a
    # provider's key prefix, a token format, a private key block, a
    # connection string with a password. There is no "long random string"
    # rule, because a hash, a UUID or a base64 image would trip it.
    #
    # Only the label of a match ever leaves this module, never the match.
    #
    # @example
    #   HTM::WriteGate::Secrets.labels(text)  # => ["aws_access_key"]
    #
    module Secrets
      # label => the shape of that secret
      PATTERNS = {
        'aws_access_key' => /\b(?:AKIA|ASIA)[0-9A-Z]{16}\b/,
        'github_token' => /\b(?:gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{60,})\b/,
        'gitlab_token' => /\bglpat-[A-Za-z0-9_-]{20,}/,
        'openai_api_key' => /\bsk-(?:(?:proj|svcacct|admin)-[A-Za-z0-9_-]{20,}|[A-Za-z0-9]{20}T3BlbkFJ[A-Za-z0-9]{20}|[A-Za-z0-9]{48}\b)/,
        'anthropic_api_key' => /\bsk-ant-[A-Za-z0-9_-]{20,}/,
        'slack_token' => /\bxox[abeoprs]-[A-Za-z0-9-]{10,}/,
        'stripe_secret_key' => /\b[sr]k_live_[A-Za-z0-9]{16,}/,
        'google_api_key' => /\bAIza[0-9A-Za-z_-]{35}(?![0-9A-Za-z_-])/,
        'huggingface_token' => /\bhf_[A-Za-z0-9]{30,}\b/,
        'npm_token' => /\bnpm_[A-Za-z0-9]{36}\b/,
        'sendgrid_api_key' => /\bSG\.[A-Za-z0-9_-]{22}\.[A-Za-z0-9_-]{43}(?![A-Za-z0-9_-])/,
        'jwt' => /\beyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,}/,
        'private_key_block' => /-----BEGIN (?:[A-Z0-9]+ )*PRIVATE KEY(?: BLOCK)?-----/
      }.freeze

      # The label of a URL that carries a password
      CONNECTION_STRING = 'connection_string_password'

      # scheme://user:password@host, capturing the user and the password
      CONNECTION_PATTERN = %r{\b[a-z][a-z0-9+.-]*://([^\s:/@]+):([^\s@/]+)@[^\s/@]}i

      # Passwords that documentation writes in place of a real one
      PLACEHOLDER = /\A(?:
        [a-z_-]*password[a-z_-]* | pass(?:wd)? | pw | pwd | secret | changeme | example | redacted |
        (?:your|my)[-_]?\w* | x{3,} | \*+ | \.{3,} |
        <[^>]*> | \[[^\]]*\] | \$\{?\w+\}? | %\{\w+\} | \{\{?\s*\w+\s*\}?\} | \#\{[^}]*\}
      )\z/xi

      # Every label this module can report
      LABELS = [*PATTERNS.keys, CONNECTION_STRING].freeze

      module_function

      # @param text [String]
      # @return [Array<String>] the labels of the secrets found, in LABELS order; never the secrets
      def labels(text)
        text = text.to_s
        found = PATTERNS.select { |_, pattern| text.match?(pattern) }.keys
        connection_password?(text) ? found << CONNECTION_STRING : found
      end

      # @param text [String]
      # @return [Boolean] whether a URL in the text carries a password that is not a
      #   placeholder, nor the user name again (postgres:postgres, guest:guest)
      def connection_password?(text)
        text.to_s.scan(CONNECTION_PATTERN).any? { |user, password| user != password && !placeholder?(password) }
      end

      # @param password [String] the password part of a URL
      # @return [Boolean] whether it stands in for a password ("password", "devpassword", "<secret>", "${DB_PASS}")
      def placeholder?(password) = password.to_s.match?(PLACEHOLDER)
    end
  end
end
