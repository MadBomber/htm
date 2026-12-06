# frozen_string_literal: true

require 'json'
require 'logger'
require_relative '../node_view'

class HTM
  module Admin
    # The commands that work on memory itself from the command line: recall,
    # remember, show, forget, restore, tag, the working memory, tag searches
    # and entities (htm recall, htm remember, htm wm ..., htm tags search,
    # htm entities ..., ...).
    #
    # The module functions parse command-line input; the Console classes
    # under it run the commands against a terminal and a robot's memory and
    # print text, or JSON with json: true.
    module MemoryCommands
      # The robot the command line remembers and recalls as, unless --robot
      # or HTM_ROBOT_NAME names another
      DEFAULT_ROBOT = 'htm_cli'

      # Characters of content a result shows unless --full
      PREVIEW_LENGTH = 300

      module_function

      # @return [String] +name+, else HTM_ROBOT_NAME, else DEFAULT_ROBOT
      def robot_name(name = nil) = [name, ENV.fetch('HTM_ROBOT_NAME', nil), DEFAULT_ROBOT].compact.first

      # Send HTM's and RubyLLM's logging to $stderr so it never mixes with
      # a command's output: warnings only unless +level+ says otherwise
      def log_to_stderr!(level = Logger::WARN)
        logger = Logger.new($stderr, level:)
        logger.formatter = proc { |severity, _time, _progname, msg| "#{severity}: #{msg}\n" }
        HTM.configure { it.logger = logger }
        RubyLLM.config.logger = logger if defined?(RubyLLM)
        logger
      end

      # Metadata from --metadata key:value pairs. A value that reads as JSON
      # (2, true, null, "x", [1]) becomes that value, so it matches the type
      # stored in the node; anything else stays a string.
      #
      # @param pairs [Hash{String => String}, nil]
      # @return [Hash{String => Object}]
      #
      def parse_metadata(pairs) = pairs.to_h.transform_values { json_value(it) }

      def json_value(text)
        JSON.parse(text)
      rescue JSON::ParserError
        text
      end

      # The text a command works on: its words joined by spaces, or +input+
      # (stdin) when there are none or the only one is "-"
      #
      # @raise [HTM::Admin::Error] when there is no text
      #
      def read_text(words, input: $stdin)
        text = words.empty? || words == ['-'] ? read_input(input) : words.join(' ')
        text = text.to_s.strip
        raise Admin::Error, 'Error: no text given (pass it as arguments or on stdin)' if text.empty?

        text
      end

      def read_input(input) = input.tty? ? nil : input.read

      # @return [Time] the purge cutoff: +before+ (ISO8601) when given, else +days+ ago
      # @raise [ArgumentError] for an unparseable +before+
      def cutoff(days:, before: nil) = before ? Time.parse(before) : Time.now - (days.to_i * 86_400)

      # @return [String] +content+ on one line, cut to +length+ characters
      def preview(content, length = PREVIEW_LENGTH)
        text = content.to_s.gsub(/\s+/, ' ').strip
        text.length > length ? "#{text[0, length]}..." : text
      end

      # @return [String] "3 nodes", "1 node"
      def plural(count, noun) = "#{count} #{noun}#{'s' unless count == 1}"

      # @return [String] an ISO8601 time as "YYYY-MM-DD HH:MM", or "-"
      def short_time(iso) = iso ? iso.to_s[0, 16].tr('T', ' ') : '-'

      # "#12, #15"
      def id_list(ids) = Array(ids).map { "##{it}" }.join(', ')

      # How a memory is known, as printed: "stated", "inferred 0.60"; nil without a status
      def knowledge(status, confidence)
        return unless status

        name = status.to_s
        word = HTM::Epistemics::WORDS.fetch(name, name)
        confidence ? Kernel.format('%<word>s %<confidence>.2f', word:, confidence:) : word
      end

      # The memory commands' shared terminal: the robot's HTM, JSON or text
      # output, and how a node or result is printed
      class Base < Admin::Console
        # @param robot [String, nil] robot name (see MemoryCommands.robot_name)
        # @param json [Boolean, nil] print JSON instead of text
        # @param full [Boolean, nil] print whole contents instead of previews
        # @param memory [HTM, nil] the memory to use (a test's); built from +robot+ when nil
        #
        def initialize(robot: nil, json: nil, full: nil, memory: nil, **)
          super(**)
          @robot = robot
          @json = json
          @full = full
          @memory = memory
        end

        private

        # Confirmation prompts go to $stderr under --json so stdout stays JSON
        def prompt_out = @json ? $stderr : out

        def cancelled = Admin.cancelled(prompt_out)

        # @return [HTM] the robot's memory
        def memory
          @memory ||= begin
            Admin.connect!
            HTM.new(robot_name: MemoryCommands.robot_name(@robot))
          end
        end

        def long_term_memory = memory.long_term_memory

        # The entity a command-line NAME (a name, an alias or an id) stands for
        #
        # @param type [String, nil] entity type, for a name several types share
        # @param option [String] the command's option that takes the type
        # @return [HTM::Models::Entity]
        # @raise [HTM::NotFoundError, HTM::Admin::Error] for an unknown or shared name
        def entity_named(name, type = nil, **option)
          memory
          EntityCommands.find(name, type, **option)
        end

        # @return [Hash] +entity+ as { id:, name:, type: }
        def brief(entity) = HTM::EntityMemory::Facts.brief(entity)

        # Print +data+ as JSON, or run the block to print it as text
        #
        # @return [Hash] +data+
        #
        def report(data)
          @json ? out.puts(JSON.pretty_generate(data)) : yield
          data
        end

        # Print each entry, or +empty+ when there are none
        def print_entries(entries, empty)
          return out.puts(empty) if entries.empty?

          entries.each { print_entry(it) }
        end

        # One node or result: a heading line, its tags and its content
        def print_entry(entry)
          out.puts
          out.puts entry_heading(entry), Text.entry_lines(entry), content_lines(entry[:content])
        end

        def entry_heading(entry)
          scores = entry.slice(:score, :relevance, :weight, :remember_count).compact.map { |key, value| "#{key} #{value}" }
          knowledge = Text.knowledge(entry)
          ["[#{entry[:id]}]", MemoryCommands.short_time(entry[:occurred_at] || entry[:created_at]), knowledge, *scores]
            .compact.join('  ')
        end

        def content_lines(content)
          text = @full ? content.to_s : MemoryCommands.preview(content)
          text.lines.map { "    #{it.chomp}" }
        end

        # Print +pairs+ as aligned "label: value" lines under +title+
        def print_pairs(title, pairs)
          out.puts title
          width = pairs.keys.map(&:length).max.to_i
          pairs.each { |label, value| out.puts "  #{label.ljust(width)}  #{value}" }
        end
      end
    end
  end
end

require_relative 'memory_commands/text'
require_relative 'memory_commands/entity_lines'
require_relative 'memory_commands/search'
require_relative 'memory_commands/edit'
require_relative 'memory_commands/working_memory'
require_relative 'memory_commands/tag_search'
require_relative 'memory_commands/entities'
