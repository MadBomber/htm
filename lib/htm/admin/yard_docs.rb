# frozen_string_literal: true

require 'fileutils'

class HTM
  module Admin
    # HTM's own YARD API reference (docs/api/yard), as Markdown for MkDocs:
    # the logic behind `asgard doc yard`, `doc fix_anchors` and `doc clean`
    module YardDocs
      OUTPUT_DIR = "docs/api/yard"
      INDEX_PAGE = "docs/api/yard-reference.md"

      YARD_OPTIONS = [
        "--plugin markdown",
        "--format markdown",
        "--title 'HTM - Hierarchical Temporal Memory API'",
        "--markup markdown",
        "--charset utf-8",
        "--protected",
        "--no-private",
        # yard-markdown >= 0.10 adds every *.md in the project unless excluded
        "--exclude '\\.md$'",
        # Quoted so YARD (not the shell) expands ** recursively
        "'lib/**/*.rb'"
      ].freeze

      # YARD tags escaped so pymdownx.magiclink does not link them as @mentions
      YARD_TAGS = %w[param return raise yield yieldparam yieldreturn option overload example see note todo deprecated
                     abstract api author since version private].freeze

      # Descriptions for the classes listed on the index page
      DESCRIPTIONS = {
        "HTM" => "Main API class for memory operations",
        "Configuration" => "Multi-provider LLM configuration",
        "Database" => "Database schema and connection management",
        "EmbeddingService" => "Vector embedding generation service",
        "LongTermMemory" => "PostgreSQL-backed permanent storage",
        "WorkingMemory" => "Token-limited in-memory cache",
        "TagService" => "Hierarchical tag extraction service",
        "Observability" => "Metrics and logging instrumentation",
        "CircuitBreaker" => "Fault tolerance for external services",
        "Timeframe" => "Time-based query filtering",
        "TimeframeExtractor" => "Natural language time parsing",
        "JobAdapter" => "Background job abstraction layer"
      }.freeze

      module_function

      # @return [String] the `yard doc` command line writing into +output_dir+
      def yard_command(output_dir = OUTPUT_DIR)
        ["yard doc", "--output-dir #{output_dir}", *YARD_OPTIONS].join(" ")
      end

      # Rewrite YARD's Markdown for MkDocs: heading anchors become attribute
      # lists ("## m() [](#a)" -> "## m() {: #a }") and **@tag** becomes
      # **`@tag`**
      #
      # @param content [String] One YARD Markdown page
      # @return [Array(String, Integer, Integer)] new content, anchors fixed, tags escaped
      #
      def fix_content(content)
        anchors = 0
        text = anchor_fixes.reduce(content) do |current, (pattern, replacement)|
          anchors += current.scan(pattern).size
          current.gsub(pattern, replacement)
        end

        tags = YARD_TAGS.count { |tag| text.gsub!(/\*\*@#{tag}\*\*/i, "**`@#{tag}`**") }
        [text, anchors, tags]
      end

      # The heading-anchor rewrites fix_content applies, in order
      #
      # @return [Array<Array(Regexp, String)>] [pattern, gsub replacement]
      #
      def anchor_fixes
        [
          # A code fence YARD joined to the heading after it
          [/^(```)(\#{1,6}\s+.+?)\s*\[\]\(\#([^)]+)\)[ \t]*$/, "\\1\n\\2 {: #\\3 }"],
          # Attribute headings with [RW]/[R]/[W] markers (before the general case)
          [/^(\#{1,6}\s+\w+)\[([RW]+)\]\s*\[\]\(\#([^)]+)\)[ \t]*$/, "\\1 [\\2] {: #\\3 }"],
          [/^(\#{1,6}\s+.+?)\s*\[\]\(\#([^)]+)\)[ \t]*$/, "\\1 {: #\\2 }"]
        ]
      end

      # Apply fix_content to every page under +output_dir+
      #
      # @return [Hash] { files:, anchors:, tags: } changed
      #
      def fix_anchors(output_dir = OUTPUT_DIR)
        Dir.glob(File.join(output_dir, "**/*.md")).each_with_object({ files: 0, anchors: 0, tags: 0 }) do |file, totals|
          original = File.read(file)
          fixed, anchors, tags = fix_content(original)
          next if fixed == original

          File.write(file, fixed)
          totals[:files] += 1
          totals[:anchors] += anchors
          totals[:tags] += tags
        end
      end

      # Class pages YARD wrote under +output_dir+, as [name, description, link]
      #
      # @return [Array<Array(String, String, String)>]
      #
      def classes(output_dir = OUTPUT_DIR)
        Dir.glob(File.join(output_dir, "**/*.md")).filter_map do |file|
          relative = file.delete_prefix("#{output_dir}/")
          basename = File.basename(file, ".md")
          next if %w[index _index README].include?(basename) || basename.start_with?("_")

          name = relative.delete_suffix(".md").gsub("/", "::")
          next if name.end_with?("Error") || name.include?("Railtie") || name.include?("SequelConfig")

          [name, DESCRIPTIONS.fetch(basename, "#{name} class"), "yard/#{relative}"]
        end
      end

      # @return [String] the MkDocs page listing +classes+
      def index_page(classes)
        rows = classes.map { |name, desc, path| "| [#{name}](#{path}) | #{desc} |" }.join("\n")
        <<~MARKDOWN
          # YARD API Reference

          Complete API documentation generated by [YARD](https://yardoc.org/) with [yard-markdown](https://github.com/skatkov/yard-markdown).

          <div class="grid cards" markdown>

          -   :material-book-open-variant:{ .lg .middle } **API Documentation**

              ---

              Browse the complete API reference with method signatures, parameters, and examples.

          -   :material-chart-bar:{ .lg .middle } **Documentation Coverage**

              ---

              Run `asgard doc yard_stats` to see documentation coverage statistics.

          </div>

          ## Classes & Modules

          | Class/Module | Description |
          |--------------|-------------|
          #{rows}

          ## Generating Documentation

          ```bash
          # Build YARD documentation
          asgard doc yard

          # Start live-reload server (HTML mode)
          asgard doc yard_server

          # Show coverage statistics
          asgard doc yard_stats
          ```
        MARKDOWN
      end

      # Run YARD into +output_dir+, then fix it up for MkDocs and write the index page
      #
      # @return [Hash, nil] fix_anchors' totals, nil when YARD failed
      #
      def build(output_dir: OUTPUT_DIR, index_path: INDEX_PAGE, out: $stdout, runner: method(:system))
        out.puts "Building YARD documentation (markdown format)...", "Output directory: #{output_dir}"
        FileUtils.rm_rf(output_dir)
        FileUtils.mkdir_p(output_dir)
        return unless runner.call(yard_command(output_dir))

        totals = fix_anchors(output_dir)
        fix_notes(totals).each { out.puts it }
        File.write(index_path, index_page(classes(output_dir)))
        out.puts "\nDocumentation built successfully!", "YARD docs: #{output_dir}/", "MkDocs index: #{index_path}"
        totals
      end

      # @return [Array<String>] build's report on what fix_anchors changed, when it changed anything
      def fix_notes(totals)
        files, anchors, tags = totals.values_at(:files, :anchors, :tags)
        [
          ("Fixed #{anchors} anchors in #{files} files for MkDocs compatibility" if files.positive?),
          ("Escaped #{tags} YARD annotations to prevent @mention linking" if tags.positive?)
        ].compact
      end

      # Remove the generated YARD output
      #
      # @return [Array<String>] the paths removed
      #
      def clean(paths = [OUTPUT_DIR, ".yardoc", INDEX_PAGE], out: $stdout)
        removed = paths.select { File.exist?(it) }
        removed.each do |path|
          FileUtils.rm_rf(path)
          out.puts "Removed: #{path}"
        end
        out.puts "Documentation cleaned."
        removed
      end
    end
  end
end
