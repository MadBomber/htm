# frozen_string_literal: true

# The helpers of the development console (bin/console): .irbrc includes
# this module at the top level, so every method here is a console command
# and every constant a shortcut. Type htm_help for the list.
#
# They print for a person at a prompt; the methods that list things
# return nil so IRB does not echo the list again.
#
module ConsoleHelpers
  # Model shortcuts: Node is HTM::Models::Node, and so on
  MODELS = %i[Node Tag NodeTag Robot RobotNode FileSource].freeze

  # Defines the model shortcuts here, so the commands and whatever includes
  # this module can use them. HTM loads its models when it connects to the
  # database, so this runs after that; until then it does nothing.
  #
  # @return [Array<Symbol>] the shortcuts now defined
  def self.define_model_shortcuts!
    return [] unless HTM.const_defined?(:Models)

    MODELS.each { const_set(it, HTM::Models.const_get(it)) unless const_defined?(it, false) }
  end

  def self.included(_base) = define_model_shortcuts!
  def self.extended(_object) = define_model_shortcuts!

  ROOT = File.expand_path("..", __dir__)
  PREVIEW = 60

  # ── HTM instances, built on first use ────────────────────────────────────

  def htm        = @htm ||= HTM.new(robot_name: "IRB Console")
  def user       = @user ||= HTM.new(robot_name: "User")
  def assistant  = @assistant ||= HTM.new(robot_name: "Assistant")
  def researcher = @researcher ||= HTM.new(robot_name: "Researcher")
  def coder      = @coder ||= HTM.new(robot_name: "Coder")

  # ── RubyLLM ──────────────────────────────────────────────────────────────

  def llm(provider: :lms)
    HTM.config.configure_ruby_llm(provider)
    RubyLLM
  end

  def chat(message, model: 'openai/gpt-oss-20b', provider: :lms)
    llm(provider:).chat(model:, provider:).ask(message).content
  end

  def embed(text, model: 'text-embedding-nomic-embed-text-v1.5', provider: :lms)
    llm(provider:).embed(text, model:, provider:).vectors
  end

  # ── Database ─────────────────────────────────────────────────────────────

  def db_stats
    puts <<~STATS

      === Database Statistics ===
      Nodes:       #{Node.count} (#{Node.deleted.count} deleted)
      Tags:        #{Tag.count}
      NodeTags:    #{NodeTag.count}
      Robots:      #{Robot.count}
      RobotNodes:  #{RobotNode.count}
      FileSources: #{FileSource.count}

    STATS
  end

  def health   = HTM::Observability.health_check
  def healthy? = HTM::Observability.healthy?

  # ── Nodes ────────────────────────────────────────────────────────────────

  def recent_nodes(limit = 5)
    puts "\n=== Recent Nodes ==="
    Node.recent.limit(limit).all.each { puts node_summary(it) }
    nil
  end

  def recent_by_robot(robot_name, limit = 10)
    robot = Robot.first(name: robot_name)
    return puts("Robot '#{robot_name}' not found") unless robot

    puts "\n=== Recent Nodes by #{robot_name} ==="
    robot.recent_nodes(limit).each { puts "Node #{it.id}: #{preview(it.content)}" }
    nil
  end

  # Prints everything about one node (deleted ones too) and returns it
  def node_info(node_id)
    node = Node.with_deleted.first(id: node_id)
    return puts("Node #{node_id} not found") unless node

    puts node_details(node)
    node
  end

  # @param timeframe [Range<Time>] e.g. today, last_week
  # @return [Sequel::Dataset] the nodes stored in it
  def nodes_in(timeframe) = Node.where(created_at: timeframe)

  # ── Tags ─────────────────────────────────────────────────────────────────

  def tag_tree(prefix = nil)
    puts Tag.tree_string(prefix ? Tag.with_prefix(prefix) : Tag.dataset)
    nil
  end

  def recent_tags(limit = 10)
    puts "\n=== Recent Tags ==="
    Tag.order(Sequel.desc(:created_at)).limit(limit).all.each { puts tag_line(it.name, it.usage_count) }
    nil
  end

  def popular_tags(limit = 20)
    puts "\n=== Popular Tags ==="
    Tag.popular_tags(limit).each { puts tag_line(it.name, it[:usage_count]) }
    nil
  end

  # Tags whose name contains +pattern+, whatever its case
  def search_tags(pattern)
    puts "\n=== Tags matching '#{pattern}' ==="
    like = "%#{HTM::SqlBuilder.sanitize_like_pattern(pattern)}%"
    Tag.where(Sequel.ilike(:name, like)).order(:name).all.each { puts tag_line(it.name, it.usage_count) }
    nil
  end

  # ── Robots ───────────────────────────────────────────────────────────────

  def list_robots
    puts "\n=== Robots ==="
    Robot.order(:name).all.each { puts "#{it.name} (#{it.node_count} nodes) - created #{it.created_at}" }
    nil
  end

  # ── Memory ───────────────────────────────────────────────────────────────

  # Stores +content+ as the console robot and returns the node; +options+
  # are HTM#remember's (metadata:, occurred_at:, status:, entities:, ...)
  def remember(content, tags: [], **)
    node = Node[htm.remember(content, tags:, **)]
    puts "✓ Created node #{node.id}"
    node
  end

  # @return [Array<String>] contents, or with raw: true the full rows
  def recall(query, limit: 5, raw: false, **) = htm.recall(query, limit:, raw:, **)

  # @return [Array<Hash>] full rows; strategy is :hybrid, :vector or :fulltext
  def search(query, strategy: :hybrid, limit: 10) = htm.recall(query, strategy:, limit:, raw: true)

  # @return [Array<Node>] the nodes nearest by embedding, closest first
  def similar_to(node_id, limit: 5) = Node.with_pk!(node_id).nearest_neighbors(limit:)

  # ── Timeframes (ranges of Time) ──────────────────────────────────────────

  def today     = HTM::Timeframe.normalize("today")
  def yesterday = HTM::Timeframe.normalize("yesterday")
  def this_week = HTM::Timeframe.normalize("this week")
  def last_week = HTM::Timeframe.normalize("last week")

  # ── Files ────────────────────────────────────────────────────────────────

  def load_file(path, force: false) = htm.load_file(path, force:)

  def load_directory(path, pattern: '**/*.md', force: false) = htm.load_directory(path, pattern:, force:)

  def loaded_files
    puts "\n=== Loaded Files ==="
    FileSource.order(:file_path).all.each do |source|
      puts "#{source.file_path} (#{source.chunks.count} chunks, #{source.needs_sync? ? 'needs sync' : 'synced'})"
    end
    nil
  end

  # ── Utilities ────────────────────────────────────────────────────────────

  # Loads lib/htm.rb again and forgets the HTM instances built so far
  def reload!
    puts "Reloading HTM library..."
    load File.join(ROOT, "lib/htm.rb")
    @htm = @user = @assistant = @researcher = @coder = nil
    puts "✓ Reloaded"
  end

  def htm_help
    puts HELP
    nil
  end

  # ── What the commands above print ────────────────────────────────────────

  # +text+ on one line, cut to PREVIEW characters
  def preview(text)
    line = text.to_s.gsub(/\s+/, " ").strip
    line.length > PREVIEW ? "#{line[0, PREVIEW]}..." : line
  end

  # "✓ (768d)" or "✗"
  def embedding_mark(node)
    vector = node.embedding
    vector ? "✓ (#{vector.size}d)" : "✗"
  end

  def tag_line(name, count) = "#{name} (#{count} nodes)"

  def node_summary(node)
    tags = node.tag_names
    <<~NODE
      Node #{node.id}: #{preview(node.content)}
        Tags: #{tags.empty? ? '(no tags)' : tags.join(', ')}
        Embedding: #{embedding_mark(node)}
        Created: #{node.created_at}

    NODE
  end

  def node_details(node)
    <<~NODE

      === Node #{node.id} ===
      Content: #{node.content}
      Status: #{node.epistemic_status} (confidence #{node.confidence || 'unrated'})
      Tokens: #{node.token_count}
      Created: #{node.created_at}
      Occurred: #{node.occurred_at || '(not known)'}
      Last Accessed: #{node.last_accessed || '(never)'} (#{node.access_count} times)
      Embedding: #{embedding_mark(node)}
      Source: #{node.file_source&.file_path || '(not from a file)'}
      Deleted: #{node.deleted_at ? "Yes (#{node.deleted_at})" : 'No'}
      Metadata: #{node.metadata.to_h}

      Tags:
      #{bullets(node.tag_names, 'tags')}

      Robots:
      #{bullets(node.robots.map(&:name), 'robots')}

    NODE
  end

  # "  - a\n  - b", or "  (no tags)"
  def bullets(names, what) = names.empty? ? "  (no #{what})" : names.map { "  - #{it}" }.join("\n")

  HELP = <<~HELP

    ============================================================
      HTM Interactive Console
    ============================================================

    ROBOT INSTANCES (built on first use):
      htm          - Default console instance
      user         - "User" robot (the human)
      assistant    - "Assistant" robot
      researcher   - "Researcher" robot
      coder        - "Coder" robot

    MODEL CONSTANTS:
      Node, Tag, NodeTag, Robot, RobotNode, FileSource

    MEMORY OPERATIONS:
      remember(content, tags:, metadata:, ...)  - returns the node
      recall(query, limit:, raw:, ...)          - contents (rows with raw: true)
      search(query, strategy:, limit:)          - rows; :hybrid, :vector or :fulltext
      similar_to(node_id, limit:)               - nearest nodes by embedding

    NODE EXPLORATION:
      recent_nodes(limit)
      recent_by_robot(robot_name, limit)
      node_info(node_id)
      nodes_in(timeframe)                       - a dataset: nodes_in(today).count

    TAG EXPLORATION:
      tag_tree(prefix)
      recent_tags(limit)
      popular_tags(limit)
      search_tags(pattern)

    ROBOT EXPLORATION:
      list_robots

    FILE LOADING:
      load_file(path, force:)
      load_directory(path, pattern:, force:)
      loaded_files

    TIMEFRAME HELPERS (ranges of Time):
      today, yesterday, this_week, last_week

    RUBYLLM:
      llm(provider:)                    - RubyLLM module, configured for provider (default :lms)
      chat(message, model:, provider:)  - Quick chat
      embed(text, model:, provider:)    - Generate embedding vector

    DATABASE:
      db_stats     - Show table counts
      health       - Full health check
      healthy?     - Quick boolean check

    UTILITIES:
      reload!      - Reload HTM library
      htm_help     - Show this help

  HELP
end
