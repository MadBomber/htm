# frozen_string_literal: true

# HTM tag tasks: htm tags SUBCOMMAND
#
#   htm tags tree                # the whole hierarchy as text
#   htm tags tree database       # only tags under database
#   htm tags export ai           # tags.txt, tags.md and tags.svg for ai*
#   htm tags graph medicine      # interactive node graph in tags_graph.html

require_relative "group"

class HTM
  class CLI < Thor
    # The tag commands (htm tags SUBCOMMAND): show, export, rebuild and repair the tag hierarchy
    class Tags < Thor
      include Group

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
