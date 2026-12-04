# frozen_string_literal: true

require 'cgi'
require 'json'

class HTM
  module Admin
    # `asgard tags graph`: write an interactive force-directed graph of the
    # nodes under a tag prefix and the tag co-occurrence links between them
    # (node_relationships, written by GenerateRelationshipsJob) as one HTML
    # file. The data and d3 are embedded, so the file opens from disk.
    #
    # Reading the database (graph_data) is kept apart from shaping the data
    # (build, branch_of, source_of, source_info) and writing the page
    # (render), so each can be tested on its own.
    #
    # @example
    #   HTM::Admin::TagGraph.write("medicine", path: "medicine.html")
    #
    module TagGraph
      TEMPLATE = File.expand_path("templates/tag_graph.html", __dir__)
      DEFAULT_PATH = 'tags_graph.html'
      D3_URL = 'https://cdnjs.cloudflare.com/ajax/libs/d3/7.9.0/d3.min.js'
      CONTENT_CHARS = 600
      FALLBACK_BRANCH = 'general'
      # Proposition chains are one level deep; the cap only guards against cycles
      MAX_PARENT_DEPTH = 5

      module_function

      # Write the graph page for the nodes under +prefix+ (every tagged node when nil)
      #
      # @param prefix [String, nil] Tag prefix, e.g. "medicine"
      # @param path [String] Output file
      # @param title [String, nil] Page title; defaults to one naming the prefix
      # @param d3 [String, nil, Symbol] d3 source to embed; :fetch downloads it,
      #   nil links the CDN copy instead (the page then needs a connection)
      # @param out [IO]
      # @return [String, nil] the path written, nil when no node matched
      #
      def write(prefix = nil, path: DEFAULT_PATH, title: nil, d3: :fetch, out: $stdout)
        Admin.connect!
        data = build(prefix:, **graph_data(prefix))
        if data[:nodes].empty?
          out.puts prefix ? "No nodes tagged under '#{prefix}'." : "No tagged nodes found."
          return
        end

        d3_js = d3 == :fetch ? fetch_d3(out:) : d3
        File.write(path, render(data, title: title || default_title(prefix), database: database_name, d3_js:))
        out.puts "Tag graph written to: #{path}"
        out.puts "Nodes: #{data[:nodes].size}, links: #{data[:edges].size}, sources: #{data[:sources].size}"
        path
      end

      # @return [String] "HTM memory graph: medicine" or "HTM memory graph"
      def default_title(prefix) = prefix ? "HTM memory graph: #{prefix}" : 'HTM memory graph'

      # @return [String] the connected database's name
      def database_name = HTM.db.get(Sequel.function(:current_database)).to_s

      # Download d3 so the page works offline
      #
      # @return [String, nil] the library source, nil when it cannot be fetched
      #
      def fetch_d3(out: $stdout)
        require 'net/http'
        response = Net::HTTP.get_response(URI(D3_URL))
        return response.body if response.is_a?(Net::HTTPSuccess)

        out.puts "Could not download d3 (HTTP #{response.code}); the page will load it from the CDN."
        nil
      rescue StandardError => e
        out.puts "Could not download d3 (#{e.message}); the page will load it from the CDN."
        nil
      end

      # Read the nodes under +prefix+, their tags, their sources and the links between them
      #
      # @return [Hash] { nodes:, tags:, edges:, sources:, parents: } as plain rows
      #
      def graph_data(prefix)
        db = HTM.db
        node_ids = db[:node_tags].where(deleted_at: nil, tag_id: tag_scope(prefix).select(:id)).select(:node_id)
        nodes = db[:nodes].where(id: node_ids, deleted_at: nil).order(:id)
                          .select(:id, :content, :metadata, :source_id).all
        ids = nodes.map { it[:id] }

        {
          nodes:,
          tags: node_tags(ids),
          edges: db[:node_relationships].where(source_id: ids, target_id: ids)
                                        .where(Sequel[:source_id] < Sequel[:target_id])
                                        .select_map(%i[source_id target_id weight]),
          parents: parent_rows(nodes),
          sources: db[:file_sources].select(:id, :file_path, :frontmatter).all
        }
      end

      # @return [Sequel::Dataset] live tags named +prefix+ or under it (all live tags when nil)
      def tag_scope(prefix)
        tags = HTM.db[:tags].where(deleted_at: nil)
        return tags unless prefix

        tags.where(Sequel.|({ name: prefix }, Sequel.like(:name, "#{HTM::SqlBuilder.sanitize_like_pattern(prefix)}:%")))
      end

      # @return [Hash{Integer => Array<String>}] live tag names per node id
      def node_tags(ids)
        nt = Sequel[:node_tags]
        t = Sequel[:tags]
        pairs = HTM.db[:node_tags].join(:tags, id: :tag_id)
                   .where(nt[:node_id] => ids, nt[:deleted_at] => nil, t[:deleted_at] => nil)
                   .select_map([nt[:node_id], t[:name]])
        pairs.group_by(&:first).transform_values { |rows| rows.map(&:last).sort }
      end

      # The source_id and parent of each node a proposition descends from
      # that is not itself in the graph, so propositions find their file
      #
      # @return [Hash{Integer => Hash}] id => { source_id:, parent: }
      #
      def parent_rows(nodes)
        known = nodes.to_h { [it[:id], { source_id: it[:source_id], parent: parent_id(it[:metadata]) }] }
        wanted = known.values.filter_map { it[:parent] }.uniq - known.keys

        MAX_PARENT_DEPTH.times do
          break if wanted.empty?

          rows = HTM.db[:nodes].where(id: wanted).select(:id, :metadata, :source_id).all
          rows.each { known[it[:id]] = { source_id: it[:source_id], parent: parent_id(it[:metadata]) } }
          wanted = rows.filter_map { parent_id(it[:metadata]) }.uniq - known.keys
        end
        known
      end

      # @return [Integer, nil] the source_node_id a proposition's metadata names
      def parent_id(metadata)
        value = metadata && (metadata['source_node_id'] || metadata[:source_node_id])
        value&.to_i
      end

      # Shape the rows graph_data reads into the page's data
      #
      # @param prefix [String, nil]
      # @param nodes [Array<Hash>] rows with :id, :content, :metadata, :source_id
      # @param tags [Hash{Integer => Array<String>}]
      # @param edges [Array<Array>] [source_id, target_id, weight]
      # @param parents [Hash{Integer => Hash}] see parent_rows
      # @param sources [Array<Hash>] file_sources rows
      # @return [Hash] { meta:, branches:, sources:, nodes:, edges: }
      #
      def build(prefix:, nodes:, tags:, edges:, parents:, sources:)
        source_rows = sources.to_h { [it[:id], it] }
        graph_nodes = nodes.map do |row|
          node_tags = tags.fetch(row[:id], [])
          source = source_of(row[:id], parents)
          {
            id: row[:id], c: row[:content].to_s[0, CONTENT_CHARS], p: proposition?(row[:metadata]),
            s: source_rows.key?(source) ? source.to_s : nil, b: branch_of(node_tags, prefix), t: node_tags
          }
        end

        {
          meta: { prefix: },
          branches: ranked(graph_nodes.map { it[:b] }) - [FALLBACK_BRANCH],
          sources: ranked(graph_nodes.filter_map { it[:s] }).map { source_info(source_rows.fetch(it.to_i)) },
          nodes: graph_nodes,
          edges: edges.map { |s, t, w| [s, t, w.to_f.round(3)] }
        }
      end

      # @return [Array<String>] the distinct values, most frequent first (ties by name)
      def ranked(values) = values.tally.sort_by { |value, count| [-count, value] }.map(&:first)

      # @return [Boolean] whether node metadata marks a proposition
      def proposition?(metadata)
        value = metadata && (metadata['is_proposition'] || metadata[:is_proposition])
        [true, 'true'].include?(value)
      end

      # The branch a node sits in: the level just below +prefix+ (the root
      # level when nil) that most of its tags pass through
      #
      # @example
      #   branch_of(%w[medicine medicine:genetics medicine:genetics:gata1], "medicine") # => "genetics"
      #
      # @param tags [Array<String>]
      # @param prefix [String, nil]
      # @return [String] the branch, or "general" when no tag goes below +prefix+
      #
      def branch_of(tags, prefix)
        depth = prefix ? prefix.count(':') + 1 : 0
        under = prefix ? tags.select { it.start_with?("#{prefix}:") } : tags
        levels = under.filter_map { it.split(':')[depth] }
        levels.empty? ? FALLBACK_BRANCH : ranked(levels).first
      end

      # The file a node came from: its own source, or the source of the
      # node it was extracted from (propositions)
      #
      # @param id [Integer]
      # @param parents [Hash{Integer => Hash}] id => { source_id:, parent: }
      # @return [Integer, nil] file_sources id
      #
      def source_of(id, parents)
        seen = []
        while (row = parents[id]) && !seen.include?(id)
          return row[:source_id] if row[:source_id]

          seen << id
          id = row[:parent]
        end
        nil
      end

      # How the page names and links a file source, from its frontmatter
      #
      # @param row [Hash] file_sources row with :id, :file_path, :frontmatter
      # @return [Hash] { id:, title:, url:, detail: }
      #
      def source_info(row)
        fm = (row[:frontmatter] || {}).to_h.transform_keys(&:to_s)
        doi = fm['doi'] && "https://doi.org/#{fm['doi']}"
        {
          id: row[:id].to_s,
          title: fm['title'].to_s.strip.delete_suffix('.').then { it.empty? ? File.basename(row[:file_path].to_s) : it },
          url: fm['url'] || doi,
          detail: [fm['journal'] || fm['source'], fm['year'] || fm['date']].compact.join(' ')
        }
      end

      # Fill the page template
      #
      # @param data [Hash] from build
      # @param title [String]
      # @param database [String]
      # @param d3_js [String, nil] d3 source to embed; nil links the CDN copy
      # @param generated [Time]
      # @return [String] the HTML page
      #
      def render(data, title:, database:, d3_js: nil, generated: Time.now)
        d3_tag = if d3_js
                   # Net::HTTP hands back a binary string; the library is UTF-8 text
                   "<script>#{d3_js.dup.force_encoding(Encoding::UTF_8).gsub('</script', '<\/script')}</script>"
                 else
                   %(<script src="#{D3_URL}"></script>)
                 end
        values = {
          'TITLE' => CGI.escapeHTML(title),
          'DATABASE' => CGI.escapeHTML(database),
          'GENERATED' => generated.strftime('%-d %b %Y %H:%M'),
          'DATA' => JSON.generate(data).gsub('</', '<\/'),
          'D3' => d3_tag
        }
        File.read(TEMPLATE).gsub(/\{\{(TITLE|DATABASE|GENERATED|DATA|D3)\}\}/) { values.fetch(Regexp.last_match(1)) }
      end
    end
  end
end
