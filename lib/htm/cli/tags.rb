# frozen_string_literal: true

# HTM tag tasks: htm tags SUBCOMMAND
#
#   htm tags tree                # the whole hierarchy as text
#   htm tags tree database       # only tags under database
#   htm tags export ai           # tags.txt, tags.md and tags.svg for ai*
#   htm tags graph medicine      # interactive node graph in tags_graph.html
#   htm tags search postgrsql    # tags resembling a (misspelled) name
#   htm tags nodes database:postgresql performance --match all

require_relative "group"
require_relative "memory_command"

class HTM
  class CLI < Thor
    # The tag commands (htm tags SUBCOMMAND): list and search tags, find
    # the memories carrying them, and show, export, rebuild and repair the
    # tag hierarchy
    class Tags < Thor
      include Group
      include MemoryCommand

      desc "list [PREFIX]", "List the tags (or those under PREFIX) with how many memories carry each"
      memory_options
      def list(prefix = nil) = memory_console(:TagSearch) { it.list(prefix) }

      desc "search QUERY", "Find tags whose names resemble QUERY (typo-tolerant)"
      memory_options
      limit_option 20
      option :min_similarity, type: :numeric, default: 0.3, desc: "Minimum similarity, 0.0-1.0 (lower is fuzzier)"
      def search(query)
        memory_console(:TagSearch) { it.search(query, limit: options[:limit], min_similarity: options[:min_similarity]) }
      end

      desc "popular", "List the most used tags"
      memory_options
      limit_option 20
      option :timeframe, aliases: "-t", desc: "Only count memories from this time ('last week', ISO8601 start..end)"
      def popular = memory_console(:TagSearch) { it.popular(limit: options[:limit], timeframe: options[:timeframe]) }

      desc "pairs", "List pairs of tags used together on the same memories, most shared first"
      memory_options
      limit_option 50
      option :min_shared, type: :numeric, default: 2, desc: "Minimum memories a pair shares"
      def pairs = memory_console(:TagSearch) { it.pairs(min_shared_nodes: options[:min_shared], limit: options[:limit]) }

      desc "nodes TAG...", "List the memories carrying any (or --match all) of the given tags, most relevant first"
      memory_options
      full_option
      limit_option 20
      option :match, default: "any", enum: %w[any all], desc: "Memories with any of the tags, or all of them"
      option :timeframe, aliases: "-t", desc: "Only memories from this time ('last week', ISO8601 start..end)"
      def nodes(*tags)
        memory_console(:TagSearch) do |console|
          console.tagged(tags, match: options[:match], limit: options[:limit], timeframe: options[:timeframe])
        end
      end

      desc "topic TOPIC", "List the memories under a topic: tags starting with TOPIC (--exact, or --fuzzy for typos)"
      memory_options
      full_option
      limit_option 20
      option :exact, type: :boolean, desc: "Only the tag TOPIC itself"
      option :fuzzy, type: :boolean, desc: "Tags resembling TOPIC (typo-tolerant)"
      option :min_similarity, type: :numeric, default: 0.3, desc: "Minimum similarity for --fuzzy"
      def topic(topic)
        memory_console(:TagSearch) do |console|
          console.topic(topic, limit: options[:limit], min_similarity: options[:min_similarity],
                               exact: options[:exact], fuzzy: options[:fuzzy])
        end
      end

      desc "tree [PREFIX]", "Display the tags as a text tree, optionally only those under PREFIX"
      def tree(prefix = nil) = htm_task { it::TagCommands.tree(prefix) }

      desc "mermaid [PREFIX]", "Export the tags as a Mermaid flowchart to tags.md"
      def mermaid(prefix = nil) = htm_task { it::TagCommands.mermaid(prefix) }

      desc "svg [PREFIX]", "Export the tags as an SVG diagram to tags.svg"
      def svg(prefix = nil) = htm_task { it::TagCommands.svg(prefix) }

      desc "export [PREFIX]", "Export the tags to tags.txt, tags.md and tags.svg"
      def export(prefix = nil) = htm_task { it::TagCommands.export(prefix) }

      desc "graph [PREFIX]", "Write an interactive graph of the nodes under PREFIX and their shared-tag links to one HTML file"
      method_option :output, type: :string, default: "tags_graph.html", aliases: "-o", desc: "File to write"
      method_option :title, type: :string, desc: "Page title (default names the prefix)"
      def graph(prefix = nil) = htm_task { it::TagGraph.write(prefix, path: options[:output], title: options[:title]) }

      desc "rebuild", "Delete every tag and extract them again for every node via the LLM (asks first)"
      def rebuild = htm_task { it::TagCommands.rebuild }

      desc "restore_plurals [PREFIX]",
           "List tags whose plural names the old normalizer trimmed (alchemycm, ruby-on-rail); --apply renames them"
      method_option :apply, type: :boolean, default: false, desc: "Rename the tags instead of only listing them"
      def restore_plurals(prefix = nil) = htm_task { it::TagCommands.restore_plurals(prefix, apply: options[:apply]) }

      desc "cleanup", "Soft delete orphaned tags and node_tags rows of deleted nodes (asks first)"
      def cleanup = htm_task { it::TagCommands.cleanup }
    end
  end
end
