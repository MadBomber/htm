# frozen_string_literal: true

class HTM
  module Admin
    # The `asgard tags ...` commands: show, export, rebuild, clean up and
    # repair the tag hierarchy
    module TagCommands
      module_function

      # @return [Sequel::Dataset] tags under +prefix+, or every tag when nil
      def scope(prefix = nil) = prefix ? HTM::Models::Tag.with_prefix(prefix) : HTM::Models::Tag.dataset

      # @return [String] " (prefix: x)" or ""
      def prefix_note(prefix) = prefix ? " (prefix: #{prefix})" : ''

      # @return [String] the title for an SVG of +prefix+'s tags
      def title(prefix) = prefix ? "HTM Tags: #{prefix}*" : 'HTM Tag Hierarchy'

      # @return [String] the tag tree as text, with a heading and a total
      def tree_text(tags, prefix, count)
        "HTM Tags Tree#{prefix_note(prefix)}\n#{'=' * 40}\n#{HTM::Models::Tag.tree_string(tags)}\nTotal tags: #{count}\n"
      end

      # Yield the tags under +prefix+ and their count, or report that there are none
      #
      # @return [Object, nil] the block's value, nil when there are no tags
      #
      def with_tags(prefix, out)
        Admin.connect!
        tags = scope(prefix)
        count = tags.count
        if count.zero?
          out.puts prefix ? "No tags found with prefix '#{prefix}'." : "No tags found in database."
          return
        end

        yield tags, count
      end

      # Print the tag tree
      def tree(prefix = nil, out: $stdout)
        with_tags(prefix, out) do |tags, count|
          out.print "\n#{tree_text(tags, prefix, count)}"
          count
        end
      end

      # Write the tags as a Mermaid flowchart to +path+
      def mermaid(prefix = nil, path: 'tags.md', out: $stdout)
        with_tags(prefix, out) do |tags, count|
          File.write(path, HTM::Models::Tag.tree_mermaid(dataset: tags))
          out.puts "Mermaid flowchart written to: #{path}"
          out.puts "Tags exported: #{count}#{prefix_note(prefix)}"
          path
        end
      end

      # Write the tags as an SVG diagram to +path+
      def svg(prefix = nil, path: 'tags.svg', out: $stdout)
        with_tags(prefix, out) do |tags, count|
          File.write(path, HTM::Models::Tag.tree_svg(title: title(prefix), dataset: tags))
          out.puts "SVG visualization written to: #{path}"
          out.puts "Tags exported: #{count}#{prefix_note(prefix)}"
          path
        end
      end

      # Write tags.txt, tags.md and tags.svg into +dir+
      #
      # @return [Array<String>, nil] the files written
      #
      def export(prefix = nil, dir: '.', out: $stdout)
        with_tags(prefix, out) do |tags, count|
          files = {
            'tags.txt' => [tree_text(tags, prefix, count), "Text tree"],
            'tags.md' => [HTM::Models::Tag.tree_mermaid(dataset: tags), "Mermaid flowchart"],
            'tags.svg' => [HTM::Models::Tag.tree_svg(title: title(prefix), dataset: tags), "SVG visualization"]
          }.map do |name, (content, label)|
            path = File.join(dir, name)
            File.write(path, content)
            out.puts "#{label} written to: #{path}"
            path
          end
          out.puts "\nTags exported: #{count}#{prefix_note(prefix)}"
          files
        end
      end

      # Delete every tag and extract them again for every node, after confirmation
      #
      # @return [Hash, nil] { ok:, failed: }, nil when aborted
      #
      def rebuild(input: $stdin, out: $stdout)
        Admin.connect!
        node_count = HTM::Models::Node.count
        out.puts "\nHTM Tags Rebuild"
        out.puts "=" * 40
        out.puts "This will:"
        out.puts "  - Delete #{HTM::Models::NodeTag.count} node-tag associations"
        out.puts "  - Delete #{HTM::Models::Tag.count} tags"
        out.puts "  - Regenerate tags for #{node_count} nodes using LLM"
        out.puts "\nThis operation cannot be undone."
        return DatabaseCommands.aborted(out) unless Admin.confirmed?("\nType 'yes' to confirm: ", input:, out:)

        out.puts "\nClearing existing tags..."
        out.puts "  Deleted #{HTM::Models::NodeTag.dataset.delete} node-tag associations"
        out.puts "  Deleted #{HTM::Models::Tag.dataset.delete} tags"
        out.puts "\nRegenerating tags for #{node_count} nodes..."
        counts = Admin.each_with_progress(HTM::Models::Node.dataset, 'Processing', out:) do |node, _bar|
          HTM::Jobs::GenerateTagsJob.perform(node_id: node.id)
        end

        out.puts "\nRebuild complete!"
        out.puts "  Nodes processed: #{node_count}"
        out.puts "  Errors: #{counts[:failed]}"
        out.puts "  Tags created: #{HTM::Models::Tag.count}"
        out.puts "  Node-tag associations: #{HTM::Models::NodeTag.count}"
        counts
      end

      # Singular forms the skip-list rule must not pluralize back: each is a
      # word of its own (async-http is not a mangled async-https)
      KEEP_SINGULAR = %w[http io new].freeze

      # The name +name+ had before the old normalizer trimmed a trailing "s"
      # from a level that is a name or a fixed plural. A level is restored
      # when its plural is:
      # - a name the tag's own nodes spell as one (AlchemyCMS, state_machines)
      # - something with an ending no plural has (cms, js, aas)
      # - a skip-list word as the last part of a hyphenated level
      #   (ruby-on-rails, civil-rights), or an OS or *ops name (chromeos, mlops)
      #
      # @param name [String] tag name
      # @param contents [Array<String>] content of the nodes carrying the tag
      # @return [String] the restored name, or +name+ when nothing was trimmed
      #
      def restored_plural_name(name, contents)
        keep = contents.flat_map { HTM::TagService.proper_plurals(it) }.uniq
        name.split(':').map { restored_plural_level(it, keep) }.join(':')
      end

      # @return [String] +level+ with its "s" back, or +level+ unchanged
      def restored_plural_level(level, keep)
        plural = "#{level}s"
        return level if HTM::TagService.singularize_level(plural, keep:) != plural

        restore = keep.include?(plural.delete('-')) ||
                  (plural.end_with?(*HTM::TagService::NEVER_PLURAL_SUFFIXES) &&
                   !level.end_with?(*HTM::TagService::NEVER_PLURAL_SUFFIXES)) ||
                  skip_list_plural?(level) ||
                  plural.end_with?('sis') # necropsi -> necropsis
        restore ? plural : level
      end

      # @return [Boolean] whether +level+ is a skip-list word with its "s" trimmed
      def skip_list_plural?(level)
        last = level.split('-').last
        return false if KEEP_SINGULAR.include?(last)
        return false unless HTM::TagService::SINGULARIZE_SKIP_LIST.include?("#{last}s")

        level.include?('-') || last.end_with?('o', 'op')
      end

      # Every active tag whose name the old normalizer mangled, shortest
      # first so a parent is renamed (taking its subtree) before its children
      #
      # @param prefix [String, nil] only tags under this prefix
      # @return [Array<Array(String, String)>] [old name, restored name] pairs
      #
      def plural_repairs(prefix = nil)
        repairs = scope(prefix).eager(:nodes).all.filter_map do |tag|
          restored = restored_plural_name(tag.name, tag.nodes.map(&:content))
          [tag.name, restored] unless restored == tag.name
        end
        repairs.sort_by { |from, _| [from.length, from] }
      end

      # List the tags the old normalizer mangled; with +apply+, rename each
      # (subtree included) to its restored name, merging into it if it
      # already exists. Renames are soft deletes plus relinks, as merge_tags.
      #
      # @param prefix [String, nil] only tags under this prefix
      # @return [Array<Array(String, String)>] the repairs found
      #
      def restore_plurals(prefix = nil, apply: false, out: $stdout)
        Admin.connect!
        repairs = plural_repairs(prefix)
        out.puts "No mangled tag names found." if repairs.empty?
        repairs.each { |from, into| out.puts "  #{from}  ->  #{into}" }
        return repairs if repairs.empty?

        if apply
          applied = repairs.count do |from, into|
            next false unless HTM::Models::Tag.where(name: from).any? # moved with its parent

            HTM::Robots::Actions.merge_tags(from:, into:)
          end
          out.puts "\nRestored #{applied} tags (children moved with their parents)."
        else
          out.puts "\n#{repairs.size} tags to restore. Run again with --apply to rename them."
        end
        repairs
      end

      # @return [Sequel::Dataset] active node_tags rows whose node is soft-deleted or missing
      def stale_node_tags
        HTM::Models::NodeTag.left_join(:nodes, id: :node_id).where(Sequel.lit("nodes.id IS NULL OR nodes.deleted_at IS NOT NULL"))
      end

      # Soft delete stale node_tags rows and orphaned tags, after confirmation
      #
      # @return [Hash, nil] { node_tags:, tags: } soft-deleted, nil when nothing was done
      #
      def cleanup(input: $stdin, out: $stdout, now: Time.now)
        Admin.connect!
        out.puts "\nHTM Tag Cleanup"
        out.puts "=" * 50
        stale = stale_node_tags
        orphaned = HTM::Models::Tag.orphaned
        stale_count = stale.count
        orphan_count = orphaned.count

        print_cleanup_counts(stale_count, orphan_count, orphaned, out)
        return if (stale_count + orphan_count).zero?

        unless Admin.confirmed?("\nSoft delete these entries? (yes/no): ", input:, out:)
          DatabaseCommands.cancelled(out)
          return
        end

        result = {
          node_tags: stale_count.positive? ? stale.update(deleted_at: now) : 0,
          tags: orphan_count.positive? ? orphaned.update(deleted_at: now) : 0
        }
        out.puts "\nSoft deleted #{result[:node_tags]} stale node_tags entries."
        out.puts "Soft deleted #{result[:tags]} orphaned tags."
        out.puts "\nCleanup complete (soft delete)."
        result
      end

      def print_cleanup_counts(stale_count, orphan_count, orphaned, out)
        if (stale_count + orphan_count).zero?
          out.puts "No cleanup needed."
          out.puts "  Stale node_tags entries: 0"
          out.puts "  Orphaned tags: 0"
          return
        end

        out.puts "Found:"
        out.puts "  Stale node_tags entries: #{stale_count} (pointing to deleted/missing nodes)"
        out.puts "  Orphaned tags: #{orphan_count} (no active nodes)"
        return unless orphan_count.positive?

        out.puts "\nOrphaned tags:"
        orphaned.limit(20).select_map(:name).each { out.puts "  - #{it}" }
        out.puts "  ... and #{orphan_count - 20} more" if orphan_count > 20
      end
    end
  end
end
