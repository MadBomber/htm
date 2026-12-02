# frozen_string_literal: true

class HTM
  module Admin
    # The `asgard files ...` commands: load markdown files into long-term
    # memory and keep them in sync
    module FileCommands
      ROBOT_NAME = "FileLoader"

      module_function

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
        return :missing unless File.exist?(source.file_path)

        source.needs_sync?(File.mtime(source.file_path)) ? :needs_sync : :synced
      end

      # Load one markdown file
      #
      # @return [Hash] HTM#load_file's result
      # @raise [HTM::Admin::Error] when +path+ is not a file
      #
      def load(path, force: false, out: $stdout, memory: nil)
        raise Admin::Error, "Error: File not found: #{path}" unless File.file?(path.to_s)

        out.puts "Loading file: #{path}#{' (force)' if force}"
        result = (memory || htm).load_file(path, force:)
        if result[:skipped]
          out.puts "Skipped: File unchanged since last sync."
          out.puts "Use --force to reload anyway."
        else
          out.puts "Loaded successfully:"
          out.puts "  File source ID: #{result[:file_source_id]}"
          out.puts "  Chunks created: #{result[:chunks_created]}"
          out.puts "  Chunks updated: #{result[:chunks_updated]}"
          out.puts "  Chunks deleted: #{result[:chunks_deleted]}"
        end
        result
      end

      # Totals over HTM#load_directory's results
      #
      # @return [Hash] { files:, skipped:, created:, updated:, deleted: }
      #
      def load_totals(results)
        loaded = results.reject { it[:skipped] }
        {
          files: results.size,
          skipped: results.size - loaded.size,
          created: loaded.sum { it[:chunks_created] },
          updated: loaded.sum { it[:chunks_updated] },
          deleted: loaded.sum { it[:chunks_deleted] }
        }
      end

      # Load every file matching +pattern+ under +path+
      #
      # @return [Array<Hash>] HTM#load_directory's results
      # @raise [HTM::Admin::Error] when +path+ is not a directory
      #
      def load_dir(path, pattern: '**/*.md', force: false, out: $stdout, memory: nil)
        raise Admin::Error, "Error: Directory not found: #{path}" unless File.directory?(path.to_s)

        out.puts "Loading files from: #{path}"
        out.puts "Pattern: #{pattern}#{' (force)' if force}"
        out.puts
        results = (memory || htm).load_directory(path, pattern:, force:)
        results.reject { it[:skipped] }.each { out.puts "  #{it[:file_path]}: #{chunk_summary(it)}" }

        totals = load_totals(results)
        out.puts
        out.puts "Summary:"
        out.puts "  Files processed: #{totals[:files]}"
        out.puts "  Files skipped (unchanged): #{totals[:skipped]}"
        out.puts "  Total chunks created: #{totals[:created]}"
        out.puts "  Total chunks updated: #{totals[:updated]}"
        out.puts "  Total chunks deleted: #{totals[:deleted]}"
        results
      end

      # Print every loaded file source
      #
      # @return [Integer] how many there are
      #
      def list(out: $stdout)
        Admin.connect!
        sources = HTM::Models::FileSource.order(:file_path).all
        if sources.empty?
          out.puts "No files loaded."
          return 0
        end

        out.puts "Loaded files (#{sources.size}):"
        out.puts "-" * 80
        sources.each do |source|
          note = { missing: " [missing]", needs_sync: " [needs sync]", synced: "" }.fetch(sync_state(source))
          out.puts "  #{source.file_path}"
          out.puts "    ID: #{source.id} | Chunks: #{source.chunks.count} | " \
                   "Last synced: #{source.last_synced_at&.strftime('%Y-%m-%d %H:%M')}#{note}"
        end
        sources.size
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

      # Print the details of one loaded file
      #
      # @return [HTM::Models::FileSource]
      # @raise [HTM::Admin::Error] when +path+ was never loaded
      #
      def info(path, out: $stdout)
        Admin.connect!
        source = find_source(path) or raise Admin::Error, "Error: File not loaded: #{path}"

        out.puts "File: #{source.file_path}"
        out.puts "-" * 60
        out.puts "  ID: #{source.id}"
        out.puts "  File size: #{source.file_size} bytes"
        out.puts "  Last synced: #{source.last_synced_at}"
        out.puts "  Needs sync: #{{ missing: 'File missing!', needs_sync: 'Yes', synced: 'No' }.fetch(sync_state(source))}"
        out.puts "  Created: #{source.created_at}"
        out.puts
        print_frontmatter(source.frontmatter, out)

        chunks = source.chunks
        out.puts "Chunks (#{chunks.count}):"
        chunks.each_with_index { |chunk, idx| out.puts "  [#{idx}] #{preview(chunk.content)}" }
        source
      end

      def print_frontmatter(frontmatter, out)
        return if frontmatter.empty?

        out.puts "Frontmatter:"
        frontmatter.each { |key, value| out.puts "  #{key}: #{value}" }
        out.puts
      end

      # Soft delete the chunks loaded from +path+
      #
      # @return [Integer] chunks unloaded (0 when +path+ was never loaded)
      #
      def unload(path, out: $stdout, memory: nil)
        count = (memory || htm).unload_file(path)
        out.puts count.positive? ? "Unloaded: #{path} (#{count} chunks)" : "File not found: #{path}"
        count
      end

      # Reload every loaded file that changed on disk
      #
      # @return [Hash] { synced:, skipped:, missing: }
      #
      def sync(out: $stdout, memory: nil)
        memory ||= htm
        sources = HTM::Models::FileSource.all
        if sources.empty?
          out.puts "No files loaded."
          return { synced: 0, skipped: 0, missing: 0 }
        end

        out.puts "Syncing #{sources.size} files..."
        out.puts
        totals = sources.each_with_object({ synced: 0, skipped: 0, missing: 0 }) do |source, counts|
          counts[sync_source(source, memory, out)] += 1
        end
        out.puts
        out.puts "Summary:"
        out.puts "  Synced: #{totals[:synced]}"
        out.puts "  Skipped (unchanged): #{totals[:skipped]}"
        out.puts "  Missing files: #{totals[:missing]}"
        totals
      end

      # Reload +source+ if it changed; returns :synced, :skipped or :missing
      def sync_source(source, memory, out)
        case sync_state(source)
        when :missing
          out.puts "  [missing] #{source.file_path}"
          :missing
        when :synced then :skipped
        else
          result = memory.load_file(source.file_path)
          out.puts "  [synced] #{source.file_path}: #{chunk_summary(result)}"
          :synced
        end
      end

      # Print totals over every loaded file
      #
      # @return [Hash] { files:, chunks:, needs_sync:, missing: }
      #
      def stats(out: $stdout)
        Admin.connect!
        states = HTM::Models::FileSource.all.map { sync_state(it) }.tally
        totals = {
          files: HTM::Models::FileSource.count,
          chunks: HTM::Models::Node.exclude(source_id: nil).count,
          needs_sync: states.fetch(:needs_sync, 0),
          missing: states.fetch(:missing, 0)
        }

        out.puts "File Loading Statistics"
        out.puts "=" * 40
        out.puts "  Total files loaded: #{totals[:files]}"
        out.puts "  Total chunks: #{totals[:chunks]}"
        out.puts "  Files needing sync: #{totals[:needs_sync]}"
        out.puts "  Missing files: #{totals[:missing]}" if totals[:missing].positive?
        out.puts "  Average chunks per file: #{(totals[:chunks].to_f / totals[:files]).round(1)}" if totals[:files].positive?
        totals
      end
    end
  end
end
