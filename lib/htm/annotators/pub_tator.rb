# frozen_string_literal: true

require 'json'
require 'net/http'

require_relative '../errors'
require_relative '../circuit_breaker'

class HTM
  module Annotators
    # PubTator 3 (NCBI): the genes, diseases, chemicals and so on of a paper's
    # title and abstract, with their standard identifiers. Only the paper's
    # PMID or PMCID is sent.
    #
    # @see https://www.ncbi.nlm.nih.gov/research/pubtator3/api
    module PubTator
      extend HTM::CircuitBreaker::Guarded

      BASE_URL = 'https://www.ncbi.nlm.nih.gov/research/pubtator3-api/publications'
      # Net::HTTP settings: seconds to connect, and to wait for data
      HTTP_OPTIONS = { use_ssl: true, open_timeout: 5, read_timeout: 15, max_retries: 0 }.freeze
      # A longer reply is not read to its end
      MAX_BYTES = 20 * 1024 * 1024
      # How PubTator answers about a paper it does not have (400 for an unknown PMID)
      UNKNOWN = [Net::HTTPNotFound, Net::HTTPBadRequest].freeze
      # PubTator's database => the authority's name and the prefix of its identifiers
      AUTHORITIES = {
        'ncbi_mesh' => ['mesh', 'MESH:'], 'ncbi_gene' => ['ncbi_gene', 'NCBIGene:'], 'ncbi_taxonomy' => ['ncbi_taxonomy', 'NCBITaxon:']
      }.freeze

      class << self
        # @return [Hash{String => String}] PubTator's types => entity types
        def types
          { 'Gene' => 'gene', 'Disease' => 'disease', 'Chemical' => 'chemical', 'Species' => 'species',
            'Variant' => 'variant', 'CellLine' => 'cell_line', 'Chromosome' => 'chromosome' }
        end

        # @param frontmatter [Hash]
        # @return [String, nil] the paper's PMID, else its PMCID; nil when neither is there or looks like one
        def document_id(frontmatter)
          pmid, pmcid = frontmatter.values_at('pmid', 'pmcid').map { it.to_s.strip }
          return pmid if pmid.match?(/\A\d{1,9}\z/)

          "PMC#{pmcid[/\d+\z/]}" if pmcid.match?(/\A(?:PMC)?\d{1,9}\z/i)
        end

        # @param document_id [String] see .document_id
        # @return [Array<Hash>] see HTM::Annotators; [] for a paper PubTator does not know
        # @raise [HTM::EntityError] when PubTator cannot be asked or its reply cannot be read
        # @raise [HTM::CircuitBreakerOpenError] after repeated failures
        def fetch(document_id)
          failing_as(HTM::EntityError, 'PubTator could not be asked') do
            circuit_breaker.call { annotations(JSON.parse(get(url(document_id)))) }
          end
        end

        # @param document_id [String]
        # @return [URI::HTTPS]
        def url(document_id)
          path = document_id.start_with?('PMC') ? "pmc_export/biocjson?pmcids=#{document_id}" : "export/biocjson?pmids=#{document_id}"
          URI("#{BASE_URL}/#{path}")
        end

        # @param reply [Hash] BioC JSON
        # @return [Array<Hash>] each text of each type once
        def annotations(reply)
          passages = reply.fetch('PubTator3', []).flat_map { it.fetch('passages', []) }
          passages.flat_map { it.fetch('annotations', []) }.map { annotation(it) }.uniq { it.values_at('type', 'text') }
        end

        # @param found [Hash] one BioC annotation
        # @return [Hash]
        def annotation(found)
          text        = found['text']
          type, label = found.fetch('infons').values_at('type', 'name').map(&:to_s)
          { 'text' => text, 'type' => type, 'name' => label.match?(/\p{L}/) ? label : text,
            'identifiers' => identifiers(found['infons']) }
        end

        # @param infons [Hash]
        # @return [Hash{String => String}] {} when PubTator has no identifier for the text, or several
        def identifiers(infons)
          authority, prefix = AUTHORITIES[infons['database']]
          identifier = infons['identifier'].to_s.delete_prefix('MESH:')
          authority && identifier.match?(/\A\w+\z/) ? { authority => "#{prefix}#{identifier}" } : {}
        end

        private

        # @param address [URI::HTTPS]
        # @return [String] '{}' when there is no such paper
        def get(address)
          http = Net::HTTP.new(address.host, address.port)
          HTTP_OPTIONS.each { |option, value| http.public_send(:"#{option}=", value) }
          http.start { it.request_get(address.request_uri) { |response| return read(response) } }
        end

        # @param response [Net::HTTPResponse]
        # @return [String] at most about MAX_BYTES of the body
        # @raise [Net::ProtocolError] for any failure but an unknown paper
        def read(response)
          return '{}' if UNKNOWN.include?(response.class)

          response.value
          body = +''
          response.read_body do |part|
            body << part
            break if body.bytesize > MAX_BYTES
          end
          body
        end
      end
    end
  end
end
