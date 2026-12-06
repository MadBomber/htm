# frozen_string_literal: true

require 'ruby-progressbar'
require_relative "../htm"

class HTM
  # Operational commands behind the htm command line (lib/htm/cli/*.rb).
  #
  # Each command is a thin wrapper that parses its arguments and calls one
  # method here. The methods write their report to +out+ and read any
  # confirmation from +input+, so they run the same from the command line,
  # a console or a test.
  #
  # @example
  #   require "htm/admin"
  #   HTM::Admin::DatabaseCommands.stats
  #
  module Admin
    # A command that cannot proceed (a missing file, an unknown path). The
    # task reports the message and exits non-zero.
    class Error < HTM::Error; end

    PROGRESS_FORMAT = '%t: |%B| %c/%C (%p%%) %e'

    # The terminal an admin command talks to: the command reports to +out+
    # and reads confirmations from +input+. Each command module subclasses
    # it with the commands that print, so a test runs one against StringIOs.
    #
    # @example
    #   HTM::Admin::TagCommands::Console.new(out: StringIO.new).tree("ai")
    #
    class Console
      # @return [IO] where the command's report goes
      attr_reader :out

      # @return [IO] where confirmations are read from
      attr_reader :input

      # @param out [IO]
      # @param input [IO]
      # @param assume_yes [Boolean, nil] answer every confirmation "yes" (a --yes flag)
      #
      def initialize(out: $stdout, input: $stdin, assume_yes: nil)
        @out = out
        @input = input
        @assume_yes = assume_yes
      end

      # @return [Boolean] true with assume_yes, else whether the answer to +prompt+ is "yes"
      def confirmed?(prompt) = @assume_yes || Admin.confirmed?(prompt, input:, out: prompt_out)

      # @return [Boolean] whether the user typed "yes" to go ahead
      def proceed? = confirmed?("\nType 'yes' to confirm: ")

      # @return [nil] after reporting a cancelled command
      def cancelled = Admin.cancelled(out)

      # @return [nil] after reporting an aborted command
      def aborted = Admin.aborted(out)

      # @return [nil] after writing +line+
      def say(line) = Admin.say(out, line)

      # Print +title+ on a line of its own, underlined with +width+ "="
      def heading(title, width = 50)
        out.puts "\n#{title}"
        out.puts "=" * width
      end

      # Print +title+ and one line per entry of +counts+ (see Admin.print_counts)
      def print_counts(title, counts) = Admin.print_counts(title, counts, out:)

      # Admin.each_with_progress, reporting to +out+
      def each_with_progress(dataset, title, &) = Admin.each_with_progress(dataset, title, out:, &)

      private

      # Where confirmation prompts are written
      def prompt_out = out
    end

    module_function

    # Connect to the configured HTM database (no-op when already connected)
    def connect! = HTM::SequelConfig.establish_connection!

    # Print +prompt+ and read one line; true only when the answer is "yes"
    #
    # @param prompt [String]
    # @param input [IO] Where the answer is read from
    # @param out [IO] Where the prompt is written
    # @return [Boolean]
    #
    def confirmed?(prompt, input: $stdin, out: $stdout)
      out.print prompt
      out.flush
      input.gets.to_s.strip.casecmp?("yes")
    end

    # Report a cancelled command
    #
    # @param out [IO]
    # @return [nil]
    #
    def cancelled(out) = say(out, "Cancelled.")

    # Report an aborted command
    #
    # @param out [IO]
    # @return [nil]
    #
    def aborted(out) = say(out, "Aborted.")

    # Write +line+ to +out+
    #
    # @return [nil]
    #
    def say(out, line)
      out.puts line
      nil
    end

    # Yield each record of +dataset+ under a ruby-progressbar bar with an
    # ETA. A record whose block raises is counted as failed and logged on
    # the bar; the rest carry on. Each record's changes commit as the block
    # finishes them (see each_by_id).
    #
    # @param dataset [Sequel::Dataset]
    # @param title [String] Progress bar title
    # @param out [IO]
    # @yieldparam record [Sequel::Model]
    # @yieldparam bar [ProgressBar::Base] For warnings (bar.log)
    # @return [Hash] { ok: Integer, failed: Integer }
    #
    def each_with_progress(dataset, title, out: $stdout)
      bar = ProgressBar.create(total: dataset.count, format: PROGRESS_FORMAT, title:, output: out, smoothing: 0.5)
      counts = { ok: 0, failed: 0 }

      each_by_id(dataset) do |record|
        yield record, bar
        counts[:ok] += 1
      rescue StandardError => e
        counts[:failed] += 1
        bar.log "  Error on node #{record.id}: #{e.message}"
      ensure
        bar.increment
      end

      bar.finish
      counts
    end

    # Yield each record of +dataset+ in id order, fetching +batch_size+ at a
    # time by keyset (id > last id seen).
    #
    # Not Sequel's paged_each: that holds one transaction open for the whole
    # loop, so hours of LLM enrichment stayed uncommitted (and rolled back on
    # any crash). Keyset paging also survives a block that removes records
    # from +dataset+ (filling in the very column it filters on), which
    # OFFSET paging would skip.
    #
    # @param dataset [Sequel::Dataset] a dataset of rows with an +id+ column
    # @param batch_size [Integer]
    # @yieldparam record [Sequel::Model]
    # @return [void]
    #
    def each_by_id(dataset, batch_size: 100)
      id = Sequel.qualify(dataset.first_source_alias, :id)
      last_id = nil

      loop do
        page = (last_id ? dataset.where(id > last_id) : dataset).order(id).limit(batch_size).all
        break if page.empty?

        page.each { yield it }
        last_id = page.last.id
      end
    end

    # Print +title+, then one indented "Label: value" line per entry of +counts+
    #
    # @param title [String]
    # @param counts [Hash{String => Object}] label => value, printed in order
    # @param out [IO]
    # @return [void]
    #
    def print_counts(title, counts, out: $stdout)
      out.puts title
      counts.each { |label, value| out.puts "  #{label}: #{value}" }
    end

    # @return [Float, Integer] +part+ as a percentage of +whole+ (one decimal), 0 when +whole+ is zero
    def percentage(part, whole)
      return 0 if whole.zero?

      ((part.to_f / whole) * 100).round(1)
    end

    # @return [String] How long before +now+ +time+ was, e.g. "3 hours ago"
    def time_ago(time, now: Time.now)
      seconds = now - time
      case seconds
      when 0...60      then "#{seconds.to_i} seconds ago"
      when 60...3600   then "#{(seconds / 60).to_i} minutes ago"
      when 3600...86_400 then "#{(seconds / 3600).to_i} hours ago"
      else "#{(seconds / 86_400).to_i} days ago"
      end
    end

    # Generate and store +node+'s embedding
    #
    # @param node [HTM::Models::Node]
    # @return [HTM::Models::Node]
    #
    def embed!(node)
      result = HTM::EmbeddingService.generate(node.content)
      node.update(embedding: result[:storage_embedding], embedding_dimension: result[:dimension])
    end

    # Extract +node+'s propositions and store each as a proposition node
    # linked to +robot+, with its own embedding; text already stored is
    # skipped as the background job skips it
    # (GeneratePropositionsJob.store_proposition). The propositions then
    # inherit the entities +node+ mentions, as they do after the job. An
    # embedding failure is reported through +warn+ and does not stop the rest.
    #
    # @param node [HTM::Models::Node] The source node
    # @param robot [HTM::Models::Robot] Robot the proposition nodes are linked to
    # @param warn [#call] Receives a warning message
    # @return [Integer] Proposition nodes created or revived
    #
    def extract_propositions!(node, robot, warn: ->(_message) {})
      job = HTM::Jobs::GeneratePropositionsJob
      embed = ->(proposition) { embed_reporting!(proposition, warn) }
      created = HTM::PropositionService.extract(node.content).uniq.count do |text|
        job.store_proposition(text, source: node, robot_id: robot.id, &embed)
      end
      HTM::EntityPropagation.to_propositions(node)
      created
    end

    # Embed +node+, reporting a failure through +warn+ instead of raising
    #
    # @param node [HTM::Models::Node]
    # @param warn [#call] Receives a warning message
    def embed_reporting!(node, warn)
      embed!(node)
    rescue StandardError => e
      warn.call("  Warning: Embedding failed for proposition #{node.id}: #{e.message}")
    end

    # The robot proposition nodes are linked to: the first robot, or a new one named +name+
    def proposition_robot(name)
      HTM::Models::Robot.first || HTM::Models::Robot.create(name:)
    end
  end
end

require_relative "admin/database_commands"
require_relative "admin/enrich_commands"
require_relative "admin/tag_commands"
require_relative "admin/tag_graph"
require_relative "admin/entity_commands"
require_relative "admin/entity_graph"
require_relative "admin/file_commands"
require_relative "admin/memory_commands"
require_relative "admin/yard_docs"
