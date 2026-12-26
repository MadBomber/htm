# frozen_string_literal: true

require 'json'
require 'sinatra/base'
require_relative '../pubmed_graph'

# The PubMed Atlas. See app.rb.
module Atlas
  ROOT = File.expand_path('..', __dir__)

  # What the application itself writes down goes here, apart from the articles
  NAMESPACE = 'atlas'
end

require_relative 'atlas/dataset'
require_relative 'atlas/memory'
require_relative 'atlas/app'

# See app.rb
module Atlas
  module_function

  # Connects to the database and reads it
  #
  # @return [void] exits with an error when the database is not ready or empty
  def prepare!
    ExamplesHelper.require_database!
    return unless Dataset.current.articles.empty?

    abort "ERROR: #{HTM.config.actual_database_name} is empty. Fill it with: asgard examples pubmed"
  end
end
