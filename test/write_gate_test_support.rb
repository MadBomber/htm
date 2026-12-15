# frozen_string_literal: true

# Shared by the write gate tests: noise samples, and values shaped like
# secrets. Every "secret" is fake and assembled here from pieces, so no
# real credential and nothing a secret scanner recognises is in the repo.
module WriteGateTestSupport
  FAKE_SECRETS = {
    'aws_access_key' => 'AKIA' + ('FAKEKEY0' * 2),
    'github_token' => 'ghp_' + ('FakeToken0' * 4),
    'gitlab_token' => 'glpat-' + ('fake-token' * 2),
    'openai_api_key' => 'sk-' + 'proj-' + ('FakeFakeFake' * 2),
    'anthropic_api_key' => 'sk-' + 'ant-' + 'api03-' + ('FakeFake' * 4),
    'slack_token' => 'xox' + 'b-' + '1234567890-fakefake',
    'stripe_secret_key' => 'sk_' + 'live_' + ('FakeFake' * 3),
    'google_api_key' => 'AI' + 'za' + ('F' * 35),
    'huggingface_token' => 'hf_' + ('Fake' * 9),
    'npm_token' => 'npm_' + ('Fake' * 9),
    'sendgrid_api_key' => 'SG.' + ('f' * 22) + '.' + ('k' * 43),
    'jwt' => 'eyJ' + 'fakeheader00' + '.' + 'eyJ' + 'fakepayload0' + '.' + 'fakesignature',
    'private_key_block' => '-----BEGIN ' + 'RSA PRIVATE KEY' + '-----',
    'connection_string_password' => 'postgres://app:' + 'n0t-a-real-pw' + '@db.example.test:5432/app'
  }.freeze

  # The part of each fake that must never be repeated outside the content
  # (for the connection string, its password)
  FAKE_SECRET_TEXT = FAKE_SECRETS.merge('connection_string_password' => 'n0t-a-real-pw').freeze

  BUNDLE_OUTPUT = <<~OUTPUT
    $ bundle install
    Fetching gem metadata from https://rubygems.org/.........
    Resolving dependencies...
    Using rake 13.2.1
    Using bundler 2.6.2
    Installing nokogiri 1.16.0 with native extensions
    Using sequel 5.87.0
    Bundle complete! 12 Gemfile dependencies, 48 gems now installed.
  OUTPUT

  RUBY_TRACE = <<~TRACE
    undefined method `name' for nil (NoMethodError)
    app/models/order.rb:42:in `customer_name'
    	from app/services/invoice.rb:17:in `block in build'
    	from app/services/invoice.rb:15:in `each'
    	from app/services/invoice.rb:15:in `build'
    	from bin/invoice.rb:8:in `<main>'
  TRACE

  PROSE = 'We pinned nokogiri to 1.16 because 1.17 breaks the ARM build. The pin lives in the Gemfile.'

  # @return [String] content holding the fake secret for +label+
  def secret_content(label) = "The staging credentials are #{FAKE_SECRETS.fetch(label)} for now."

  # Run the block with write_gate settings, on top of the mock configuration
  def with_write_gate(mode:, **settings)
    HTM.configure do |config|
      config.write_gate.mode = mode
      settings.each { |key, value| config.write_gate.public_send(:"#{key}=", value) }
    end
    yield
  ensure
    reset_htm_configuration
  end

  # Run the block with HTM logging into a String, which is returned
  def captured_log
    io = StringIO.new
    HTM.configure { |config| config.logger = Logger.new(io) }
    yield
    io.string
  end
end
