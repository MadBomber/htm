# frozen_string_literal: true

class HTM
  module Admin
    # The `asgard tags ...` commands: show, export, rebuild, clean up and
    # repair the tag hierarchy
    #
    # The module functions are the task entry points and the helpers that
    # print nothing; Console runs the commands against a given terminal.
    module TagCommands
      # Singular forms the skip-list rule must not pluralize back: each is a
      # word of its own (async-http is not a mangled async-https)
      KEEP_SINGULAR = %w[http io new].freeze

      module_function

      # Print the tag tree (see Console#tree)
      def tree(prefix = nil) = Console.new.tree(prefix)

      # Write the tags as a Mermaid flowchart to tags.md (see Console#mermaid)
      def mermaid(prefix = nil) = Console.new.mermaid(prefix)

      # Write the tags as an SVG diagram to tags.svg (see Console#svg)
      def svg(prefix = nil) = Console.new.svg(prefix)

      # Write tags.txt, tags.md and tags.svg (see Console#export)
      def export(prefix = nil) = Console.new.export(prefix)

      # Delete every tag and extract them again for every node, after confirmation (see Console#rebuild)
      def rebuild = Console.new.rebuild

      # List, or with +apply+ rename, the tags the old normalizer mangled (see Console#restore_plurals)
      def restore_plurals(prefix = nil, apply: nil) = Console.new.restore_plurals(prefix, apply:)

      # Soft delete stale node_tags rows and orphaned tags, after confirmation (see Console#cleanup)
      def cleanup = Console.new.cleanup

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

      # The files export writes
      #
      # @return [Hash{String => Array(String, String)}] file name => [content, label]
      #
      def export_files(tags, prefix, count)
        {
          'tags.txt' => [tree_text(tags, prefix, count), "Text tree"],
          'tags.md' => [HTM::Models::Tag.tree_mermaid(dataset: tags), "Mermaid flowchart"],
          'tags.svg' => [HTM::Models::Tag.tree_svg(title: title(prefix), dataset: tags), "SVG visualization"]
        }
      end

      # What rebuild will do, for the confirmation prompt
      #
      # @return [Array<String>]
      #
      def rebuild_plan(node_count)
        [
          "This will:",
          "  - Delete #{HTM::Models::NodeTag.count} node-tag associations",
          "  - Delete #{HTM::Models::Tag.count} tags",
          "  - Regenerate tags for #{node_count} nodes using LLM",
          "\nThis operation cannot be undone."
        ]
      end

      # Delete every node-tag association and every tag
      #
      # @return [Array(Integer, Integer)] node_tags and tags rows deleted
      #
      def clear_tags = [HTM::Models::NodeTag.dataset.delete, HTM::Models::Tag.dataset.delete]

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
          name = tag.name
          restored = restored_plural_name(name, tag.nodes.map(&:content))
          [name, restored] unless restored == name
        end
        repairs.sort_by { |from, _| [from.length, from] }
      end

      # Rename tag +from+ (subtree included) to +into+, merging into it if it
      # already exists. A rename is a soft delete plus relinks, as merge_tags.
      #
      # @return [Boolean] whether +from+ was renamed; false when it is gone
      #   (moved already with its parent)
      #
      def restore_plural(from, into)
        return false unless HTM::Models::Tag.where(name: from).any?

        HTM::Robots::Actions.merge_tags(from:, into:)
      end

      # @return [Sequel::Dataset] active node_tags rows whose node is soft-deleted or missing
      def stale_node_tags
        HTM::Models::NodeTag.left_join(:nodes, id: :node_id).where(Sequel.lit("nodes.id IS NULL OR nodes.deleted_at IS NOT NULL"))
      end

      # Soft delete the rows of each dataset of +targets+ that +counts+ says has any
      #
      # @param targets [Hash{Symbol => Sequel::Dataset}]
      # @param counts [Hash{Symbol => Integer}] rows per target
      # @param now [Time] the deleted_at stamp
      # @return [Hash{Symbol => Integer}] rows soft-deleted per target
      #
      def soft_delete_all(targets, counts, now)
        targets.to_h { |kind, dataset| [kind, counts[kind].positive? ? dataset.update(deleted_at: now) : 0] }
      end

      # The `asgard tags ...` commands, reporting to +out+
      #
      # @example
      #   HTM::Admin::TagCommands::Console.new(out: StringIO.new).tree("ai")
      #
      class Console < Admin::Console
        # restore_plurals' step by its apply: flag; anything else lists the repairs only
        RESTORE_STEPS = { true => :apply_repairs }.freeze

        # Print the tag tree
        #
        # @return [Integer, nil] tags printed, nil when there are none
        #
        def tree(prefix = nil)
          with_tags(prefix) do |tags, count|
            out.print "\n#{TagCommands.tree_text(tags, prefix, count)}"
            count
          end
        end

        # Write the tags as a Mermaid flowchart to +path+
        def mermaid(prefix = nil, path: 'tags.md')
          with_tags(prefix) do |tags, count|
            File.write(path, HTM::Models::Tag.tree_mermaid(dataset: tags))
            out.puts "Mermaid flowchart written to: #{path}"
            out.puts "Tags exported: #{count}#{TagCommands.prefix_note(prefix)}"
            path
          end
        end

        # Write the tags as an SVG diagram to +path+
        def svg(prefix = nil, path: 'tags.svg')
          with_tags(prefix) do |tags, count|
            File.write(path, HTM::Models::Tag.tree_svg(title: TagCommands.title(prefix), dataset: tags))
            out.puts "SVG visualization written to: #{path}"
            out.puts "Tags exported: #{count}#{TagCommands.prefix_note(prefix)}"
            path
          end
        end

        # Write tags.txt, tags.md and tags.svg into +dir+
        #
        # @return [Array<String>, nil] the files written
        #
        def export(prefix = nil, dir: '.')
          with_tags(prefix) do |tags, count|
            files = write_files(TagCommands.export_files(tags, prefix, count), dir)
            out.puts "\nTags exported: #{count}#{TagCommands.prefix_note(prefix)}"
            files
          end
        end

        # Delete every tag and extract them again for every node, after confirmation
        #
        # @return [Hash, nil] { ok:, failed: }, nil when aborted
        #
        def rebuild
          Admin.connect!
          node_count = HTM::Models::Node.count
          heading("HTM Tags Rebuild", 40)
          out.puts TagCommands.rebuild_plan(node_count)
          return aborted unless proceed?

          out.puts "\nClearing existing tags..."
          node_tags, tags = TagCommands.clear_tags
          out.puts "  Deleted #{node_tags} node-tag associations", "  Deleted #{tags} tags"
          regenerate_tags(node_count)
        end

        # List the tags the old normalizer mangled; with +apply+, rename each
        # (subtree included) to its restored name, merging into it if it
        # already exists. Renames are soft deletes plus relinks, as merge_tags.
        #
        # @param prefix [String, nil] only tags under this prefix
        # @param apply [Boolean, nil] rename the tags instead of only listing them
        # @return [Array<Array(String, String)>] the repairs found
        #
        def restore_plurals(prefix = nil, apply: nil)
          Admin.connect!
          repairs = TagCommands.plural_repairs(prefix)
          if repairs.empty?
            out.puts "No mangled tag names found."
            return repairs
          end

          repairs.each { |from, into| out.puts "  #{from}  ->  #{into}" }
          send(RESTORE_STEPS.fetch(apply, :suggest_apply), repairs)
          repairs
        end

        # Soft delete stale node_tags rows and orphaned tags, after confirmation
        #
        # @return [Hash, nil] { node_tags:, tags: } soft-deleted, nil when nothing was done
        #
        def cleanup(now: Time.now)
          Admin.connect!
          heading("HTM Tag Cleanup")
          targets = { node_tags: TagCommands.stale_node_tags, tags: HTM::Models::Tag.orphaned }
          counts = targets.transform_values(&:count)
          print_cleanup_counts(counts, targets[:tags])
          return if counts.values.sum.zero?
          return cancelled unless confirmed?("\nSoft delete these entries? (yes/no): ")

          result = TagCommands.soft_delete_all(targets, counts, now)
          out.puts "\nSoft deleted #{result[:node_tags]} stale node_tags entries.",
                   "Soft deleted #{result[:tags]} orphaned tags.",
                   "\nCleanup complete (soft delete)."
          result
        end

        private

        # Yield the tags under +prefix+ and their count, or report that there are none
        #
        # @return [Object, nil] the block's value, nil when there are no tags
        #
        def with_tags(prefix)
          Admin.connect!
          tags = TagCommands.scope(prefix)
          count = tags.count
          if count.zero?
            out.puts prefix ? "No tags found with prefix '#{prefix}'." : "No tags found in database."
            return
          end

          yield tags, count
        end

        # Write each of +files+ (name => [content, label]) into +dir+
        #
        # @return [Array<String>] the paths written
        #
        def write_files(files, dir)
          files.map do |name, (content, label)|
            path = File.join(dir, name)
            File.write(path, content)
            out.puts "#{label} written to: #{path}"
            path
          end
        end

        # @return [Hash] { ok:, failed: }
        def regenerate_tags(node_count)
          out.puts "\nRegenerating tags for #{node_count} nodes..."
          counts = each_with_progress(HTM::Models::Node.dataset, 'Processing') do |node, _bar|
            HTM::Jobs::GenerateTagsJob.perform(node_id: node.id)
          end
          print_counts("\nRebuild complete!", {
            'Nodes processed' => node_count,
            'Errors' => counts[:failed],
            'Tags created' => HTM::Models::Tag.count,
            'Node-tag associations' => HTM::Models::NodeTag.count
          })
          counts
        end

        def apply_repairs(repairs)
          applied = repairs.count { |from, into| TagCommands.restore_plural(from, into) }
          out.puts "\nRestored #{applied} tags (children moved with their parents)."
        end

        def suggest_apply(repairs)
          out.puts "\n#{repairs.size} tags to restore. Run again with --apply to rename them."
        end

        def print_cleanup_counts(counts, orphaned)
          stale_count, orphan_count = counts.values_at(:node_tags, :tags)
          if (stale_count + orphan_count).zero?
            out.puts "No cleanup needed.", "  Stale node_tags entries: 0", "  Orphaned tags: 0"
            return
          end

          out.puts "Found:",
                   "  Stale node_tags entries: #{stale_count} (pointing to deleted/missing nodes)",
                   "  Orphaned tags: #{orphan_count} (no active nodes)"
          print_orphaned(orphaned, orphan_count) if orphan_count.positive?
        end

        def print_orphaned(orphaned, count)
          out.puts "\nOrphaned tags:"
          orphaned.limit(20).select_map(:name).each { out.puts "  - #{it}" }
          out.puts "  ... and #{count - 20} more" if count > 20
        end
      end
    end
  end
end
