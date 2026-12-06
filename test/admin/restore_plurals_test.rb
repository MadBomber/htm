# frozen_string_literal: true

require_relative '../test_helper'
require 'htm/admin'
require 'securerandom'
require 'stringio'

# Restoring tag names the old singularizer trimmed (alchemycms -> alchemycm)
class RestorePluralNameTest < Minitest::Test
  def restored(name, *contents) = HTM::Admin::TagCommands.restored_plural_name(name, contents)

  def test_names_the_nodes_spell_as_names_get_their_s_back
    assert_equal 'ai:activeagents', restored('ai:activeagent', 'Try ActiveAgents today')
    assert_equal 'ruby:state-machines', restored('ruby:state-machine', 'gem "state_machines"')
  end

  def test_endings_no_plural_has_and_hyphenated_skip_list_words
    assert_equal 'web:framework:rails:cms', restored('web:framework:rails:cm')
    assert_equal 'web:framework-ruby-on-rails:safety', restored('web:framework-ruby-on-rail:safety')
    assert_equal 'law:civil-rights', restored('law:civil-right')
    assert_equal 'os:chromeos', restored('os:chromeo')
  end

  def test_sis_terms_get_their_s_back
    assert_equal 'medicine:genetics:dyserythropoiesis', restored('medicine:genetics:dyserythropoiesi')
    assert_equal 'medicine:cell-death:necropsis', restored('medicine:cell-death:necropsi')
    assert_equal 'medicine:diagnosis', restored('medicine:diagnosis')
  end

  def test_ordinary_singulars_and_real_words_stay
    assert_equal 'web:framework:async-http', restored('web:framework:async-http')
    assert_equal 'web:async-io', restored('web:async-io')
    assert_equal 'user:preference', restored('user:preference', 'Users set preferences')
    assert_equal 'transport:rail', restored('transport:rail')
  end
end

# `htm tags restore_plurals --apply` against the test database
class RestorePluralsApplyTest < Minitest::Test
  def setup
    skip_without_database
    configure_htm_with_mocks
    # A digit at the end keeps restore_plurals from treating the root as a plural (e.g. "...aa" -> "...aas")
    @root = "rp#{SecureRandom.hex(4)}x0"
    content = "restore plurals test #{SecureRandom.hex(8)}"
    @node = HTM::Models::Node.create(content: content, content_hash: Digest::SHA256.hexdigest(content))
    @node.add_tags(["#{@root}:ruby-on-rail"])
    @child = HTM::Models::Node.create(content: "#{content} child", content_hash: Digest::SHA256.hexdigest("#{content} child"))
    @child.add_tags(["#{@root}:ruby-on-rail:turbo"])
  end

  def teardown
    return unless database_available?

    HTM::Models::Tag.dataset.unfiltered.where(Sequel.like(:name, "#{@root}%")).delete
    HTM::Models::Node.dataset.unfiltered.where(id: [@node, @child].compact.map(&:id)).delete
  end

  def test_renames_a_parent_and_its_subtree_once
    out = StringIO.new
    repairs = HTM::Admin::TagCommands::Console.new(out:).restore_plurals(@root, apply: true)

    assert_includes repairs, ["#{@root}:ruby-on-rail", "#{@root}:ruby-on-rails"]
    names = HTM::Models::Tag.where(Sequel.like(:name, "#{@root}%")).select_map(:name).sort
    assert_equal ["#{@root}:ruby-on-rails", "#{@root}:ruby-on-rails:turbo"], names
    assert_equal(names, [@node, @child].flat_map { it.reload.tags.map(&:name) })
  end
end
