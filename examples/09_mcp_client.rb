#!/usr/bin/env ruby
# frozen_string_literal: true

# MCP Client Example for HTM
#
# This example demonstrates using RubyLLM's built-in MCP client
# (RubyLLM::MCP, part of ruby_llm 2.1+) to connect to the HTM MCP server
# and interact with it through a chat interface using a local
# LM Studio model.
#
# Prerequisites:
# 1. Set up examples database: asgard examples setup
# 2. Install LM Studio (https://lmstudio.ai) and start its server: lms server start
# 3. Download a chat model that supports tool calling: lms get openai/gpt-oss-20b
# 4. The htm executable must be available (this client launches `htm mcp`)
#
# Environment:
#   CHAT_MODEL              - LM Studio model id (default: openai/gpt-oss-20b)
#   HTM_PROVIDERS__LMS__URL - LM Studio server URL (default: http://localhost:1234/v1)
#
# Usage:
#   ruby examples/09_mcp_client.rb
#
# The client connects to the HTM MCP server via STDIO transport
# and provides an interactive chat loop where you can:
# - Ask the LLM to remember information
# - Query memories using natural language
# - List tags and statistics
# - All through conversational AI with tool calling

require_relative 'examples_helper'
require 'ruby_llm'
require 'json'

# Configuration
CHAT_PROVIDER   = :lms
CHAT_MODEL      = ENV.fetch('CHAT_MODEL', 'openai/gpt-oss-20b')
# The htm executable of the htm-cli gem; nil when the gem is not installed
MCP_SERVER_PATH = begin
  Gem.bin_path('htm-cli', 'htm')
rescue Gem::Exception
  nil
end
ENV_ROBOT_NAME  = ENV['HTM_ROBOT_NAME']  # nil if not set, allows prompting

# The HTM MCP server, launched as a child process speaking MCP over stdio.
# A stdio server inherits only a short list of safe environment variables,
# so pass along the HTM_* settings (database, providers) and Bundler's.
class HTMMemoryServer < RubyLLM::MCP
  command RbConfig.ruby, MCP_SERVER_PATH, 'mcp'
  env(**ENV.select { |key, _| key.start_with?('HTM_', 'BUNDLE') || key == 'RUBYOPT' }.transform_keys(&:to_sym))
  timeout 60 # seconds; embedding generation can be slow on a cold model
end

# Look a tool up by its MCP name (e.g. 'set_robot')
def find_tool(tools, name)
  tools.find { |tool| tool.name == name }
end

class HTMMcpClient
  attr_reader :robot_name

  def initialize
    validate_environment
    setup_ruby_llm
    setup_mcp_client
    prompt_for_robot_name
    set_robot_identity
    check_working_memory
    setup_chat
    restore_session_if_requested
  end


  def run
    print_banner
    chat_loop
  ensure
    cleanup
  end

  private

  def validate_environment
    ExamplesHelper.reset_if_requested!
    ExamplesHelper.require_database!

    unless MCP_SERVER_PATH && File.exist?(MCP_SERVER_PATH)
      warn 'Error: the htm command was not found.'
      warn 'The MCP server is part of the htm-cli gem: gem install htm-cli'
      exit 1
    end

    # Check the LM Studio server is running
    require 'net/http'
    models_url = "#{HTM::Config.openai_api_base(HTM.config.lms_url)}/models"
    begin
      response = Net::HTTP.get_response(URI(models_url))
      raise "HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)
    rescue StandardError => e
      warn "Error: Cannot connect to LM Studio at #{models_url}"
      warn "  #{e.message}"
      warn 'Please ensure the LM Studio server is running: lms server start'
      exit 1
    end
  end


  def setup_ruby_llm
    # Configure RubyLLM for LM Studio exactly as HTM does
    # (registers the :lms provider and sets lms_api_base from HTM.config.lms_url)
    HTM.config.configure_ruby_llm(CHAT_PROVIDER)
  end


  def setup_mcp_client
    puts 'Connecting to HTM MCP server...'

    # The server process starts on the first request (listing the tools)
    @mcp_client = HTMMemoryServer.new

    begin
      @tools = @mcp_client.tools
      puts '[✓] Connected to HTM MCP server'
    rescue StandardError => e
      warn "[✗] Failed to connect to HTM MCP server: #{e.message}"
      exit 1
    end

    # List available tools
    puts "[✓] Found #{@tools.length} tools:"
    @tools.each do |tool|
      puts "    - #{tool.name}: #{tool.description[0..60]}..."
    end
    puts
  end


  def prompt_for_robot_name
    if ENV_ROBOT_NAME
      @robot_name = ENV_ROBOT_NAME
      puts "[✓] Using robot name from HTM_ROBOT_NAME: #{@robot_name}"
      return
    end

    puts
    print 'Enter your robot name (or press Enter for "Assistant"): '
    input = gets&.chomp

    @robot_name = if input.nil? || input.empty?
                    'Assistant'
                  else
                    input
                  end

    puts "[✓] Robot name: #{@robot_name}"
  end


  def set_robot_identity
    puts 'Setting robot identity on MCP server...'

    # Find the set_robot tool
    set_robot_tool = find_tool(@tools, 'set_robot')

    unless set_robot_tool
      warn '[⚠] set_robot tool not found - using default robot identity'
      return
    end

    # Call set_robot directly via MCP (returns a RubyLLM::MCP::Result)
    result = set_robot_tool.call(name: @robot_name)

    # Parse the result
    begin
      response = JSON.parse(result.text)
      if response['success']
        puts "[✓] Robot identity set: #{response['robot_name']} (id=#{response['robot_id']}, nodes=#{response['node_count']})"
      else
        warn "[⚠] Failed to set robot identity: #{response['error']}"
      end
    rescue JSON::ParserError => e
      warn "[⚠] Could not parse set_robot response: #{e.message}"
    end
    puts
  end


  def check_working_memory
    # Check if there's working memory to restore
    get_wm_tool = find_tool(@tools, 'get_working_memory')
    @working_memory_to_restore = nil
    return unless get_wm_tool

    result = get_wm_tool.call

    # RubyLLM::MCP::Result#text holds the tool's JSON text
    json_str = result.text
    response = JSON.parse(json_str)

    return unless response['success'] && response['count'].to_i > 0

    puts "Found #{response['count']} memories in working memory from previous session."
    print 'Restore previous session? (y/N): '
    input = gets&.chomp&.downcase

    if %w[y yes].include?(input)
      @working_memory_to_restore = response['working_memory']
      puts "[✓] Will restore #{@working_memory_to_restore.length} memories after chat setup"
    else
      puts '[✓] Starting fresh session'
    end
    puts
  rescue JSON::ParserError => e
    warn "[⚠] Could not parse working memory response: #{e.message}"
    warn "[⚠] Raw: #{json_str.inspect[0..200]}" if defined?(json_str)
  rescue StandardError => e
    warn "[⚠] Error checking working memory: #{e.class} - #{e.message}"
  end


  def restore_session_if_requested
    return unless @working_memory_to_restore

    puts "Restoring #{@working_memory_to_restore.length} memories to chat context..."

    # Build a system context from the working memory
    context_parts = @working_memory_to_restore.map do |mem|
      tags_str = mem['tags'].empty? ? '' : " [#{mem['tags'].join(', ')}]"
      "- #{mem['content']}#{tags_str}"
    end

    context_message = <<~CONTEXT
      The following information was remembered from your previous session with this user:

      #{context_parts.join("\n")}

      Use this context to inform your responses, but don't explicitly mention that you're restoring a session unless asked.
    CONTEXT

    # Add the context as a system message to prime the chat
    @chat.add_message(role: :user, content: "Previous session context: #{context_message}")
    @chat.add_message(role: :assistant,
                      content: "I've restored context from our previous session. How can I help you today?")

    puts "[✓] Restored #{@working_memory_to_restore.length} memories to chat context"
    puts
  end


  def setup_chat
    puts "Initializing chat with #{CHAT_MODEL}..."

    @chat = build_chat

    puts '[✓] Chat initialized with tools attached'
  end


  def print_banner
    puts
    puts '=' * 70
    puts 'HTM MCP Client - AI Chat with Memory Tools'
    puts '=' * 70
    puts
    puts "Robot: #{@robot_name}"
    puts "Model: #{CHAT_MODEL} (via LM Studio)"
    puts "MCP Server: #{MCP_SERVER_PATH}"
    puts
    puts 'Available tools:'
    @tools.each do |tool|
      puts "  • #{tool.name}"
    end
    puts
    puts 'Example queries:'
    puts '  "Remember that the API rate limit is 1000 requests per minute"'
    puts '  "What do you know about databases?"'
    puts '  "Show me the memory statistics"'
    puts '  "List all tags"'
    puts '  "Forget node 123"'
    puts '  "Remember that we deployed v2 of billing last Tuesday"'
    puts '  "What happened with billing last week?"'
    puts '  "Where did Alice live a year ago?"  (as_of)'
    puts '  "Show the timeline of node 42"'
    puts
    puts 'Commands:'
    puts '  /tools     - List available MCP tools'
    puts '  /resources - List available MCP resources'
    puts '  /stats     - Show memory statistics'
    puts '  /tags      - List all tags'
    puts '  /clear     - Clear chat history'
    puts '  /help      - Show this help'
    puts '  /exit      - Quit'
    puts
    puts '=' * 70
    puts
  end


  def chat_loop
    loop do
      print 'you> '
      input = gets&.chomp
      break if input.nil?

      next if input.empty?

      # Handle commands
      case input
      when '/exit', '/quit', '/q'
        break
      when '/tools'
        show_tools
        next
      when '/resources'
        show_resources
        next
      when '/stats'
        show_stats
        next
      when '/tags'
        show_tags
        next
      when '/clear'
        clear_chat
        next
      when '/help'
        print_banner
        next
      end

      # Send to LLM with tools
      begin
        print "\n#{@robot_name}> "
        response = @chat.ask(input)
        puts response.content
        puts
      rescue StandardError => e
        puts "\n[✗] Error: #{e.message}"
        puts "    #{e.class}: #{e.backtrace.first}"
        puts
      end
    end

    puts "\nGoodbye!"
  end


  def show_tools
    puts "\nAvailable MCP Tools:"
    puts '-' * 50
    @tools.each do |tool|
      puts
      puts "#{tool.name}"
      puts "  #{tool.description}"
    end
    puts
  end


  def show_resources
    puts "\nAvailable MCP Resources:"
    puts '-' * 50
    begin
      resources = @mcp_client.resources
      if resources.empty?
        puts '  (no resources available)'
      else
        resources.each do |resource|
          puts
          puts "#{resource.uri}"
          puts "  #{resource.name}" if resource.name
        end
      end
    rescue StandardError => e
      puts "  Error fetching resources: #{e.message}"
    end
    puts
  end


  def show_stats
    puts "\nMemory Statistics:"
    puts '-' * 50

    stats_tool = find_tool(@tools, 'stats')
    unless stats_tool
      puts '  stats tool not available'
      puts
      return
    end

    result = stats_tool.call

    # RubyLLM::MCP::Result#text holds the tool's JSON text
    response = JSON.parse(result.text)

    if response['success']
      robot = response['current_robot']
      stats = response['statistics']

      puts
      puts "Current Robot: #{robot['name']} (id=#{robot['id']})"
      puts "  Working memory: #{robot['memory_summary']['in_working_memory']} nodes"
      puts "  Total nodes: #{robot['memory_summary']['total_nodes']}"
      puts "  With embeddings: #{robot['memory_summary']['with_embeddings']}"
      puts
      puts 'Global Statistics:'
      puts "  Active nodes: #{stats['nodes']['active']}"
      puts "  Deleted nodes: #{stats['nodes']['deleted']}"
      puts "  Total tags: #{stats['tags']['total']}"
      puts "  Total robots: #{stats['robots']['total']}"
    else
      puts "  Error: #{response['error']}"
    end
    puts
  rescue JSON::ParserError => e
    puts "  Error parsing response: #{e.message}"
    puts "  Raw response: #{result.inspect[0..200]}"
    puts
  rescue StandardError => e
    puts "  Error: #{e.message}"
    puts
  end


  def show_tags
    puts "\nTags:"
    puts '-' * 50

    tags_tool = find_tool(@tools, 'list_tags')
    unless tags_tool
      puts '  list_tags tool not available'
      puts
      return
    end

    result = tags_tool.call

    # RubyLLM::MCP::Result#text holds the tool's JSON text
    response = JSON.parse(result.text)

    if response['success']
      tags = response['tags']
      if tags.empty?
        puts '  (no tags found)'
      else
        tags.each do |tag|
          puts "  #{tag['name']} (#{tag['node_count']} nodes)"
        end
      end
    else
      puts "  Error: #{response['error']}"
    end
    puts
  rescue JSON::ParserError => e
    puts "  Error parsing response: #{e.message}"
    puts
  rescue StandardError => e
    puts "  Error: #{e.message}"
    puts
  end


  def clear_chat
    @chat = build_chat

    puts '[✓] Chat history cleared'
    puts
  end


  # A fresh chat with the MCP server's tools attached and tool call logging,
  # told how to use its memory (HTM's startup prompt) and today's date, so
  # it can tell how old a memory is. LM Studio is a local provider, so
  # RubyLLM accepts any model id and LM Studio just-in-time loads the model
  # on the first request.
  def build_chat
    chat = RubyLLM.chat(model: CHAT_MODEL, provider: CHAT_PROVIDER)
    chat.with_instructions("#{HTM::StartupPrompt.render(robot_name: @robot_name, channel: :mcp)}\n" \
                           "Today is #{Time.now.strftime('%A, %B %-d, %Y')}.")
    chat.with_mcp(@mcp_client)
    setup_tool_callbacks(chat)
    chat
  end

  def setup_tool_callbacks(chat)
    chat.before_tool_call do |tool_call|
      puts "\n[Tool Call] #{tool_call.name}"
      puts "  Arguments: #{tool_call.arguments.inspect}"
    end

    chat.after_tool_result do |result|
      puts '[Tool Result]'
      display_result = result.respond_to?(:text) ? result.text.to_s : result.to_s
      display_result = display_result[0..200] + '...' if display_result.length > 200
      puts "  Result: #{display_result}"
      puts
    end
  end


  def cleanup
    @mcp_client&.close
  end
end

# Main entry point
HTMMcpClient.new.run
