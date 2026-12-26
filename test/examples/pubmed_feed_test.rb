# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../../examples/14_pubmed_rss/pubmed_feed'

# Reading the PubMed RSS feed, without the network
class PubmedFeedTest < Minitest::Test
  ITEM = <<~XML
    <item>
      <title>Trisomy 21 &amp; growth</title>
      <content:encoded><![CDATA[<div><p style="color: #4aa564;">J Test. 2026 Dec 3;1(1):1.</p><p><b>ABSTRACT</b></p><p xmlns:p1="http://pubmed.gov/pub-one">BACKGROUND: H<sub>2</sub>O at P &lt; 0.05,
      in 5 &lt; n.</p><p>CONCLUSION: It works.</p><p style="color: lightgray">PMID:<a href="https://x/?a=1&b=2">1</a> | DOI:<a href=https://doi.org/10.1/a:b>10.1/a:b</a></p></div>]]></content:encoded>
      <dc:creator>Ann Author</dc:creator>
      <dc:creator>Bo Writer</dc:creator>
      <dc:date>2026-12-03</dc:date>
      <dc:source>Journal of tests</dc:source>
      <dc:identifier>pmid:1</dc:identifier>
      <dc:identifier>doi:10.1/a:b</dc:identifier>
    </item>
  XML

  def article = PubmedFeed.parse(feed(ITEM)).first

  def test_an_article_has_the_fields_of_its_item
    assert_equal ['1', '10.1/a:b', nil, 'Journal of tests', '2026-12-03', ['Ann Author', 'Bo Writer']],
                 article.to_h.values_at(:pmid, :doi, :pmcid, :journal, :date, :authors)
  end

  def test_the_content_is_the_title_and_the_abstract_without_citation_and_links
    assert_equal "Trisomy 21 & growth\n\nBACKGROUND: H2O at P < 0.05, in 5 < n.\n\nCONCLUSION: It works.", article.content
  end

  def test_metadata_has_a_clean_url_and_no_absent_ids
    assert_equal 'https://pubmed.ncbi.nlm.nih.gov/1/', article.metadata['url']
    refute_includes article.metadata, 'pmcid'
  end

  def test_parse_skips_repeated_articles_and_items_without_a_pmid
    assert_equal 1, PubmedFeed.parse(feed(ITEM, ITEM, '<item><title>No id</title></item>')).size
  end

  def test_abstract_of_an_item_without_content_is_empty
    assert_equal '', PubmedFeed.abstract(nil)
  end

  def test_pending_leaves_out_stored_articles_before_it_counts
    articles = %w[1 2 3 4].map { |pmid| article.with(pmid:) }

    assert_equal %w[2 4], PubmedFeed.pending(articles, known: %w[1 3], limit: 2).map(&:pmid)
    assert_equal %w[2], PubmedFeed.pending(articles, known: %w[1 3], limit: 1).map(&:pmid)
  end

  private

  def feed(*items)
    <<~XML
      <rss xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:content="http://purl.org/rss/1.0/modules/content/">
        <channel>#{items.join}</channel>
      </rss>
    XML
  end
end
