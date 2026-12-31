# frozen_string_literal: true

require_relative 'test_helper'

# What the server refuses, whatever the view
class AppTest < Minitest::Test
  include Rack::Test::Methods

  def app = Atlas::App

  def error = JSON.parse(last_response.body)['error']

  def test_a_write_from_another_site_is_refused
    post '/api/reload', nil, 'HTTP_ORIGIN' => 'http://evil.example'

    assert_equal 403, last_response.status
  end

  def test_a_number_no_id_can_have_is_not_found
    get '/api/articles/12345678901234567890'

    assert_equal 404, last_response.status
    assert_match(/number/, error)
  end

  def test_a_body_that_is_too_long_is_refused
    post '/api/search', "{\"q\":\"#{'a' * Atlas::App::LARGEST_BODY}\"}", 'CONTENT_TYPE' => 'application/json'

    assert_equal 413, last_response.status
  end

  def test_only_vegas_own_files_are_served_from_vendor
    get '/vendor/..%2F..%2FGemfile'

    assert_equal 404, last_response.status
  end

  # The test environment lets rack-test's host in, so this asks a server started as the user starts it
  def test_another_name_for_this_machine_is_refused_in_production
    script = "require './boot'; require './lib/atlas'; require 'rack/mock'; " \
             "print %w[evil.example 127.0.0.1:4715 localhost].map { Rack::MockRequest.new(Atlas::App).get('/icon.svg', 'HTTP_HOST' => it).status }.join(',')"
    env    = { 'RACK_ENV' => 'production', 'ATLAS_ROUTES' => 'none' }

    assert_equal '403,200,200', IO.popen(env, [RbConfig.ruby, '-e', script], chdir: File.expand_path('..', __dir__), &:read)[/[\d,]+\z/]
  end
end
