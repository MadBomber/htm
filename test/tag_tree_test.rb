# frozen_string_literal: true

require "test_helper"

# Pure tests of HTM::TagTree (no database). The expected renderings were
# captured from HTM::Models::Tag.tree_string / tree_mermaid / tree_svg
# before the rendering moved out of the Tag model.
class TagTreeTest < Minitest::Test
  def setup
    @tree = HTM::TagTree.from_names(%w[ai ai:llm web])
  end

  def test_from_names_builds_nested_hash
    assert_equal({ "ai" => { "llm" => {} }, "web" => {} }, @tree.to_h)
  end

  def test_insert_creates_missing_levels
    root = {}
    HTM::TagTree.insert(root, %w[a b c])

    assert_equal({ "a" => { "b" => { "c" => {} } } }, root)
  end

  def test_branches_are_depth_first_with_sorted_siblings
    tree = HTM::TagTree.from_names(%w[web ai:llm ai])

    assert_equal %w[ai llm web], tree.branches.map(&:label)
    assert_equal [nil, 0, nil], tree.branches.map(&:parent_index)
    assert_equal [0, 1, 0], tree.branches.map(&:depth)
  end

  def test_max_depth
    assert_equal 2, @tree.max_depth
    assert_equal 0, HTM::TagTree.new({}).max_depth
  end

  def test_to_text
    assert_equal "+-- ai\n|   +-- llm\n+-- web\n", @tree.to_text
  end

  def test_to_text_uses_blank_guides_under_last_sibling
    tree = HTM::TagTree.from_names(%w[db db:pg db:pg:ext])

    assert_equal "+-- db\n    +-- pg\n        +-- ext\n", tree.to_text
  end

  def test_to_text_when_empty
    assert_equal "", HTM::TagTree.new({}).to_text
  end

  def test_to_mermaid
    expected = "flowchart LR\n  n0[\"ai\"]\n  n1[\"llm\"]\n  n0 --> n1\n  n2[\"web\"]"

    assert_equal expected, @tree.to_mermaid("LR")
  end

  def test_to_mermaid_when_empty
    assert_equal "flowchart TD\n  empty[No tags]", HTM::TagTree.new({}).to_mermaid("TD")
  end

  def test_to_svg_draws_non_root_tags_only
    expected = <<~SVG.chomp
      <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 580 300">
        <rect width="100%" height="100%" fill="transparent"/>
        <text x="290" y="25" text-anchor="middle" fill="#F3F4F6" font-family="system-ui, sans-serif" font-size="16" font-weight="bold">T</text>
        <path d="M180,95 C200,95 200,145 220,145" stroke="#4B5563" stroke-width="2" fill="none"/>
        <rect x="220" y="130" width="140" height="30" rx="6" fill="#8B5CF6" opacity="0.9"/>
        <text x="290" y="149" text-anchor="middle" fill="#FFFFFF" font-family="system-ui, sans-serif" font-size="11" font-weight="500">llm</text>
      </svg>
    SVG

    assert_equal expected, @tree.to_svg("T")
  end

  def test_to_svg_when_empty_shows_title
    svg = HTM::TagTree.new({}).to_svg("Nothing")

    assert_includes svg, ">Nothing</text>"
    assert_includes svg, "No tags found"
  end

  def test_layout_geometry
    layout = HTM::TagTree::SvgRenderer::LAYOUT

    assert_equal 220, layout.column_left(1)
    assert_equal 130, layout.row_top(1)
    assert_equal 580, layout.width(2)
    assert_equal 260, layout.height(3)
  end
end
