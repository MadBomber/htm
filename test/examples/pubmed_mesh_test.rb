# frozen_string_literal: true

require_relative '../test_helper'
require 'webmock'
require_relative '../../examples/14_pubmed_rss/pubmed_mesh'

# Reading MeSH headings from PubMed records, without the network
class PubmedMeshTest < Minitest::Test
  include WebMock::API

  XML = <<~XML
    <PubmedArticleSet>
      <PubmedArticle><MedlineCitation>
        <PMID Version="1">1</PMID>
        <CommentsCorrectionsList><CommentsCorrections><PMID>99</PMID></CommentsCorrections></CommentsCorrectionsList>
        <MeshHeadingList>
          <MeshHeading><DescriptorName UI="D006801">Humans</DescriptorName></MeshHeading>
          <MeshHeading><DescriptorName UI="D004314">Down Syndrome</DescriptorName><QualifierName UI="Q000235">genetics</QualifierName></MeshHeading>
        </MeshHeadingList>
      </MedlineCitation></PubmedArticle>
      <PubmedArticle><MedlineCitation><PMID>2</PMID></MedlineCitation></PubmedArticle>
    </PubmedArticleSet>
  XML

  # Only for these tests: WebMock stops every other connection too
  def setup = WebMock.enable!

  def teardown
    WebMock.reset!
    WebMock.disable!
  end

  def test_parse_gives_the_heading_identifiers_of_each_article
    assert_equal({ '1' => %w[D006801 D004314], '2' => [] }, PubmedMesh.parse(XML))
  end

  def test_fetch_posts_the_pmids_and_nothing_about_the_user
    request = stub_request(:post, PubmedMesh::URL.to_s)
              .with(body: { 'db' => 'pubmed', 'retmode' => 'xml', 'id' => '1,2' }).to_return(body: XML)

    assert_equal XML, PubmedMesh.fetch(%w[1 2])
    assert_equal 1, WebMock::RequestRegistry.instance.times_executed(request)
  end

  def test_a_refused_request_is_one_of_the_errors_the_demo_reports
    stub_request(:post, PubmedMesh::URL.to_s).to_return(status: 429)

    assert_raises(*PubmedMesh::ERRORS) { PubmedMesh.fetch(%w[1]) }
  end
end

# Tagging stored articles, with a cut of MeSH in the test database
class PubmedMeshTaggingTest < Minitest::Test
  FIXTURES = File.expand_path('../fixtures', __dir__)
  MARK     = { 'source' => 'pubmed_mesh_test' }.freeze
  MESH     = 'mesh_test'

  def setup
    skip_without_database
    configure_htm_with_mocks
    HTM::DomainImport.run(:mesh, "#{FIXTURES}/standards/mesh_desc2026_cut.xml", as: :vocabulary, name: MESH)
    HTM.configure do |config|
      config.domain.path = "#{FIXTURES}/annotations"
      config.domain.profiles = %w[papers] # stops Humans
    end
    htm = HTM.new(robot_name: 'PubMed Mesh Test')
    @first, @second = %w[1 2].map do |pmid|
      HTM::Models::Node[htm.remember("invented article #{pmid}", metadata: { **MARK, 'pmid' => pmid })]
    end
  end

  def teardown
    return unless database_available? && @first

    HTM::Models::Node.dataset.unfiltered.where(id: [@first.id, @second.id]).delete
    HTM::Models::Tag.where(vocabulary_term_id: HTM::Models::VocabularyTerm.of(MESH).select(:id)).delete
    HTM::Vocabulary.remove(MESH)
    reset_htm_configuration
  end

  def test_a_tag_is_linked_to_its_term_and_stopped_headings_are_left_out
    assert_equal 1, PubmedMesh.tag(@first, %w[D006801 D004314 D999999], MESH)
    assert_equal ['Down Syndrome'], mesh_labels(@first)
  end

  def test_an_article_without_headings_stays_waiting_and_a_tagged_one_does_not
    asked  = []
    reader = lambda do |pmids|
      asked << pmids
      PubmedMeshTest::XML
    end

    assert_equal [1], PubmedMesh.tag_all(PubmedMesh.untagged(MARK, MESH), MESH, reader:)
    assert_equal [%w[1 2]], asked
    assert_equal [@second.id], PubmedMesh.untagged(MARK, MESH).map(&:id)
  end

  def test_imported_says_whether_the_vocabulary_is_there
    assert PubmedMesh.imported?(MESH)
    refute PubmedMesh.imported?('nonesuch')
  end

  private

  def mesh_labels(node)
    HTM::Models::VocabularyTerm.of(MESH).where(id: node.tags_dataset.select(:vocabulary_term_id)).select_map(:label)
  end
end
