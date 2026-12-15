# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'write_gate_test_support'

# HTM::WriteGate::Secrets: which shapes are secrets, and which are not
class WriteGateSecretsTest < Minitest::Test
  include WriteGateTestSupport

  Secrets = HTM::WriteGate::Secrets

  def test_there_is_a_fake_for_every_label
    assert_equal Secrets::LABELS.sort, FAKE_SECRETS.keys.sort
  end

  FAKE_SECRETS.each_key do |label|
    define_method(:"test_finds_#{label}") do
      assert_equal [label], Secrets.labels(secret_content(label))
    end
  end

  def test_finds_the_other_key_shapes
    legacy_openai = 'sk-' + ('a1' * 24)
    fine_grained = 'github_pat_' + ('Fake_Token' * 7)
    pgp = '-----BEGIN ' + 'PGP PRIVATE KEY BLOCK' + '-----'
    plain = '-----BEGIN ' + 'PRIVATE KEY' + '-----'

    assert_equal ['openai_api_key'], Secrets.labels("key #{legacy_openai} end")
    assert_equal ['github_token'], Secrets.labels(fine_grained)
    assert_equal ['private_key_block'], Secrets.labels(pgp)
    assert_equal ['private_key_block'], Secrets.labels(plain)
  end

  def test_reports_every_label_once_in_a_fixed_order
    text = [FAKE_SECRETS['jwt'], FAKE_SECRETS['aws_access_key'], FAKE_SECRETS['aws_access_key']].join(' ')

    assert_equal %w[aws_access_key jwt], Secrets.labels(text)
  end

  def test_labels_never_include_the_secret
    FAKE_SECRETS.each_key do |label|
      refute_includes Secrets.labels(secret_content(label)).join, FAKE_SECRET_TEXT[label]
    end
  end

  def test_ordinary_text_has_no_secrets
    [
      PROSE,
      'The commit is 6af4648c1f0e4d0b9a7e5d2c3b1a09f8e7d6c5b4 and the request id 3f2b8c1e-9a4d-4f6b-8e2a-1c5d7f9b0a3e.',
      'Set OPENAI_API_KEY in the environment; keys start with sk- and are shown once.',
      'AWS access key ids start with AKIA; ours is in the vault.',
      'See https://example.com:8080/docs and http://localhost:1234/v1 for the API.',
      'Mail alice@example.com or clone git@github.com:acme/app.git',
      "A public key: -----BEGIN PUBLIC KEY-----\nMFkw\n-----END PUBLIC KEY-----",
      'The sha256 digest is e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855.'
    ].each { assert_empty Secrets.labels(it), it }
  end

  def test_a_connection_string_without_a_password_is_not_a_secret
    refute Secrets.connection_password?('postgresql://postgres@localhost:5432/htm_development')
    refute Secrets.connection_password?('redis://localhost:6379/0')
  end

  def test_a_placeholder_password_is_not_a_secret
    %w[password pass secret changeme <password> ${DB_PASSWORD} $DB_PASS {{password}} *** xxxx your_password
       [REDACTED] PASSWORD devpassword my-password].each do |placeholder|
      assert Secrets.placeholder?(placeholder), placeholder
      refute Secrets.connection_password?("postgres://user:#{placeholder}@localhost/app"), placeholder
    end
  end

  def test_a_password_that_repeats_the_user_name_is_not_a_secret
    refute Secrets.connection_password?('postgresql://postgres:postgres@localhost:5432/htm_development')
    refute Secrets.connection_password?('amqp://guest:guest@localhost')
  end

  def test_a_real_looking_password_is_not_a_placeholder
    %w[n0t-a-real-pw passw0rd-93 s3cret! hunter2].each { refute Secrets.placeholder?(it), it }
  end

  def test_a_connection_string_with_a_password_in_any_scheme
    %w[postgres mysql redis amqp mongodb+srv https].each do |scheme|
      assert Secrets.connection_password?("#{scheme}://app:" + 'n0t-a-real-pw' + '@db.example.test/app'), scheme
    end
  end

  def test_nil_has_no_secrets
    assert_empty Secrets.labels(nil)
  end
end
