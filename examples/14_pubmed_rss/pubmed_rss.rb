#!/usr/bin/env ruby
# frozen_string_literal: true

# PubMed RSS Demo - remember what a PubMed search finds
#
# Reads the RSS feed of a saved PubMed search ("down syndrome"), remembers
# each article's title and abstract with its PMID, DOI, journal, authors and
# date, and then asks memory about them. Articles already stored are skipped,
# so run it again to add what is new, or to go on after stopping it (Ctrl-C).
#
# It also tags the articles with the MeSH headings of their PubMed records,
# which it asks NCBI for by PMID. PubMed adds them some time after it lists an
# article, so each run asks again about the articles that have no MeSH tag.
#
# It has a database of its own, htm_pubmed, created on the first run. To look
# around in it with the htm command, set both of these for it:
#   HTM_ENV=pubmed
#   HTM_DATABASE__URL=postgresql://$USER@localhost:5432/htm_pubmed
#
# Every article takes three calls to the chat model (tags, propositions and
# entities): about a minute each with the qwen setup on an M2 Max, so about
# three hours for the 174 articles the feed had when this was written. Try
# --limit 3 first.
#
# Prerequisites:
#   MeSH, for the MeSH tags; without it that step is skipped. Download
#   https://nlmpubs.nlm.nih.gov/projects/mesh/MESH_FILES/xmlmesh/desc2026.gz and,
#   with the two variables above set (again after --reset, which removes it):
#     htm domains import mesh desc2026.gz --as vocabulary --name mesh
#
#   LM Studio serving the models of the qwen setup (see ../00_common.rb):
#     ruby examples/00_lms_setup.rb --models qwen
#
# Run via:
#   asgard examples pubmed [OPTIONS]
#   ruby examples/14_pubmed_rss/pubmed_rss.rb [OPTIONS]
#
# Options:
#   --limit N       store at most N new articles (default: 200)
#   --query-only    store nothing; only ask about what is stored
#   --models NAME   another model setup (default: qwen)
#   --reset         empty the database first

EXAMPLES_ENV = 'pubmed' # examples_helper uses the database htm_pubmed
ENV['EXAMPLES_MODELS'] ||= 'qwen'

require_relative '../examples_helper'
require_relative 'pubmed_feed'
require_relative 'pubmed_mesh'
require 'optparse'
require 'ruby-progressbar'

# Stores the feed's articles and reports on them. HTM is passed in.
module PubmedDemo
  DEFAULT_LIMIT = 200

  # Marks the articles; their propositions do not have it
  MARK = { 'source' => 'pubmed' }.freeze

  QUESTIONS = [
    'early signs of Alzheimer disease in people with Down syndrome',
    'congenital heart defects and surgery outcomes',
    'interventions that improve motor development in infants'
  ].freeze

  module_function

  # @param argv [Array<String>]
  # @return [Hash] limit: and query_only:
  # @raise [OptionParser::ParseError]
  def options(argv)
    chosen = { limit: DEFAULT_LIMIT, query_only: false }
    OptionParser.new do |parser|
      parser.on('--limit N', Integer) { chosen[:limit] = it }
      parser.on('--query-only') { chosen[:query_only] = true }
    end.parse(argv)
    raise OptionParser::InvalidArgument, '--limit must be at least 1' unless chosen[:limit].positive?

    chosen
  end

  # @param db [Sequel::Database]
  # @return [Array<String>] PMIDs of the articles stored
  def stored_pmids(db)
    db[:nodes].where(deleted_at: nil).where(Sequel.lit('metadata @> ?::jsonb', JSON.generate(MARK)))
              .select_map(Sequel.lit("metadata->>'pmid'"))
  end

  # Remembers one article. Stopped half way, it is deleted again, so that
  # the next run stores it with everything the models add.
  #
  # @param htm [HTM]
  # @param article [PubmedFeed::Article]
  # @return [Integer] node id
  def store(htm, article)
    node_id = nil
    htm.remember(article.content, occurred_at: article.date, metadata: article.metadata) { node_id = it }
  rescue Interrupt
    htm.forget(node_id, soft: false, confirm: :confirmed) if node_id
    raise
  end

  # @param total [Integer] articles to store
  # @param output [IO]
  # @return [ProgressBar::Base] articles done, time spent and time left
  def progress_bar(total, output: $stdout)
    ProgressBar.create(title: 'Articles', total:, output:, format: '%t |%B| %c/%C %p%% %a %e')
  end

  # Runs the block while redrawing +bar+ every +interval+ seconds, so that
  # its clock moves during an article. Only a terminal is redrawn.
  #
  # @param bar [ProgressBar::Base]
  # @return [Object] the block's value
  def ticking(bar, interval: 1, terminal: $stdout.tty?)
    return yield unless terminal

    ticker = Thread.new do
      loop do
        sleep interval
        bar.refresh
      end
    end
    begin
      yield
    ensure
      ticker.kill
      ticker.join
    end
  end

  # Tags the articles that have no MeSH tag yet
  #
  # @return [String] what was done, or why nothing was
  def tag_with_mesh
    return "Skipped: MeSH is not in this database. The top of #{File.basename(__FILE__)} says how to import it." unless PubmedMesh.imported?

    nodes = PubmedMesh.untagged(MARK)
    return 'Every article has its MeSH tags.' if nodes.empty?

    counts = PubmedMesh.tag_all(nodes)
    "#{nodes.size} articles had no MeSH tag: #{counts.size} got #{counts.sum} tags, " \
      "#{nodes.size - counts.size} have no usable headings in PubMed yet."
  rescue *PubmedMesh::ERRORS => e
    "Could not read the headings, the next run tries again: #{e.class}: #{e.message.lines.first}"
  end

  # @param node [HTM::Models::Node] an article
  # @return [String]
  def citation(node)
    title, journal, url = node.metadata.to_h.values_at('title', 'journal', 'url')
    "#{title}\n    #{journal}, #{node.occurred_at&.strftime('%Y-%m-%d')}  #{url}"
  end

  # Asks the chat model and the embedding model for one short answer each
  #
  # @return [String, nil] why articles cannot be enriched; nil when both answered
  def model_problem
    HTM.extract_entities('Trisomy 21 causes Down syndrome.')
    HTM::EmbeddingService.generate('Down syndrome')
    nil
  rescue HTM::Error => e
    e.message
  end
end

begin
  reset   = ARGV.include?('--reset')
  options = PubmedDemo.options(ARGV - ['--reset'])
rescue OptionParser::ParseError => e
  abort "ERROR: #{e.message}"
end

ExamplesHelper.create_database_if_missing!
ExamplesHelper.reset_if_requested! if reset
ExamplesHelper.require_database!

HTM.configure do |config|
  config.domain.profiles = %w[biomedical] # genes, diseases, chemicals, ...
  config.entity.enabled = true            # off by default
  config.proposition.enabled = true
  config.proposition.tag_mode = :inherit  # the article's tags; :each is one more call per proposition
end
HTM.logger.level = Logger::WARN # keep the jobs' progress lines out of the output

puts <<~HEADER
  HTM PubMed RSS Demo
  ===================

HEADER
ExamplesHelper.print_environment
puts "Entity types: #{HTM.config.entity_types.join(', ')}"

htm = HTM.new(robot_name: 'PubMed Reader')

unless options[:query_only]
  ExamplesHelper.section('1. Read the feed')

  begin
    articles = PubmedFeed.parse(PubmedFeed.fetch)
  rescue OpenURI::HTTPError, SocketError, SystemCallError, Timeout::Error, REXML::ParseException => e
    abort "ERROR: Could not read the PubMed feed: #{e.class}: #{e.message.lines.first}"
  end
  known   = PubmedDemo.stored_pmids(HTM.db)
  pending = PubmedFeed.pending(articles, known:, limit: options[:limit])
  puts "#{articles.size} articles in the feed, #{articles.count { known.include?(it.pmid) }} already stored, #{pending.size} to store now."

  if pending.any? && (problem = PubmedDemo.model_problem)
    abort <<~ERROR

      ERROR: A model did not answer, so nothing was stored.

        #{problem}

      For LM Studio, run: ruby examples/00_lms_setup.rb --models #{EXAMPLE_MODELS}
    ERROR
  end

  ExamplesHelper.section('2. Remember the articles')

  if pending.empty?
    puts 'Nothing new.'
  else
    bar = PubmedDemo.progress_bar(pending.size)
    begin
      pending.each do |article|
        bar.log "PMID #{article.pmid} (#{article.date}) #{article.title}"
        PubmedDemo.ticking(bar) { PubmedDemo.store(htm, article) }
        bar.increment
      end
    rescue Interrupt
      bar.stop
      puts "\nStopped after #{bar.progress} of #{pending.size}. Run it again to go on from here."
      exit 130
    end
  end

  ExamplesHelper.section('3. Tag them with their MeSH headings')
  puts PubmedDemo.tag_with_mesh
end

ExamplesHelper.section('4. Ask about them')

PubmedDemo::QUESTIONS.each do |question|
  rows = htm.recall(question, strategy: :hybrid, limit: 3, raw: true, metadata: PubmedDemo::MARK)
  puts "#{question}?"
  puts(rows.empty? ? '  (nothing)' : rows.map { "  - #{PubmedDemo.citation(HTM::Models::Node[it['id']])}" })
  puts
end

ExamplesHelper.section('5. What the articles mention')

%i[disease gene chemical].each do |type|
  names = htm.entities(type:, limit: 8).map { "#{it[:name]} (#{it[:mention_count]})" }
  puts "#{type}: #{names.empty? ? '(none)' : names.join(', ')}"
end

begin
  related = htm.related_entities('Down syndrome', limit: 8).map { "#{it[:name]} (#{it[:type]})" }
  puts "\nMentioned with Down syndrome: #{related.empty? ? '(none yet)' : related.join(', ')}"
rescue HTM::NotFoundError, HTM::EntityError => e
  puts "\nDown syndrome: #{e.message}"
end

counts = HTM.db[:nodes].where(deleted_at: nil)
stored = PubmedDemo.stored_pmids(HTM.db).size
puts <<~SUMMARY

  #{HTM.config.actual_database_name}: #{stored} articles, #{counts.count - stored} propositions, #{HTM.db[:tags].count} tags, #{HTM.db[:entities].count} entities
  Memories without an embedding: #{counts.where(embedding: nil).count}
SUMMARY
