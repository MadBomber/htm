#!/usr/bin/env ruby
# frozen_string_literal: true

# HTM CLI Application Example
#
# Demonstrates using HTM in a command-line application with:
# - Synchronous job execution (inline mode)
# - Interactive command interface
# - Progress feedback
# - Database persistence
#
# Prerequisites:
# 1. Set up examples database: asgard examples setup
# 2. Install dependencies: bundle install
#
# Usage:
#   ruby examples/07_cli_app/htm_cli.rb
#
# Environment:
#   HTM_PROVIDERS__LMS__URL - LM Studio server URL (default: http://localhost:1234/v1)
#

require_relative '../examples_helper'
require 'io/console'
require 'ruby_llm'

# Chat with the configured tag model (HTM_TAG__PROVIDER / HTM_TAG__MODEL)
PROVIDER = HTM.config.tag_provider.to_sym
MODEL    = HTM.config.tag_model

# Configure RubyLLM for that provider exactly as HTM does (loads the
# provider gems and, for LM Studio, sets lms_api_base from HTM.config.lms_url)
HTM.config.configure_ruby_llm(PROVIDER)

# LM Studio is a local provider: RubyLLM assumes any model id exists and
# LM Studio just-in-time loads the model on the first request.

class HTMCli
  def initialize
    # Configure HTM for CLI usage
    HTM.configure do |config|
      # Use inline mode for synchronous execution
      config.job.backend = :inline

      # CLI-friendly logging
      config.logger.level = Logger::INFO
      config.logger.formatter = proc do |severity, datetime, progname, msg|
        case severity
        when 'INFO'
          "[✓] #{msg}\n"
        when 'WARN'
          "[⚠] #{msg}\n"
        when 'ERROR'
          "[✗] #{msg}\n"
        else
          "[•] #{msg}\n"
        end
      end
    end

    # Initialize RubyLLM chat for context-aware responses
    @chat = RubyLLM.chat(model: MODEL, provider: PROVIDER)

    # Initialize HTM instance
    @htm = HTM.new(robot_name: "cli_assistant")
  end

  def run
    puts <<~BANNER

      #{'=' * 60}
      HTM CLI - Hierarchical Temporal Memory Assistant
      #{'=' * 60}

      Job Backend: #{HTM.configuration.job_backend} (synchronous execution)
      Robot: #{@htm.robot_name}

      Commands:
        remember <text>  - Store information
        recall <topic>   - Search memories
        tags             - List all tags with linked nodes
        stats            - Show memory statistics
        help             - Show this help
        exit             - Quit

      #{'=' * 60}

    BANNER

    loop do
      print "\nhtm> "
      input = $stdin.gets&.chomp
      break if input.nil? || input == 'exit'

      handle_command(input)
    end

    puts "\nGoodbye!"
  end

  private

  def handle_command(input)
    return if input.empty?

    parts = input.split(' ', 2)
    command = parts[0]
    args = parts[1]

    case command
    when 'remember'
      handle_remember(args)
    when 'recall'
      handle_recall(args)
    when 'tags'
      handle_tags(args)
    when 'stats'
      handle_stats
    when 'help'
      handle_help
    else
      puts "Unknown command: #{command}. Type 'help' for available commands."
    end
  rescue StandardError => e
    puts "[✗] Error: #{e.message}"
    puts "    #{e.class}: #{e.backtrace.first}"
  end

  def handle_remember(text)
    return puts("Usage: remember <text>") if text.to_s.empty?

    puts "\nRemembering: \"#{text}\"", "Processing..."

    start_time = Time.now
    node_id = @htm.remember(text)
    duration = ((Time.now - start_time) * 1000).round(2)

    puts "[✓] Stored as node #{node_id} (#{duration}ms)"

    # Show what was generated (inline mode, so already complete)
    node = HTM::Models::Node[node_id]

    if node.embedding
      puts "    Embedding: #{node.embedding_dimension} dimensions"
    else
      puts "    Embedding: Not generated"
    end

    puts "    Tags: #{tag_names(node) || 'None'}"

    # Event time: stated, inferred from the text ("yesterday"), or when stored
    puts "    Occurred: #{node.occurred_at} (#{node.time_source})"
  end

  def handle_recall(topic)
    return puts("Usage: recall <topic>") if topic.to_s.empty?

    puts "\nSearching for: \"#{topic}\""
    puts "Strategy: hybrid (vector + fulltext + tags)"

    # Show tags extracted from query and which ones matched
    tag_result = @htm.long_term_memory.query_tag_matches(topic)

    if tag_result[:extracted].any?
      puts "Extracted tags: #{tag_result[:extracted].join(', ')}"

      # Show what was actually searched (exact + prefixes)
      searched = tag_result[:extracted].dup
      tag_result[:extracted].each do |tag|
        levels = tag.split(':')
        (1...levels.size).each { |i| searched << levels[0, i].join(':') }
      end
      puts "Searched for:   #{searched.uniq.join(', ')}"

      if tag_result[:matched].any?
        puts "Matched in DB:  #{tag_result[:matched].join(', ')}"
      else
        puts "Matched in DB:  (none)"
      end
    else
      puts "Extracted tags: (none)"
    end

    start_time = Time.now
    # :auto takes a time expression out of the topic ("billing last week")
    # and filters on when the memories happened
    memories = @htm.recall(
      topic,
      timeframe: :auto,
      limit: 10,
      strategy: :hybrid,
      raw: true
    )
    duration = ((Time.now - start_time) * 1000).round(2)

    if memories.empty?
      puts "[•] No memories found (#{duration}ms)"
      return
    end

    puts "[✓] Found #{memories.length} memories (#{duration}ms)\n"

    memories.each_with_index do |memory, index|
      puts <<~MEMORY

        #{index + 1}. Node #{memory['id']}
           Occurred: #{memory['occurred_at']}
           Created:  #{memory['created_at']}
           Content: #{memory['content']}
      MEMORY

      # Show scores from hybrid search
      if memory['combined_score']
        similarity = (memory['similarity'].to_f * 100).round(1)
        tag_boost = (memory['tag_boost'].to_f * 100).round(1)
        combined = (memory['combined_score'].to_f * 100).round(1)
        puts "   Scores: similarity=#{similarity}%, tag_boost=#{tag_boost}%, combined=#{combined}%"
      end

      # Show tags if any
      node = HTM::Models::Node[memory['id']]
      puts "   Tags: #{tag_names(node) || '(none)'}"
    end

    # Build LLM prompt with context from retrieved memories
    context_content = memories.map { |m| m['content'] }.join("\n\n")

    llm_prompt = <<~PROMPT
      #{topic}
      Your response should highlight information also found in the
      following context:
      <CONTEXT>
      #{context_content}
      </CONTEXT>
    PROMPT

    puts <<~GENERATING

      #{'=' * 60}
      Generating response for this prompt...
      #{llm_prompt.chomp}
      #{'=' * 60}
    GENERATING

    begin
      response = @chat.ask(llm_prompt)
      puts "\n#{response.content}"

      # Remember the LLM response in long-term memory
      node_id = @htm.remember(response.content)
      puts "\n[✓] Response stored as node #{node_id}"
    rescue StandardError => e
      puts "[✗] LLM Error: #{e.message}"
    end
  end

  def handle_tags(filter = nil)
    puts "\nTags Overview:"
    puts

    # Get all tags with their nodes, optionally filtered by prefix
    tags_query = HTM::Models::Tag.order(:name)
    tags_query = tags_query.where(Sequel.like(:name, "#{filter}%")) if filter && !filter.empty?

    tags = tags_query.eager(:nodes).all

    if tags.empty?
      if filter
        puts "[•] No tags found matching '#{filter}'"
      else
        puts "[•] No tags in database"
      end
      return
    end

    puts "[✓] Found #{tags.length} tags#{filter ? " matching '#{filter}'" : ""}"
    puts

    tags.each do |tag|
      nodes = tag.nodes.to_a
      puts <<~TAG
        #{'━' * 60}
        Tag: #{tag.name}
             Nodes: #{nodes.length}

      TAG

      if nodes.any?
        nodes.each do |node|
          content_preview = node.content.to_s[0..70]
          content_preview += "..." if node.content.to_s.length > 70
          puts "     [#{node.id}] #{content_preview}"
        end
      else
        puts "     (no nodes linked)"
      end
      puts
    end

    # Show tag hierarchy summary
    root_tags = tags.map { |t| t.name.split(':').first }.uniq.sort
    if root_tags.length > 1
      puts "━" * 60
      puts "Root categories: #{root_tags.join(', ')}"
    end
  end

  def handle_stats
    puts "\nMemory Statistics:"
    puts

    total_nodes = HTM::Models::Node.count
    nodes_with_embeddings = HTM::Models::Node.exclude(embedding: nil).count
    nodes_with_tags = HTM::Models::NodeTag.distinct.select(:node_id).count
    total_tags = HTM::Models::Tag.count
    total_robots = HTM::Models::Robot.count

    puts <<~STATS
      Nodes:
        Total: #{total_nodes}
        With embeddings: #{nodes_with_embeddings} (#{percentage(nodes_with_embeddings, total_nodes)})
        With tags: #{nodes_with_tags} (#{percentage(nodes_with_tags, total_nodes)})

      Tags:
        Total: #{total_tags}
    STATS
    if total_tags > 0
      puts "  Average per node: #{(total_tags.to_f / total_nodes).round(2)}"
    end

    robot_nodes = HTM::Models::RobotNode.where(robot_id: @htm.robot_id).count
    puts <<~ROBOTS

      Robots:
        Total: #{total_robots}

      Current Robot (#{@htm.robot_name}):
        Nodes: #{robot_nodes}
    ROBOTS
  end

  def handle_help
    puts <<~HELP

      HTM CLI Commands:

        remember <text>
          Store information in long-term memory
          Embeddings and tags are generated synchronously
          Example: remember PostgreSQL is great for time-series data

        recall <topic>
          Search for relevant memories using hybrid search
          Combines vector similarity, full-text search, and tag matching
          Shows matching tags, scores (similarity, tag_boost, combined)
          Example: recall PostgreSQL
          Example: recall database optimization
          Example: recall billing last week   (filters on when it happened)

        tags [prefix]
          List all tags with their linked node content
          Optionally filter by tag prefix
          Example: tags
          Example: tags database
          Example: tags ai:machine

        stats
          Show memory statistics and current state

        help
          Show this help message

        exit
          Quit the CLI

    HELP
  end

  # @return [String, nil] the node's tag names, nil when it has none
  def tag_names(node)
    names = node.tags.map(&:name)
    names.join(', ') if names.any?
  end

  def percentage(part, total)
    return "0%" if total.zero?
    "#{((part.to_f / total) * 100).round(1)}%"
  end
end

# Check database configuration
ExamplesHelper.reset_if_requested!
ExamplesHelper.require_database!

# Check LM Studio connection (optional but recommended)
begin
  require 'net/http'
  uri = URI("#{HTM::Config.openai_api_base(HTM.config.lms_url)}/models")
  response = Net::HTTP.get_response(uri)
  raise "HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)
rescue StandardError => e
  puts <<~WARNING

    [⚠] Warning: Cannot connect to LM Studio (#{e.message})
        Embeddings and tags will not be generated
        Install LM Studio from https://lmstudio.ai, then run: lms server start

  WARNING
  puts "Continue anyway? (y/n) "
  answer = gets.chomp.downcase
  exit unless answer == 'y' || answer == 'yes'
end

# Run CLI
HTMCli.new.run
