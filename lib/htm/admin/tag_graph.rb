# frozen_string_literal: true

require 'cgi'
require 'json'

class HTM
  module Admin
    # `htm tags graph`: write an interactive force-directed graph of the
    # nodes under a tag prefix and the tag co-occurrence links between them
    # (node_relationships, written by GenerateRelationshipsJob) as one HTML
    # file. The data and d3 are embedded, so the file opens from disk.
    #
    # Reading the database (graph_data) is kept apart from shaping the data
    # (build, branch_of, source_of, source_info) and writing the page
    # (render), so each can be tested on its own. The page itself
    # (page_data, publish, render) also draws `htm entities graph`
    # (HTM::Admin::EntityGraph), which gives it other nodes and labels.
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

      module_function

      # Write the graph page for the nodes under +prefix+ (every tagged node when nil)
      #
      # @param prefix [String, nil] Tag prefix, e.g. "medicine"
      # @param path [String] Output file
      # @param title [String, nil] Page title; defaults to one naming the prefix
      # @param d3_js [String, nil, Symbol] d3 source to embed; :fetch downloads it,
      #   nil links the CDN copy instead (the page then needs a connection)
      # @param out [IO]
      # @return [String, nil] the path written, nil when no node matched
      #
      def write(prefix = nil, path: DEFAULT_PATH, title: nil, d3_js: :fetch, out: $stdout)
        Admin.connect!
        data = build(graph_data(prefix), prefix:)
        return Admin.say(out, prefix ? "No nodes tagged under '#{prefix}'." : "No tagged nodes found.") if data[:nodes].empty?

        title ||= default_title(prefix)
        publish(data, path:, out:, d3_js:, title:)
        out.puts written_summary(path, data)
        path
      end

      # Write +data+ (see page_data) as a graph page of the connected database
      #
      # @param data [Hash] { meta:, branches:, sources:, nodes:, edges: }
      # @param path [String] Output file
      # @param out [IO]
      # @param d3_js [String, nil, Symbol] as for write
      # @param page [Hash] title: for render
      # @return [String] the path written
      # @raise [HTM::Admin::Error] when +path+ cannot be written (checked before d3 is downloaded)
      #
      def publish(data, path:, out: $stdout, d3_js: :fetch, **page)
        writing(path) do
          writable!(path)
          d3_js = download_d3_library(out:) if d3_js == :fetch
          File.write(path, render(data, database: database_name, d3_js:, **page))
        end
        path
      end

      # Runs the block, which writes +path+
      #
      # @raise [HTM::Admin::Error] naming the path and the reason, when the system refuses
      def writing(path)
        yield
      rescue SystemCallError => e
        raise Admin::Error, "Error: cannot write #{path}: #{e.message.sub(/ @ .*/, '')}"
      end

      # @raise [SystemCallError] when +path+'s directory is missing, or the file (its directory, for a new file) is read-only
      def writable!(path)
        directory = File.dirname(path)
        raise Errno::ENOENT unless File.directory?(directory)
        raise Errno::EACCES unless File.writable?(File.exist?(path) ? path : directory)
      end

      # @return [Array<String>] the lines write reports once +data+ is written to +path+
      def written_summary(path, data)
        ["Tag graph written to: #{path}",
         "Nodes: #{data[:nodes].size}, links: #{data[:edges].size}, sources: #{data[:sources].size}"]
      end

      # @return [String] "HTM memory graph: medicine" or "HTM memory graph"
      def default_title(prefix) = prefix ? "HTM memory graph: #{prefix}" : 'HTM memory graph'

      # @return [String] the connected database's name
      def database_name = HTM.db.get(Sequel.function(:current_database)).to_s

      # Download d3 so the page works offline
      #
      # @return [String, nil] the library source, nil when it cannot be fetched
      #
      def download_d3_library(out: $stdout)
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
                          .select(:id, :content, :epistemic_status, :source_id).all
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
        links = Sequel[:node_tags]
        tags = Sequel[:tags]
        node_id = links[:node_id]
        pairs = HTM.db[:node_tags].join(:tags, id: :tag_id)
                   .where(node_id => ids, links[:deleted_at] => nil, tags[:deleted_at] => nil)
                   .select_map([node_id, tags[:name]])
        pairs.group_by(&:first).transform_values { |rows| rows.map(&:last).sort }
      end

      # The source_id and parent of each node a proposition descends from
      # that is not itself in the graph, so propositions find their file
      #
      # @param nodes [Array<Hash>] rows with :id, :source_id
      # @param max_depth [Integer] generations followed; proposition chains
      #   are one level deep, so the cap only guards against cycles
      # @return [Hash{Integer => Hash}] id => { source_id:, parent: }
      #
      def parent_rows(nodes, max_depth: 5)
        known = lineage(nodes)
        wanted = missing_parents(known.values, known)

        max_depth.times do
          break if wanted.empty?

          found = lineage(HTM.db[:nodes].where(id: wanted).select(:id, :source_id).all)
          known.merge!(found)
          wanted = missing_parents(found.values, known)
        end
        known
      end

      # @param rows [Array<Hash>] node rows with :id, :source_id
      # @return [Hash{Integer => Hash}] id => { source_id:, parent: } for each row
      def lineage(rows)
        parents = source_node_ids(rows.map { it[:id] })
        rows.to_h do |row|
          id = row[:id]
          [id, { source_id: row[:source_id], parent: parents[id] }]
        end
      end

      # @param links [Array<Hash>] { source_id:, parent: } values of lineage
      # @param known [Hash{Integer => Hash}] the lineage read so far
      # @return [Array<Integer>] the parents +links+ name that +known+ lacks
      def missing_parents(links, known) = links.filter_map { it[:parent] }.uniq - known.keys

      # @param ids [Array<Integer>] node ids
      # @return [Hash{Integer => Integer}] node id => the node it was derived from
      def source_node_ids(ids)
        HTM::Models::NodeLink.of_kind(:derived_from).where(from_node_id: ids).select_hash(:from_node_id, :to_node_id)
      end

      # Shape the rows graph_data reads into the page's data
      #
      # @param rows [Hash] graph_data's rows:
      #   - nodes [Array<Hash>] rows with :id, :content, :source_id
      #   - tags [Hash{Integer => Array<String>}]
      #   - edges [Array<Array>] [source_id, target_id, weight]
      #   - parents [Hash{Integer => Hash}] see parent_rows
      #   - sources [Array<Hash>] file_sources rows
      # @param prefix [String, nil]
      # @return [Hash] { meta:, branches:, sources:, nodes:, edges: }
      #
      def build(rows, prefix: nil)
        source_rows = rows[:sources].to_h { [it[:id], it] }
        graph_nodes = rows[:nodes].map { graph_node(it, rows, source_rows, prefix) }

        page_data(graph_nodes, rows[:edges], source_rows, prefix:)
      end

      # The data a graph page draws
      #
      # @param graph_nodes [Array<Hash>] the nodes as the page draws them (see graph_node)
      # @param edges [Array<Array>] [node id, node id, weight]
      # @param source_rows [Hash{Integer => Hash}] file_sources rows by id
      # @param meta [Hash] what the page is told about itself: prefix: for the tag graph; a graph of
      #   something else replaces the tag graph's look and wording with theme:, note:, lede:, figs:,
      #   slider: and labels: (see the template's opening comment)
      # @return [Hash] { meta:, branches:, sources:, nodes:, edges: }
      #
      def page_data(graph_nodes, edges, source_rows, **meta)
        {
          meta:,
          branches: ranked(graph_nodes.map { it[:b] }) - [FALLBACK_BRANCH],
          sources: ranked(graph_nodes.filter_map { it[:s] }).map { source_info(source_rows.fetch(it.to_i)) },
          nodes: graph_nodes,
          edges: edges.map { |from, to, weight| [from, to, weight.to_f.round(3)] }
        }
      end

      # One node as the page draws it
      #
      # @param row [Hash] nodes row with :id, :content, :epistemic_status, :source_id
      # @param rows [Hash] graph_data's rows (for :tags and :parents)
      # @param source_rows [Hash{Integer => Hash}] file_sources rows by id
      # @param prefix [String, nil]
      # @return [Hash] { id:, c: content, p: proposition?, s: source id, b: branch, t: tags }
      #
      def graph_node(row, rows, source_rows, prefix)
        id = row[:id]
        tags = rows[:tags].fetch(id, [])
        {
          id:, c: row[:content].to_s[0, CONTENT_CHARS], p: proposition?(row),
          s: source_key(id, rows[:parents], source_rows), b: branch_of(tags, prefix), t: tags
        }
      end

      # @return [String, nil] the id of the file node +id+ came from, as the page keys its sources
      def source_key(id, parents, source_rows)
        source = source_of(id, parents)
        source.to_s if source_rows.key?(source)
      end

      # @return [Array<String>] the distinct values, most frequent first (ties by name)
      def ranked(values) = values.tally.sort_by { |value, count| [-count, value] }.map(&:first)

      # @return [Boolean] whether a nodes row is a proposition (extracted, not a file chunk)
      def proposition?(row) = row[:epistemic_status] == 'extracted' && row[:source_id].nil?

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
          source = row[:source_id]
          return source if source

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
        doi = fm['doi']
        {
          id: row[:id].to_s,
          title: fm['title'].to_s.strip.delete_suffix('.').then { it.empty? ? File.basename(row[:file_path].to_s) : it },
          url: fm['url'] || (doi && "https://doi.org/#{doi}"),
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
