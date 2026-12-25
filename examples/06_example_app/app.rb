#!/usr/bin/env ruby
# Example HTM Application
#
# This demonstrates a simple application using the HTM gem with full RubyLLM integration.
#
# Prerequisites:
# 1. Set up examples database: asgard examples setup
# 2. Install dependencies: bundle install
#
# Run via:
#   ruby examples/06_example_app/app.rb

require_relative '../examples_helper'
require 'ruby_llm'
require 'logger'

class ExampleApp
  def self.run
    puts "\n=== HTM Full-Featured Example Application ==="
    ExamplesHelper.print_environment

    # Verify database is available
    ExamplesHelper.reset_if_requested!
    ExamplesHelper.require_database!

    puts "Database configured: #{HTM.config.actual_database_name}"

    # Configure HTM with RubyLLM for embeddings and tag generation
    puts "\nConfiguring HTM with RubyLLM..."
    HTM.configure do |c|
      # Configure logger
      c.logger = Logger.new($stdout)
      c.logger.level = Logger::INFO

      # Providers and models come from the configuration files and HTM_* variables
      c.providers.lms.url = ENV['HTM_PROVIDERS__LMS__URL'] || 'http://localhost:1234/v1'

      # Apply default implementations
      c.reset_to_defaults
    end

    puts <<~CONFIGURED
      ✓ Configured with LM Studio:
        - Embeddings: #{HTM.configuration.embedding_model}
        - Tags: #{HTM.configuration.tag_model}
        - LM Studio URL: #{HTM.configuration.lms_url}
    CONFIGURED

    # Check if the LM Studio server is running
    puts "\nChecking LM Studio connection..."
    begin
      require 'net/http'
      uri = URI("#{HTM::Config.openai_api_base(HTM.configuration.lms_url)}/models")
      response = Net::HTTP.get_response(uri)
      raise "HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

      puts "✓ LM Studio server is running"
    rescue StandardError => e
      puts <<~WARNING
        ⚠ Warning: Cannot connect to LM Studio (#{e.message})
          Embeddings and tags will not be generated.
          Install LM Studio from https://lmstudio.ai, then run: lms server start
      WARNING
    end

    # Create HTM instance
    puts "\nInitializing HTM..."
    htm = HTM.new(robot_name: "Example App Robot")

    # Remember some conversation (simulating a conversation)
    puts "\nRemembering example conversation..."

    node_1 = htm.remember(
      "HTM provides intelligent memory management for LLM-based applications"
    )

    node_2 = htm.remember(
      "The two-tier architecture includes working memory and long-term storage"
    )

    node_3 = htm.remember(
      "Can you explain how the working memory eviction algorithm works?"
    )

    puts "✓ Remembered 3 conversation messages (nodes #{node_1}, #{node_2}, #{node_3})"
    # examples_helper.rb runs jobs inline, so embeddings and tags are done;
    # with the :fiber or :active_job backend they arrive a moment later

    # Check what was generated
    puts "\n--- Generated Tags ---"
    [node_1, node_2, node_3].each do |node_id|
      node = HTM::Models::Node[node_id]
      if node.tags.any?
        puts "Node #{node_id}:"
        node.tags.each { |tag| puts "  - #{tag.name}" }
      else
        puts "Node #{node_id}: (no tags yet)"
      end
    end

    # Check embeddings
    puts "\n--- Embedding Status ---"
    [node_1, node_2, node_3].each do |node_id|
      node = HTM::Models::Node[node_id]
      if node.embedding
        dimensions = node.embedding.is_a?(Array) ? node.embedding.size : node.embedding_dimension
        status = "✓ Generated (#{dimensions} dimensions)"
      else
        status = "⏳ Pending"
      end
      puts "Node #{node_id}: #{status}"
    end

    # Demonstrate different recall strategies
    puts "\n--- Recall Strategies Comparison ---"

    # 1. Full-text search (doesn't require embeddings)
    puts "\n1. Full-text Search for 'memory':"
    show_recall(htm, "memory", :fulltext)

    # 2. Vector search (requires embeddings)
    puts "\n2. Vector Search for 'intelligent memory system':"
    show_recall(htm, "intelligent memory system", :vector)

    # 3. Hybrid search (combines both)
    puts "\n3. Hybrid Search for 'working memory architecture':"
    show_recall(htm, "working memory architecture", :hybrid)

    # Summary
    print_summary
  end

  # Recall up to 3 memories and print the start of each
  #
  # @param htm [HTM]
  # @param topic [String]
  # @param strategy [Symbol] :fulltext, :vector or :hybrid
  def self.show_recall(htm, topic, strategy)
    memories = htm.recall(topic, strategy:, limit: 3)
    puts "Found #{memories.length} memories:"
    memories.each { |content| puts "  - #{content[0..60]}..." }
  rescue StandardError => e
    puts "  ⚠ #{strategy.capitalize} search error: #{e.message}"
    puts "     #{e.class}: #{e.backtrace.first}"
  end

  # What the demo showed, and the API behind it
  def self.print_summary
    puts <<~SUMMARY

      #{'=' * 60}
      ✓ Demo Complete!
      #{'=' * 60}

      The HTM API provides 3 core methods:
        1. htm.remember(content, tags: [])
           - Stores information in long-term memory
           - Adds to working memory for immediate use
           - Generates embeddings and tags in background
           - occurred_at:/valid_from: record when it happened and held true

        2. htm.recall(topic, timeframe:, strategy:, limit:)
           - Retrieves relevant memories
           - Strategies: :fulltext, :vector, :hybrid
           - timeframe: filters on when it happened; as_of: on what was true then
           - Results added to working memory

        3. htm.forget(node_id)
           - Soft deletes a memory node (htm.restore(node_id) brings it back)
           - htm.forget(node_id, soft: false, confirm: :confirmed) deletes it for good

      Background Features:
        - Automatic embedding generation (#{HTM.configuration.embedding_model})
        - Automatic hierarchical tag extraction (#{HTM.configuration.tag_model})
        - Token counting for context management
        - Multi-robot shared memory (hive mind)

    SUMMARY
  end
end

# Run directly if called as script
if __FILE__ == $0
  ExampleApp.run
end
