# frozen_string_literal: true

require 'cgi/escape'
require 'open-uri'
require 'rexml/document'
require 'uri'

# Reads a PubMed search's RSS feed. Nothing here needs HTM, a database or
# a model, so each step can be tested on its own.
module PubmedFeed
  # A saved PubMed search for "down syndrome"
  URL = 'https://pubmed.ncbi.nlm.nih.gov/rss/search/1FakS-2QOkCX8HuEL4FW9ARu24sUdLT96MBjMPQ6KLqDv27gm-/' \
        '?limit=200&utm_campaign=pubmed-2&fc=20261225183314'

  # Seconds to wait for PubMed to connect, and to send more of the feed
  TIMEOUT = 30

  # One article of the feed
  Article = Data.define(:pmid, :title, :abstract, :journal, :date, :authors, :doi, :pmcid) do
    # @return [String] the article's page, without the feed's tracking parameters
    def url = "https://pubmed.ncbi.nlm.nih.gov/#{pmid}/"

    # @return [String] what HTM remembers
    def content = [title, abstract].reject(&:empty?).join("\n\n")

    # @return [Hash] what HTM stores beside the content; absent ids are left out
    def metadata
      { 'source' => 'pubmed', 'pmid' => pmid, 'doi' => doi, 'pmcid' => pmcid, 'title' => title,
        'journal' => journal, 'authors' => authors, 'url' => url }.compact
    end
  end

  module_function

  # @param url [String]
  # @return [String] the feed's XML
  # @raise [OpenURI::HTTPError, SocketError, SystemCallError, Timeout::Error]
  def fetch(url = URL)
    URI.parse(url).open(open_timeout: TIMEOUT, read_timeout: TIMEOUT, &:read)
  end

  # @param xml [String]
  # @return [Array<Article>] in feed order, one per PMID
  # @raise [REXML::ParseException] when +xml+ is not XML
  def parse(xml)
    REXML::Document.new(xml).get_elements('//item').filter_map { article(it) }.uniq(&:pmid)
  end

  # @param item [REXML::Element]
  # @return [Article, nil] nil for an item without a PMID
  def article(item)
    ids = identifiers(texts(item, 'dc:identifier'))
    return unless ids['pmid']

    Article.new(pmid: ids['pmid'], doi: ids['doi'], pmcid: ids['pmc'],
                title: plain(texts(item, 'title').first), abstract: abstract(texts(item, 'content:encoded').first),
                journal: texts(item, 'dc:source').first, date: texts(item, 'dc:date').first,
                authors: texts(item, 'dc:creator'))
  end

  # @return [Array<String>] the text of each +name+ element of +item+
  def texts(item, name) = item.get_elements(name).filter_map { it.text&.strip }

  # @param values [Array<String>] such as "pmid:43165077"
  # @return [Hash{String => String}] kind => id
  def identifiers(values) = values.to_h { |value| value.split(':', 2) }

  # The abstract in an item's HTML. PubMed puts a citation line before it
  # and a line of links after it, the only paragraphs with a color, and an
  # "ABSTRACT" heading.
  #
  # @param html [String, nil]
  # @return [String] its paragraphs, separated by blank lines
  def abstract(html)
    html.to_s.scan(%r{<p\b([^>]*)>(.*?)</p>}m)
        .reject { |attributes, _body| attributes.include?('color:') }
        .map { |_attributes, body| plain(body) }
        .reject { it.empty? || it == 'ABSTRACT' }
        .join("\n\n")
  end

  # @param html [String, nil]
  # @return [String] without tags (H<sub>2</sub>O is H2O) and entities, on one line
  def plain(html) = CGI.unescapeHTML(html.to_s.gsub(%r{</?[a-zA-Z][^>]*>}, '')).gsub(/\s+/, ' ').strip

  # The articles to store now
  #
  # @param articles [Array<Article>]
  # @param known [Array<String>] PMIDs already stored
  # @param limit [Integer] articles at most
  # @return [Array<Article>]
  def pending(articles, known:, limit:) = articles.reject { known.include?(it.pmid) }.first(limit)
end
