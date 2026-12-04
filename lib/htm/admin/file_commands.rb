# frozen_string_literal: true

class HTM
  module Admin
    # The `asgard files ...` commands: load markdown files into long-term
    # memory and keep them in sync
    #
    # The module functions are the task entry points and the helpers that
    # print nothing; Console runs the commands against a given terminal and
    # memory.
    module FileCommands
      ROBOT_NAME = "FileLoader"

      # Chunk counts load_totals reports, by the HTM#load_file result key they sum
      CHUNK_TOTALS = { created: :chunks_created, updated: :chunks_updated, deleted: :chunks_deleted }.freeze

      # list's note per sync_state
      LIST_NOTES = { missing: " [missing]", needs_sync: " [needs sync]", synced: "" }.freeze

      # info's "Needs sync" value per sync_state
      INFO_NOTES = { missing: 'File missing!', needs_sync: 'Yes', synced: 'No' }.freeze

      module_function

      # Load one markdown file (see Console#load)
      def load(path, force: nil) = Console.new.load(path, force:)

      # Load every file matching +pattern+ under +path+ (see Console#load_dir)
      def load_dir(path, pattern: '**/*.md', force: nil) = Console.new.load_dir(path, pattern:, force:)

      # Print every loaded file source (see Console#list)
      def list = Console.new.list

      # Print the details of one loaded file (see Console#info)
      def info(path) = Console.new.info(path)

      # Soft delete the chunks loaded from +path+ (see Console#unload)
      def unload(path) = Console.new.unload(path)

      # Reload every loaded file that changed on disk (see Console#sync)
      def sync = Console.new.sync

      # Print totals over every loaded file (see Console#stats)
      def stats = Console.new.stats

      # @return [HTM] the robot the files are loaded as
      def htm
        Admin.connect!
        HTM.new(robot_name: ROBOT_NAME)
      end

      # @return [String] "created, updated, deleted" counts of one load result
      def chunk_summary(result)
        "#{result[:chunks_created]} created, #{result[:chunks_updated]} updated, #{result[:chunks_deleted]} deleted"
      end

      # @return [Symbol] :missing, :needs_sync or :synced for a file source
      def sync_state(source)
        path = source.file_path
        return :missing unless File.exist?(path)

        source.needs_sync?(File.mtime(path)) ? :needs_sync : :synced
      end

      # Totals over HTM#load_directory's results
      #
      # @return [Hash] { files:, skipped:, created:, updated:, deleted: }
      #
      def load_totals(results)
        files = results.size
        loaded = results.reject { it[:skipped] }
        { files:, skipped: files - loaded.size, **CHUNK_TOTALS.transform_values { sum_of(loaded, it) } }
      end

      # @return [Integer] the sum of +key+ over +results+
      def sum_of(results, key) = results.sum { it[key] }

      # @return [Array<String>] list's two lines for +source+
      def source_lines(source)
        synced = source.last_synced_at&.strftime('%Y-%m-%d %H:%M')
        ["  #{source.file_path}",
         "    ID: #{source.id} | Chunks: #{source.chunks.count} | Last synced: #{synced}#{LIST_NOTES.fetch(sync_state(source))}"]
      end

      # @return [Hash{String => Object}] info's details of +source+, by label
      def source_details(source)
        {
          'ID' => source.id,
          'File size' => "#{source.file_size} bytes",
          'Last synced' => source.last_synced_at,
          'Needs sync' => INFO_NOTES.fetch(sync_state(source)),
          'Created' => source.created_at
        }
      end

      # @return [Hash] { files:, chunks:, needs_sync:, missing: } over every loaded file
      def file_totals
        states = HTM::Models::FileSource.all.map { sync_state(it) }.tally
        {
          files: HTM::Models::FileSource.count,
          chunks: HTM::Models::Node.exclude(source_id: nil).count,
          needs_sync: states.fetch(:needs_sync, 0),
          missing: states.fetch(:missing, 0)
        }
      end

      # @return [Hash{String => Object}] the counts of one HTM#load_file result, by label
      def load_counts(result)
        {
          'File source ID' => result[:file_source_id],
          'Chunks created' => result[:chunks_created],
          'Chunks updated' => result[:chunks_updated],
          'Chunks deleted' => result[:chunks_deleted]
        }
      end

      # @return [Array<String>] stats' lines on missing files and chunks per file, when they apply
      def stat_notes(totals)
        files, chunks, missing = totals.values_at(:files, :chunks, :missing)
        [
          ("  Missing files: #{missing}" if missing.positive?),
          ("  Average chunks per file: #{(chunks.to_f / files).round(1)}" if files.positive?)
        ].compact
      end

      # @return [HTM::Models::FileSource, nil] the source loaded from +path+, as given or expanded
      def find_source(path)
        HTM::Models::FileSource.first(file_path: path) || HTM::Models::FileSource.first(file_path: File.expand_path(path))
      end

      # @return [String] the first 60 characters of +content+ on one line
      def preview(content)
        text = content[0..60].tr("\n", " ")
        content.length > 60 ? "#{text}..." : text
      end

      # The `asgard files ...` commands, reporting to +out+ and loading
      # through +memory+ (an HTM; the FileLoader robot when nil)
      #
      # @example
      #   HTM::Admin::FileCommands::Console.new(out: StringIO.new, memory: htm).load("docs/guide.md")
      #
      class Console < Admin::Console
        # @param memory [HTM, nil]
        def initialize(memory: nil, **)
          super(**)
          @memory = memory
        end

        # Load one markdown file
        #
        # @return [Hash] HTM#load_file's result
        # @raise [HTM::Admin::Error] when +path+ is not a file
        #
        def load(path, force: nil)
          raise Admin::Error, "Error: File not found: #{path}" unless File.file?(path.to_s)

          out.puts "Loading file: #{path}#{' (force)' if force}"
          result = memory.load_file(path, force:)
          if result[:skipped]
            out.puts "Skipped: File unchanged since last sync.", "Use --force to reload anyway."
          else
            print_counts("Loaded successfully:", FileCommands.load_counts(result))
          end
          result
        end

        # Load every file matching +pattern+ under +path+
        #
        # @return [Array<Hash>] HTM#load_directory's results
        # @raise [HTM::Admin::Error] when +path+ is not a directory
        #
        def load_dir(path, pattern: '**/*.md', force: nil)
          raise Admin::Error, "Error: Directory not found: #{path}" unless File.directory?(path.to_s)

          out.puts "Loading files from: #{path}", "Pattern: #{pattern}#{' (force)' if force}", ""
          memory.load_directory(path, pattern:, force:).tap { report_load_dir(it) }
        end

        # Print every loaded file source
        #
        # @return [Integer] how many there are
        #
        def list
          Admin.connect!
          sources = HTM::Models::FileSource.order(:file_path).all
          count = sources.size
          if count.zero?
            out.puts "No files loaded."
            return 0
          end

          out.puts "Loaded files (#{count}):"
          out.puts "-" * 80
          sources.each { out.puts FileCommands.source_lines(it) }
          count
        end

        # Print the details of one loaded file
        #
        # @return [HTM::Models::FileSource]
        # @raise [HTM::Admin::Error] when +path+ was never loaded
        #
        def info(path)
          Admin.connect!
          source = FileCommands.find_source(path) or raise Admin::Error, "Error: File not loaded: #{path}"

          out.puts "File: #{source.file_path}"
          print_counts("-" * 60, FileCommands.source_details(source))
          out.puts
          print_frontmatter(source.frontmatter)
          print_chunks(source.chunks)
          source
        end

        # Soft delete the chunks loaded from +path+
        #
        # @return [Integer] chunks unloaded (0 when +path+ was never loaded)
        #
        def unload(path)
          count = memory.unload_file(path)
          out.puts count.positive? ? "Unloaded: #{path} (#{count} chunks)" : "File not found: #{path}"
          count
        end

        # Reload every loaded file that changed on disk
        #
        # @return [Hash] { synced:, skipped:, missing: }
        #
        def sync
          loader = memory
          sources = HTM::Models::FileSource.all
          if sources.empty?
            out.puts "No files loaded."
            return { synced: 0, skipped: 0, missing: 0 }
          end

          totals = sync_all(sources, loader)
          print_counts("Summary:", {
            'Synced' => totals[:synced],
            'Skipped (unchanged)' => totals[:skipped],
            'Missing files' => totals[:missing]
          })
          totals
        end

        # Print totals over every loaded file
        #
        # @return [Hash] { files:, chunks:, needs_sync:, missing: }
        #
        def stats
          Admin.connect!
          totals = FileCommands.file_totals
          out.puts "File Loading Statistics"
          print_counts("=" * 40, {
            'Total files loaded' => totals[:files],
            'Total chunks' => totals[:chunks],
            'Files needing sync' => totals[:needs_sync]
          })
          FileCommands.stat_notes(totals).each { out.puts it }
          totals
        end

        private

        # @return [HTM] the memory files are loaded into
        def memory = @memory ||= FileCommands.htm

        def report_load_dir(results)
          results.reject { it[:skipped] }.each { out.puts "  #{it[:file_path]}: #{FileCommands.chunk_summary(it)}" }
          totals = FileCommands.load_totals(results)
          out.puts
          print_counts("Summary:", {
            'Files processed' => totals[:files],
            'Files skipped (unchanged)' => totals[:skipped],
            'Total chunks created' => totals[:created],
            'Total chunks updated' => totals[:updated],
            'Total chunks deleted' => totals[:deleted]
          })
        end

        def print_frontmatter(frontmatter)
          return if frontmatter.empty?

          out.puts "Frontmatter:"
          frontmatter.each { |key, value| out.puts "  #{key}: #{value}" }
          out.puts
        end

        def print_chunks(chunks)
          out.puts "Chunks (#{chunks.count}):"
          chunks.each_with_index { |chunk, idx| out.puts "  [#{idx}] #{FileCommands.preview(chunk.content)}" }
        end

        # Sync each of +sources+ through +loader+
        #
        # @return [Hash] { synced:, skipped:, missing: }
        #
        def sync_all(sources, loader)
          out.puts "Syncing #{sources.size} files...", ""
          totals = { synced: 0, skipped: 0, missing: 0 }
          sources.each { totals[sync_source(it, loader)] += 1 }
          out.puts
          totals
        end

        # Reload +source+ if it changed; returns :synced, :skipped or :missing
        def sync_source(source, loader)
          path = source.file_path
          case FileCommands.sync_state(source)
          when :missing
            out.puts "  [missing] #{path}"
            :missing
          when :synced then :skipped
          else
            out.puts "  [synced] #{path}: #{FileCommands.chunk_summary(loader.load_file(path))}"
            :synced
          end
        end
      end
    end
  end
end
