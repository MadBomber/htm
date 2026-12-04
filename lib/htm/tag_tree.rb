# frozen_string_literal: true

class HTM
  # The hierarchy of colon-separated tag names ("database:postgresql") as a
  # nested Hash, with plain-text, Mermaid and SVG renderings. Backs
  # HTM::Models::Tag.tree, .tree_string, .tree_mermaid and .tree_svg.
  #
  # @example
  #   tree = HTM::TagTree.from_names(%w[ai ai:llm database])
  #   tree.to_h     # => { "ai" => { "llm" => {} }, "database" => {} }
  #   tree.to_text  # => "+-- ai\n|   +-- llm\n+-- database\n"
  #
  class TagTree
    # One tag in the tree. Branches are listed depth-first with siblings in
    # name order; index is the position in that list.
    #
    # ancestor_last_flags holds, for each ancestor from the root down,
    # whether it is the last of its siblings (this decides the text-tree
    # guide lines).
    Branch = Data.define(:label, :depth, :index, :parent_index, :ancestor_last_flags) do
      # @return [String] Line in the plain-text tree
      def text_line
        guides = ancestor_last_flags.map { it ? '    ' : '|   ' }.join
        "#{guides}+-- #{label}\n"
      end

      # @return [String] Mermaid node id
      def mermaid_id = "n#{index}"

      # @return [Array<String>] Mermaid node line, plus the edge from the parent
      def mermaid_lines
        node = %(  #{mermaid_id}["#{label}"])
        parent_index ? [node, "  n#{parent_index} --> #{mermaid_id}"] : [node]
      end
    end

    # Builds a tree from tag names
    #
    # @param names [Enumerable<String>] Hierarchical tag names
    # @return [TagTree]
    #
    def self.from_names(names)
      root = {}
      names.each { insert(root, it.split(':')) }
      new(root)
    end

    # Adds a path of name segments to a nested Hash
    #
    # @param root [Hash] Nested Hash to add to
    # @param parts [Array<String>] Segments of one tag name
    # @return [Hash] The Hash for the last segment
    #
    def self.insert(root, parts) = parts.reduce(root) { |level, part| level[part] ||= {} }

    # @param root [Hash] Nested Hash of tag name segments
    def initialize(root)
      @root = root
    end

    # @return [Hash] Nested Hash of tag name segments
    def to_h = @root

    # @return [Boolean] true when there are no tags
    def empty? = @root.empty?

    # @return [Array<Branch>] Every tag, depth-first, siblings in name order
    def branches = self.class.collect_branches(@root, nil, [], [])

    # @return [Integer] Number of levels in the deepest tag (0 when empty)
    def max_depth = branches.map { it.depth + 1 }.max.to_i

    # @return [String] Directory-style text tree
    def to_text = branches.map(&:text_line).join

    # @param direction [String] Flow direction: 'TD', 'LR', 'BT' or 'RL'
    # @return [String] Mermaid flowchart
    def to_mermaid(direction)
      header = "flowchart #{direction}"
      return "#{header}\n  empty[No tags]" if empty?

      [header, *branches.flat_map(&:mermaid_lines)].join("\n")
    end

    # @param title [String] Title drawn at the top
    # @return [String] SVG markup (dark theme, transparent background)
    def to_svg(title) = SvgRenderer.new(self, title).render

    # Appends the branches under one level of the nested Hash, depth-first
    #
    # @param level [Hash] Nested Hash for this level
    # @param parent [Branch, nil] Branch that owns this level (nil at the root)
    # @param last_flags [Array<Boolean>] Last-sibling flags of parent's lineage
    # @param branches [Array<Branch>] Accumulator
    # @return [Array<Branch>] branches
    #
    def self.collect_branches(level, parent, last_flags, branches)
      keys = level.keys.sort
      last_key = keys.last
      keys.each do |key|
        branch = Branch.new(label: key, depth: last_flags.size, index: branches.size,
                            parent_index: parent&.index, ancestor_last_flags: last_flags)
        branches << branch
        collect_branches(level[key], branch, last_flags + [key == last_key], branches)
      end
      branches
    end

    # Lays a TagTree out left to right, one row per tag, and draws every
    # non-root tag as a rounded box with a curved edge from its parent.
    class SvgRenderer
      COLORS = ['#3B82F6', '#8B5CF6', '#EC4899', '#F59E0B', '#10B981', '#6366F1'].freeze

      # Box sizes and spacing, in SVG user units, and the elements drawn with them
      Layout = Data.define(:node_width, :node_height, :column_pitch, :row_pitch, :padding, :title_height) do
        # @return [Integer] Left edge of a column of boxes
        def column_left(column) = padding + (column * column_pitch)

        # @return [Integer] Top edge of a row of boxes
        def row_top(row) = title_height + padding + (row * row_pitch)

        # @return [Integer] Drawing width for this many columns
        def width(columns) = (columns * column_pitch) + node_width + (2 * padding)

        # @return [Integer] Drawing height (below the title) for this many rows
        def height(rows) = (rows * row_pitch) + node_height + (2 * padding)

        # SVG elements for a non-root branch: edge from its parent, box, label
        #
        # @param branch [TagTree::Branch]
        # @return [Array<String>]
        def branch_elements(branch)
          depth  = branch.depth
          left   = column_left(depth)
          top    = row_top(branch.index)
          middle = node_height / 2
          [
            edge(column_left(depth - 1) + node_width, row_top(branch.parent_index) + middle, left, top + middle),
            box(left, top, COLORS[depth % COLORS.size]),
            label(left, top, branch.label)
          ]
        end

        private

        # @return [String] Cubic curve from (from_x, from_y) to (to_x, to_y)
        def edge(from_x, from_y, to_x, to_y)
          mid_x = (from_x + to_x) / 2
          %(  <path d="M#{from_x},#{from_y} C#{mid_x},#{from_y} #{mid_x},#{to_y} #{to_x},#{to_y}" ) +
            %(stroke="#4B5563" stroke-width="2" fill="none"/>)
        end

        # @return [String] Rounded box with its top-left corner at (left, top)
        def box(left, top, color)
          %(  <rect x="#{left}" y="#{top}" width="#{node_width}" height="#{node_height}" rx="6" fill="#{color}" opacity="0.9"/>)
        end

        # @return [String] Text centred in the box at (left, top)
        def label(left, top, text)
          %(  <text x="#{left + (node_width / 2)}" y="#{top + (node_height / 2) + 4}" text-anchor="middle" fill="#FFFFFF" ) +
            %(font-family="system-ui, sans-serif" font-size="11" font-weight="500">#{text}</text>)
        end
      end

      LAYOUT = Layout.new(node_width: 140, node_height: 30, column_pitch: 180, row_pitch: 50, padding: 40, title_height: 40)

      # @param tree [TagTree]
      # @param title [String]
      def initialize(tree, title)
        @tree  = tree
        @title = title
      end

      # @return [String] SVG markup
      def render
        return empty_svg if @tree.empty?

        branches = @tree.branches
        elements = branches.select(&:parent_index).flat_map { LAYOUT.branch_elements(it) }

        [*header(LAYOUT.width(@tree.max_depth), LAYOUT.height(branches.size)), *elements, '</svg>'].join("\n")
      end

      private

      def header(width, height)
        [
          %(<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 #{width} #{height + LAYOUT.title_height}">),
          '  <rect width="100%" height="100%" fill="transparent"/>',
          %(  <text x="#{width / 2}" y="25" text-anchor="middle" fill="#F3F4F6" ) +
            %(font-family="system-ui, sans-serif" font-size="16" font-weight="bold">#{@title}</text>)
        ]
      end

      def empty_svg
        <<~SVG
          <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 300 100">
            <rect width="100%" height="100%" fill="transparent"/>
            <text x="150" y="30" text-anchor="middle" fill="#9CA3AF" font-family="system-ui, sans-serif" font-size="14" font-weight="bold">#{@title}</text>
            <text x="150" y="60" text-anchor="middle" fill="#6B7280" font-family="system-ui, sans-serif" font-size="12">No tags found</text>
          </svg>
        SVG
      end
    end
  end
end
