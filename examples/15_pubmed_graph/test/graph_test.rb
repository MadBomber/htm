# frozen_string_literal: true

require_relative 'test_helper'
require_relative '../lib/atlas/routes/graph'
require 'open3'

# What the server sends of the graph, and the page to take away
class AtlasGraphTest < Minitest::Test
  include Rack::Test::Methods

  def graph   = @graph ||= AtlasTestRows.dataset.graph
  def columns = Atlas::Export.columns(graph)

  # The route alone, with the rows of the test for data
  def app
    data = AtlasTestRows.dataset
    Class.new(Sinatra::Base) do
      set :environment, :test
      helpers do
        define_method(:data) { data }
        def json(value) = JSON.generate(value)
      end
      register Atlas::Routes::Graph
    end
  end

  def test_there_is_one_id_label_and_topic_for_each_point
    size = graph[:points].size

    assert_equal [size] * 3, columns.values_at(:ids, :labels, :membership).map(&:size)
    assert_equal size, columns[:kinds].sum(&:last)
  end

  def test_columns_of_a_kind_are_in_the_order_of_its_points
    assert_equal %w[disease chemical gene], columns[:types]
    assert_equal [['blood cancer'], [], []], columns[:aliases]
    assert_equal %w[2024-03-01 2020-01-02], columns[:dates]
  end

  def test_abstracts_are_not_sent
    refute_includes JSON.generate(columns), 'Abstract of'
  end

  def test_runs
    assert_equal [['a', 2], ['b', 1], ['a', 1]], Atlas::Export.runs(%w[a a b a])
    assert_empty Atlas::Export.runs([])
  end

  def test_the_page_has_the_data_and_the_name_of_the_database
    page = Atlas::Export.page(graph, database: 'somewhere', template: "<script>#{PubmedGraph::PLACEHOLDER}</script>")

    assert_equal 'somewhere', JSON.parse(page[%r{<script>(.*)</script>}, 1])['database']
    refute graph.key?(:database), 'the kept graph is not changed'
  end

  def test_the_view_gets_json
    get '/api/graph'

    assert_predicate last_response, :ok?
    assert_equal %w[aliases clusters dates ids kinds labels layers membership types weights], JSON.parse(last_response.body).keys.sort
  end

  def test_the_page_is_a_download
    get '/export/graph.html'

    assert_predicate last_response, :ok?
    assert_match(/\Aattachment; filename="pubmed_graph.html"/, last_response['content-disposition'])
    refute_includes last_response.body, PubmedGraph::PLACEHOLDER
  end

  def test_the_scripts
    skip 'node is not installed' unless system('node', '--version', out: File::NULL, err: File::NULL)

    output, status = Open3.capture2e('node', '--no-warnings', '--test', File.join(__dir__, 'graph_test.mjs'))

    assert_predicate status, :success?, output
  end
end
