# frozen_string_literal: true

require 'net/http'
require 'rexml/document'
require 'uri'

# Tags the stored articles with the MeSH headings that PubMed's indexers gave
# them. The RSS feed does not have the headings, so they are asked for by PMID.
# A new article often has none for some weeks: it is asked about again in
# later runs, until it has a tag.
#
# fetch and parse need neither HTM nor a database.
module PubmedMesh
  URL = URI('https://eutils.ncbi.nlm.nih.gov/entrez/eutils/efetch.fcgi')

  # The name the vocabulary is imported under
  VOCABULARY = 'mesh'

  # PMIDs asked for with one request
  BATCH = 200

  # Seconds to wait for PubMed to connect, and to send more of the records
  TIMEOUT = 60

  # What keeps the headings from being read; the articles are asked about in the next run
  ERRORS = [Net::HTTPExceptions, Net::ProtocolError, SocketError, SystemCallError, Timeout::Error, IOError,
            OpenSSL::SSL::SSLError, REXML::ParseException].freeze

  module_function

  # @param pmids [Array<String>]
  # @return [String] the articles' PubMed records, as XML
  # @raise [*ERRORS]
  def fetch(pmids)
    request = Net::HTTP::Post.new(URL)
    request.set_form_data(db: 'pubmed', retmode: 'xml', id: pmids.join(','))
    options = { use_ssl: true, open_timeout: TIMEOUT, read_timeout: TIMEOUT }
    Net::HTTP.start(URL.host, URL.port, **options) { it.request(request) }.tap(&:value).body
  end

  # @param xml [String]
  # @return [Hash{String => Array<String>}] PMID => identifiers of its headings ("D004314")
  # @raise [REXML::ParseException] when +xml+ is not XML
  def parse(xml)
    REXML::Document.new(xml).get_elements('/PubmedArticleSet/PubmedArticle/MedlineCitation').to_h do |citation|
      headings = citation.get_elements('MeshHeadingList/MeshHeading/DescriptorName')
      [citation.elements['PMID'].text, headings.map { it.attributes['UI'] }]
    end
  end

  # @param vocabulary [String]
  # @return [Boolean] whether the vocabulary has been imported
  def imported?(vocabulary = VOCABULARY) = HTM::Models::VocabularyTerm.of(vocabulary).any?

  # The articles without a tag of the vocabulary
  #
  # @param mark [Hash] metadata that marks the articles
  # @param vocabulary [String]
  # @return [Array<HTM::Models::Node>]
  def untagged(mark, vocabulary = VOCABULARY)
    terms  = HTM::Models::VocabularyTerm.of(vocabulary).select(:id)
    tags   = HTM::Models::Tag.where(vocabulary_term_id: terms).select(:id)
    tagged = HTM::Models::NodeTag.where(tag_id: tags).select(:node_id)
    HTM::Models::Node.where(Sequel.lit('metadata @> ?::jsonb', JSON.generate(mark))).exclude(id: tagged).order(:id).all
  end

  # Tags one article. Headings the domain profile stops (Humans, Female, ...)
  # are left out, and so is one that a narrower heading of the article implies.
  #
  # @param node [HTM::Models::Node]
  # @param headings [Array<String>] identifiers
  # @param vocabulary [String]
  # @return [Integer] tags the article got
  def tag(node, headings, vocabulary = VOCABULARY)
    terms = headings.filter_map { HTM::TagVocabulary.heading(it, vocabulary) }
    links = HTM::Models::NodeTag.link_names(node_id: node.id, names: terms.map(&:path))
    terms.each(&:claim_tag)
    links.size
  end

  # Tags the articles whose records have headings, a batch at a time
  #
  # @param nodes [Array<HTM::Models::Node>]
  # @param vocabulary [String]
  # @param reader [#call] gives the XML of an Array of PMIDs
  # @return [Array<Integer>] the number of tags of each article that got any
  # @raise [*ERRORS] the batches before keep their tags
  def tag_all(nodes, vocabulary = VOCABULARY, reader: method(:fetch))
    nodes.each_slice(BATCH).flat_map do |batch|
      headings = parse(reader.call(batch.map { it.metadata['pmid'] }))
      HTM.db.transaction { batch.map { tag(it, headings.fetch(it.metadata['pmid'], []), vocabulary) } }
    end.select(&:positive?)
  end
end
