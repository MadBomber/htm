# frozen_string_literal: true

require_relative "test_helper"
require_relative "entity_test_support"
require "minitest/mock"
require "tmpdir"

# The MCP entity tools, the entity arguments of recall, timeline and remember,
# and the entities the other tools' node output carries. No LLM: entities are
# linked by hand or by a stubbed extractor.
class MCPEntityToolsTest < Minitest::Test
  include EntityTestSupport

  PREFIX = "mcp_entity_test"

  def setup
    super
    return if skipped?

    require_relative "../lib/htm/mcp/server"
    HTM::MCP::Session.attach_logger(Logger.new(IO::NULL))
    HTM::MCP::Session.instance_variable_set(:@htm_instance, nil)
    HTM::MCP::Session.set_robot("#{PREFIX}_#{@marker}")
  end

  # A test that skips part-way has stored rows too, so a skip does not stop the cleanup
  def teardown
    return unless database_available?

    HTM::MCP::GroupSession.group_names.each { HTM::MCP::GroupSession.remove_group(it) }
    super
    HTM::Models::Robot.where(Sequel.like(:name, "#{PREFIX}%")).each do |robot|
      HTM::Models::RobotNode.where(robot_id: robot.id).delete
      robot.delete
    end
  end

  # registration

  def test_entity_tools_are_registered_under_their_names
    names = %w[entities entity related_entities entity_nodes entity_report add_entity remove_entity merge_entities
               unmerge_entity alias_entity forget_entity delete_entity]

    assert_equal names, HTM::MCP::ENTITY_TOOLS.map(&:tool_name)
    assert_empty HTM::MCP::ENTITY_TOOLS - HTM::MCP::ALL_TOOLS
    assert_equal 64, HTM::MCP::ALL_TOOLS.size
    assert_includes HTM::MCP::RESOURCES, HTM::MCP::EntitiesResource
    assert_equal 8, HTM::MCP::RESOURCES.size
  end

  def test_forget_and_delete_entity_are_destructive_and_the_readers_are_read_only
    readers = %w[entities entity related_entities entity_nodes entity_report]
    hints   = HTM::MCP::ENTITY_TOOLS.to_h { [it.tool_name, it.annotations] }

    assert_equal(%w[forget_entity delete_entity], hints.select { |_name, hint| hint[:destructive_hint] }.keys)
    assert_equal(readers, hints.select { |_name, hint| hint[:read_only_hint] }.keys)
  end

  def test_the_startup_prompt_names_entity_tools_that_exist
    prompt = HTM::StartupPrompt::MCP_TOOLS

    %w[entities entity_report].each do |tool|
      assert_includes prompt, tool
      assert_includes HTM::MCP::ALL_TOOLS.map(&:tool_name), tool
    end
  end

  def test_robot_team_tools_know_the_entity_curator
    status = call(HTM::MCP::RobotTeamsStatusTool, teams: ["entity_curator"])

    assert_equal ["entity_curator"], status["teams"].keys
    assert_equal(5, HTM::Robots.team_classes.keys.count { HTM::MCP::RobotTeamsStatusTool.description.include?(it) })
    assert_match(/merge duplicate entities/, HTM::MCP::RunRobotTeamsTool.description)
  end

  # enrich_pending

  def test_enrich_pending_knows_the_entities_kind
    assert_equal %w[embeddings tags entities propositions], HTM::MCP::EnrichPendingTool::KINDS
    assert_match(/entities for nodes that mention none/, HTM::MCP::EnrichPendingTool.description)
  end

  def test_enrich_pending_extracts_entities_when_asked_by_name_with_extraction_off
    memory = node("Globex signed")
    name   = named("Globex")
    HTM.configure do |config|
      config.entity.enabled   = false
      config.entity_extractor = ->(_text, _existing) { [{ text: "Globex", type: "organization", canonical_name: name }] }
    end

    result = awaiting(memory) { call(HTM::MCP::EnrichPendingTool, kinds: ["entities"]) }

    assert_equal({ "entities" => { "ok" => 1, "failed" => 0 } }, result["results"])
    assert_equal [name], memory.entities.map(&:name)
    assert_equal %w[embeddings entities tags], result["pending"].keys.sort
  end

  def test_enrich_pending_reports_zeros_when_no_node_awaits_entities
    result = awaiting(Struct.new(:id).new(-1)) { call(HTM::MCP::EnrichPendingTool, kinds: ["entities"]) }

    assert_equal({ "ok" => 0, "failed" => 0 }, result["results"]["entities"])
    assert_equal 0, result["pending"]["entities"]
  end

  def test_enrich_pending_leaves_entities_out_by_default_while_extraction_is_off
    HTM.configure { |config| config.entity.enabled = false }

    assert_equal(%w[embeddings tags propositions], enrich_steps { call(HTM::MCP::EnrichPendingTool) })
  end

  def test_enrich_pending_includes_entities_by_default_while_extraction_is_on
    HTM.configure { |config| config.entity.enabled = true }

    assert_equal(HTM::MCP::EnrichPendingTool::KINDS, enrich_steps { call(HTM::MCP::EnrichPendingTool) })
  end

  def test_enrich_pending_rejects_an_unknown_kind
    result = call(HTM::MCP::EnrichPendingTool, kinds: %w[entities horoscopes])

    refute result["success"]
    assert_match(/Unknown kind\(s\): horoscopes\. Known kinds: embeddings, tags, entities, propositions/, result["error"])
  end

  # remember

  def test_remember_links_the_entities_it_is_given
    stored = call(HTM::MCP::RememberTool, content: "Kickoff with #{named('Globex')}",
                                          entities: [{ "name" => named("Globex"), "type" => "organization" }])

    assert_equal [brief(HTM::EntityLookup.find!(named("Globex")))], stored["entities"]
    assert_equal stored["entities"], call(HTM::MCP::GetNodeTool, node_id: stored["node_id"])["node"]["entities"]
  end

  def test_remember_rejects_entities_it_cannot_use
    unconfigured = call(HTM::MCP::RememberTool, content: "x #{@marker}", entities: [{ name: named("Globex"), type: "starship" }])
    nameless     = call(HTM::MCP::RememberTool, content: "y #{@marker}", entities: [{ type: "person" }])

    assert_match(/starship/, unconfigured["error"])
    refute nameless["success"]
    assert_equal 0, HTM::Models::Node.where(Sequel.like(:content, "%#{@marker}%")).count
  end

  def test_remember_reports_extracted_entities
    name = named("Alice Chen")
    HTM.configure do |config|
      config.entity.enabled   = true
      config.entity_extractor = ->(_text, _existing) { [{ text: name, type: "person", canonical_name: name }] }
    end

    stored = call(HTM::MCP::RememberTool, content: "#{name} joined")

    assert_equal [brief(HTM::EntityLookup.find!(name))], stored["entities"]
  ensure
    HTM::EntityService.reset_circuit_breaker!
  end

  # recall

  def test_recall_filters_by_entity_and_carries_entities
    alice, _bob = people

    result = call(HTM::MCP::RecallTool, query: @marker, strategy: "fulltext", entity: alice.name)

    assert_equal [@both.id, @alice_only.id].sort, ids(result["results"]).sort
    assert_includes result["results"].first["entities"], brief(alice)
  end

  def test_recall_matches_any_or_all_of_several_entities
    alice, bob = people
    names = [alice.name, bob.id.to_s]

    any = call(HTM::MCP::RecallTool, query: @marker, strategy: "fulltext", entities: names)
    all = call(HTM::MCP::RecallTool, query: @marker, strategy: "fulltext", entities: names, entity_match: "all")

    assert_equal [@both.id, @alice_only.id, @bob_only.id].sort, ids(any["results"]).sort
    assert_equal [@both.id], ids(all["results"])
  end

  def test_recall_filters_by_entity_type
    people
    place = entity("Berlin", type: "location")
    mention(@bob_only, place)

    result = call(HTM::MCP::RecallTool, query: @marker, strategy: "fulltext", entity_type: "location,event")

    assert_equal [@bob_only.id], ids(result["results"])
  end

  def test_recall_finds_nothing_for_an_unknown_entity_and_rejects_a_bad_match
    people

    unknown = call(HTM::MCP::RecallTool, query: @marker, strategy: "fulltext", entity: "Nobody #{@marker}")
    invalid = call(HTM::MCP::RecallTool, query: @marker, strategy: "fulltext", entity: "x", entity_match: "most")

    assert_equal [true, 0], unknown.values_at("success", "count")
    assert_match(/entity_match/, invalid["error"])
  end

  # timeline and first_mention

  def test_timeline_of_an_entity
    alice, _bob = people

    result = call(HTM::MCP::TimelineTool, entity: alice.name)

    assert_equal [brief(alice), 1], result.values_at("entity", "count")
    assert_equal [@alice_only.id, @both.id].sort, result["histories"].first["node_ids"].sort
    assert_nil call(HTM::MCP::TimelineTool, node_id: @both.id).fetch("entity")
  end

  def test_timeline_takes_the_type_of_an_entity
    planet  = entity("Mercury", type: "location")
    product = entity("Mercury", type: "product")
    mention(node("mercury shipped"), product)

    assert_match(/names 2 entities .*, or pass entity_type\z/, call(HTM::MCP::TimelineTool, entity: planet.name)["error"])
    assert_equal [brief(product), 1], call(HTM::MCP::TimelineTool, entity: planet.name, entity_type: "product").values_at("entity", "count")
    assert_match(/\Aunknown entity type "bogus"; the known types are /,
                 call(HTM::MCP::TimelineTool, entity: planet.name, entity_type: "bogus")["error"])
  end

  def test_timeline_needs_exactly_one_subject
    alice, _bob = people

    assert_equal "Give a query, a node_id or an entity", call(HTM::MCP::TimelineTool)["error"]
    assert_match(/not both/, call(HTM::MCP::TimelineTool, entity: alice.name, node_id: @both.id)["error"])
    assert_match(/not found|no entity/i, call(HTM::MCP::TimelineTool, entity: "Nobody #{@marker}")["error"])
  end

  def test_first_mention_names_the_entity_it_resolved
    alice, _bob = people

    named    = call(HTM::MCP::FirstMentionTool, query: alice.name)
    searched = call(HTM::MCP::FirstMentionTool, query: "nothing like #{@marker}xyz")

    assert_equal({ "id" => alice.id, "name" => alice.name, "type" => "person" }, named["entity"])
    assert_equal 2, named["matches"]
    assert_nil searched.fetch("entity")
  end

  # entities

  def test_entities_lists_the_most_mentioned_first
    alice, bob = people
    mention(node("third"), alice)

    listed = call(HTM::MCP::EntitiesTool, type: "person", limit: 1000)["entities"].select { it["name"].include?(@marker) }

    assert_equal([[alice.name, 3], [bob.name, 2]], listed.map { it.values_at("name", "mention_count") })
    assert_equal %w[aliases description first_seen_at id last_seen_at mention_count name type], listed.first.keys.sort
  end

  def test_entities_searches_names_and_aliases_with_typos
    alice, bob = people
    alice.add_alias(named("Doctor Chenowith"))
    typo = alice.name.sub("Alice", "Alicce")

    by_name  = call(HTM::MCP::EntitiesTool, query: typo, min_similarity: 0.5)
    by_alias = call(HTM::MCP::EntitiesTool, query: named("Doctor Chenowith"), min_similarity: 0.9)
    typed    = call(HTM::MCP::EntitiesTool, query: typo, type: "location", min_similarity: 0.5)

    assert_equal alice.name, by_name["entities"].first["name"]
    refute_includes by_name["entities"].map { it["id"] }, bob.id
    assert_equal([alice.id], by_alias["entities"].map { it["id"] })
    assert_equal 0, typed["count"]
  end

  def test_entities_search_gives_the_entity_a_merged_match_stands_for
    alice, _bob = people
    entity("Allie Chenoweth").merge_into!(alice)

    found = call(HTM::MCP::EntitiesTool, query: named("Allie Chenoweth"), min_similarity: 0.9)

    assert_equal([alice.id], found["entities"].map { it["id"] })
  end

  def test_entities_rejects_a_bad_limit
    refute call(HTM::MCP::EntitiesTool, limit: 0)["success"]
    assert_match(/limit/, call(HTM::MCP::EntitiesTool, query: "x", limit: 0)["error"])
  end

  # entity

  def test_entity_shows_one_entity_by_name_alias_or_id
    alice, _bob = people
    alice.add_alias(named("Dr. Chen"))

    views = [alice.name, named("dr. chen"), alice.id.to_s].map { call(HTM::MCP::EntityTool, entity: it)["entity"] }

    assert_equal [alice.id], views.map { it["id"] }.uniq
    assert_equal [[named("Dr. Chen")], 2], views.first.values_at("aliases", "mention_count")
    assert_equal @alice_only.occurred_at.iso8601, views.first["first_seen_at"]
  end

  def test_entity_reports_an_unknown_entity
    result = call(HTM::MCP::EntityTool, entity: "Nobody #{@marker}")

    refute result["success"]
    assert_match(/Nobody #{@marker}/, result["error"])
  end

  def test_entity_reports_an_ambiguous_name_until_a_type_or_id_settles_it
    planet  = entity("Mercury", type: "location")
    element = entity("Mercury", type: "product")

    ambiguous = call(HTM::MCP::EntityTool, entity: planet.name)

    assert_match(/names 2 entities/, ambiguous["error"])
    assert_equal element.id, call(HTM::MCP::EntityTool, entity: planet.name, type: "product")["entity"]["id"]
    assert_equal planet.id, call(HTM::MCP::EntityTool, entity: planet.id.to_s)["entity"]["id"]
  end

  # the entity key, the type argument, an unknown type

  def test_tools_about_one_entity_echo_it_as_an_object
    alice, _bob = people
    target = node("to unlink")
    mention(target, alice)
    about = brief(alice)

    assert_equal about, call(HTM::MCP::RelatedEntitiesTool, entity: alice.name)["entity"]
    assert_equal about, call(HTM::MCP::EntityNodesTool, entity: alice.id.to_s)["entity"]
    assert_equal about, call(HTM::MCP::RemoveEntityTool, node_id: target.id, entity: alice.name)["entity"]
    assert_equal about, call(HTM::MCP::ForgetEntityTool, entity: alice.name, confirm: "confirmed")["entity"]
  end

  def test_every_tool_naming_an_entity_takes_its_type
    planet  = entity("Mercury", type: "location")
    product = entity("Mercury", type: "product")
    target  = node("mercury shipped")
    mention(target, product)
    shared  = { entity: planet.name }
    tools   = { HTM::MCP::EntityTool => {}, HTM::MCP::RelatedEntitiesTool => {}, HTM::MCP::EntityNodesTool => {},
                HTM::MCP::EntityReportTool => {}, HTM::MCP::AliasEntityTool => { alias_text: named("Quicksilver") },
                HTM::MCP::RemoveEntityTool => { node_id: target.id }, HTM::MCP::ForgetEntityTool => { confirm: "confirmed" },
                HTM::MCP::DeleteEntityTool => {} }

    tools.each do |tool, arguments|
      assert_match(/names 2 entities .*, or pass type\z/, call(tool, **shared, **arguments)["error"], tool.name)
      assert_match(/\Aunknown entity type "bogus"; the known types are person, organization, /,
                   call(tool, **shared, **arguments, type: "bogus")["error"], tool.name)
      assert_equal product.id, call(tool, **shared, **arguments, type: "product")["entity"]["id"], tool.name
    end
  end

  def test_entities_and_recall_report_an_unknown_type
    unknown = /\Aunknown entity type "bogus"; the known types are person, organization, /

    assert_match unknown, call(HTM::MCP::EntitiesTool, type: "bogus")["error"]
    assert_match unknown, call(HTM::MCP::EntitiesTool, query: "alice", type: "bogus")["error"]
    assert_match unknown, call(HTM::MCP::RecallTool, query: @marker, strategy: "fulltext", entity_type: "person,bogus")["error"]
    assert_match unknown, call(HTM::MCP::MergeEntitiesTool, entity: "a", into: "b", type: "bogus")["error"]
  end

  # unmentioned entities, delete_entity

  def test_entities_lists_the_unmentioned_ones_when_asked
    alice, _bob = people
    lonely = entity("Lonely")

    listed = call(HTM::MCP::EntitiesTool, type: "person", unmentioned: true, limit: 100_000)

    assert listed["unmentioned"]
    assert_includes ids(listed["entities"]), lonely.id
    refute_includes ids(listed["entities"]), alice.id
    assert_equal false, call(HTM::MCP::EntitiesTool, type: "person", limit: 1)["unmentioned"]
    assert_match(/unmentioned lists/, call(HTM::MCP::EntitiesTool, query: "lonely", unmentioned: true)["error"])
  end

  def test_delete_entity_removes_an_entity_nothing_mentions
    alice, _bob = people
    lonely = entity("Lonely")

    deleted = call(HTM::MCP::DeleteEntityTool, entity: lonely.name)

    assert_equal [true, brief(lonely)], deleted.values_at("success", "entity")
    assert_match(/Entity not found/, call(HTM::MCP::EntityTool, entity: lonely.name)["error"])
    assert_match(/is mentioned by 2 active nodes; forget its memories \(forget_entity\)/,
                 call(HTM::MCP::DeleteEntityTool, entity: alice.name)["error"])
  end

  # related_entities, entity_nodes, entity_report

  def test_related_entities_weighs_shared_memories
    alice, bob = people

    result = call(HTM::MCP::RelatedEntitiesTool, entity: alice.name)

    assert_equal [{ "id" => bob.id, "name" => bob.name, "type" => "person", "weight" => 1 }], result["related"]
    refute call(HTM::MCP::RelatedEntitiesTool, entity: "Nobody #{@marker}")["success"]
    refute call(HTM::MCP::RelatedEntitiesTool, entity: alice.name, limit: 0)["success"]
  end

  def test_entity_nodes_lists_the_memories_latest_first
    alice, _bob = people
    @both.add_tags(["mcpentity:#{@marker.downcase}"])

    result = call(HTM::MCP::EntityNodesTool, entity: alice.name)
    recent = call(HTM::MCP::EntityNodesTool, entity: alice.name, timeframe: "2024-01-01..2024-12-31")

    assert_equal [@both.id, @alice_only.id], ids(result["nodes"])
    assert_equal [nil, nil, "2024-01-01..2024-12-31"], [*result.values_at("as_of", "timeframe"), recent["timeframe"]]
    assert_equal([alice.id], result["nodes"].last["entities"].map { it["id"] })
    assert_equal ["mcpentity", "mcpentity:#{@marker.downcase}"], result["nodes"].first["tags"].sort
    assert_equal 2, result["nodes"].first["entities"].size
    assert_equal [@both.id], ids(recent["nodes"])
  ensure
    HTM::Models::Tag.where(Sequel.like(:name, "mcpentity%")).delete
  end

  def test_entity_nodes_reports_bad_arguments
    alice, _bob = people

    refute call(HTM::MCP::EntityNodesTool, entity: "Nobody #{@marker}")["success"]
    refute call(HTM::MCP::EntityNodesTool, entity: alice.name, timeframe: "auto")["success"]
    refute call(HTM::MCP::EntityNodesTool, entity: alice.name, limit: -1)["success"]
  end

  def test_entity_report_holds_everything_about_an_entity
    alice, bob = people
    HTM::MCP::Session.htm_instance.forget(@alice_only.id)

    report = call(HTM::MCP::EntityReportTool, entity: alice.name)

    assert_equal alice.name, report["entity"]["name"]
    assert_equal({ "nodes" => 1, "deleted_nodes" => 1, "mentions" => 1 }, report["counts"])
    assert_equal([bob.name], report["related"].map { it["name"] })
    assert_equal([[@both.id, [alice.name]]], report["nodes"].map { it.values_at("id", "mentioned_as") })
    assert_equal @both.occurred_at.iso8601, report["nodes"].first["occurred_at"]
    refute call(HTM::MCP::EntityReportTool, entity: "Nobody #{@marker}")["success"]
  end

  # corrections

  def test_add_and_remove_an_entity_on_a_node
    target = node("Initech signed")

    added   = call(HTM::MCP::AddEntityTool, node_id: target.id, name: named("Initech"), type: "organization")
    removed = call(HTM::MCP::RemoveEntityTool, node_id: target.id, entity: named("Initech"))

    assert_equal [named("Initech"), "organization"], added["entity"].values_at("name", "type")
    assert_equal [added["entity"]], added["entities"]
    assert_equal %w[id name type], added["entity"].keys
    assert_equal [1, []], removed.values_at("removed", "entities")
    assert_equal 0, call(HTM::MCP::RemoveEntityTool, node_id: target.id, entity: named("Initech"))["removed"]
  end

  def test_add_entity_reports_bad_arguments
    target = node("Initech signed")

    assert_equal "unknown entity type \"starship\"; the configured types are #{HTM.config.entity_types.join(', ')} " \
                 "(entity.types and entity.custom_types)",
                 call(HTM::MCP::AddEntityTool, node_id: target.id, name: named("X"), type: "starship")["error"]
    refute call(HTM::MCP::AddEntityTool, node_id: -1, name: named("X"), type: "person")["success"]
    refute call(HTM::MCP::AddEntityTool, node_id: 2**40, name: named("X"), type: "person")["success"]
    refute call(HTM::MCP::RemoveEntityTool, node_id: target.id, entity: "Nobody #{@marker}")["success"]
  end

  def test_merge_and_unmerge_entities
    alice, _bob = people
    duplicate = entity("A. Chen")
    mention(node("third"), duplicate)

    merged   = call(HTM::MCP::MergeEntitiesTool, entity: duplicate.name, into: alice.name)
    restored = call(HTM::MCP::UnmergeEntityTool, entity: duplicate.name)

    assert_equal [brief(duplicate), brief(alice)], merged.values_at("merged", "into")
    assert_match(/unmerge_entity/, merged["message"])
    assert_equal [duplicate.id, 1], restored["entity"].values_at("id", "mention_count")
    assert_equal 2, call(HTM::MCP::EntityTool, entity: alice.name)["entity"]["mention_count"]
  end

  def test_merge_and_unmerge_report_what_they_cannot_do
    alice, _bob = people

    assert_match(/same|itself/i, call(HTM::MCP::MergeEntitiesTool, entity: alice.name, into: alice.id.to_s)["error"])
    refute call(HTM::MCP::MergeEntitiesTool, entity: "Nobody #{@marker}", into: alice.name)["success"]
    refute call(HTM::MCP::UnmergeEntityTool, entity: alice.name)["success"]
  end

  def test_alias_entity
    alice, bob = people

    aliased = call(HTM::MCP::AliasEntityTool, entity: alice.name, alias_text: named("Dr. Chen"))

    assert_equal [named("Dr. Chen")], aliased["entity"]["aliases"]
    assert_equal alice.id, call(HTM::MCP::EntityTool, entity: named("Dr. Chen"))["entity"]["id"]
    refute call(HTM::MCP::AliasEntityTool, entity: alice.name, alias_text: bob.name)["success"]
    refute call(HTM::MCP::AliasEntityTool, entity: alice.name, alias_text: " ")["success"]
    refute call(HTM::MCP::AliasEntityTool, entity: "Nobody #{@marker}", alias_text: "x")["success"]
  end

  def test_forget_entity_needs_confirmation_and_is_undone_by_restore
    alice, _bob = people

    refused   = call(HTM::MCP::ForgetEntityTool, entity: alice.name, confirm: "yes")
    forgotten = call(HTM::MCP::ForgetEntityTool, entity: alice.name, confirm: "confirmed")

    assert_match(/confirm/, refused["error"])
    assert_equal [2, [@alice_only.id, @both.id].sort], [forgotten["count"], forgotten["node_ids"].sort]
    assert_equal 0, call(HTM::MCP::EntityTool, entity: alice.name)["entity"]["mention_count"]
    call(HTM::MCP::RestoreTool, node_id: @both.id)
    assert_equal 1, call(HTM::MCP::EntityTool, entity: alice.name)["entity"]["mention_count"]
    refute call(HTM::MCP::ForgetEntityTool, entity: "Nobody #{@marker}", confirm: "confirmed")["success"]
  end

  # node output of the other tools, and resources

  def test_node_listings_carry_entities
    alice, _bob = people
    @both.add_tags(["mcpentity:#{@marker.downcase}"])
    alice_view = brief(alice)

    by_topic = call(HTM::MCP::FindByTopicTool, topic: "mcpentity:#{@marker.downcase}", exact: true)["results"]
    recent   = JSON.parse(HTM::MCP::RecentMemoriesResource.new.content)["recent_memories"]

    assert_equal [@both.id], ids(by_topic)
    assert_includes by_topic.first["entities"], alice_view
    assert_includes recent.find { it["id"] == @both.id }["entities"], alice_view
  ensure
    HTM::Models::Tag.where(Sequel.like(:name, "mcpentity%")).delete
  end

  def test_find_by_topic_keeps_the_order_and_skips_missing_nodes
    tool = HTM::MCP::FindByTopicTool.new
    first  = node("one")
    second = node("two")

    assert_equal([second.id, first.id], tool.send(:topic_results, [second.id, -1, first.id]).map { it[:id] })
  end

  def test_file_chunks_and_group_working_memory_carry_entities
    Dir.mktmpdir do |dir|
      path = File.join(dir, "notes.md")
      File.write(path, "# Notes #{@marker}\n\nGlobex text #{@marker}.\n")
      call(HTM::MCP::LoadFileTool, path:)
      chunk = call(HTM::MCP::FileInfoTool, path:)["chunks"].first
      call(HTM::MCP::AddEntityTool, node_id: chunk["id"], name: named("Globex"), type: "organization")

      chunks = call(HTM::MCP::FileInfoTool, path:)["chunks"]

      assert_equal [[brief(HTM::EntityLookup.find!(named("Globex")))], 0], chunks.first.values_at("entities", "position")
      call(HTM::MCP::UnloadFileTool, path:)
    end
  end

  def test_group_working_memory_carries_entities
    group_name = "g-#{@marker}"
    call(HTM::MCP::CreateGroupTool, name: group_name)
    stored = call(HTM::MCP::GroupRememberTool, group_name:, content: "shared #{@marker}")
    call(HTM::MCP::AddEntityTool, node_id: stored["node_id"], name: named("Globex"), type: "organization")

    contents = call(HTM::MCP::GetGroupWorkingMemoryTool, group_name:)["contents"]

    assert_equal([[brief(HTM::EntityLookup.find!(named("Globex")))]], contents.map { it["entities"] })
  end

  def test_entities_resource_and_statistics
    alice, _bob = people

    listed = JSON.parse(HTM::MCP::EntitiesResource.new.content)
    stats  = JSON.parse(HTM::MCP::MemoryStatsResource.new.content)
    config = JSON.parse(HTM::MCP::ConfigResource.new.content)

    assert_equal "htm://entities", HTM::MCP::EntitiesResource.uri
    assert_equal listed["count"], listed["entities"].size
    assert_operator stats["total_entities"], :>=, 2
    assert_equal [false, "exact"], config["entity"].values_at("enabled", "resolution")
    assert_includes config["entity"]["types"], "person"
    assert_equal(most_mentioned_ids(HTM::MCP::EntitiesResource::LIMIT), listed["entities"].map { it["id"] })
    assert_includes most_mentioned_ids(100_000), alice.id
  end

  private

  # Alice and Bob: one node mentioning both (2024), one each (2023)
  def people
    alice = entity("Alice Chen")
    bob   = entity("Bob Stone")
    @alice_only = node("alpha alice", occurred_at: Time.utc(2023, 1, 1))
    @bob_only   = node("alpha bob", occurred_at: Time.utc(2023, 6, 1))
    @both       = node("alpha both", occurred_at: Time.utc(2024, 3, 1))
    [@alice_only, @both].each { mention(it, alice) }
    [@bob_only, @both].each { mention(it, bob) }
    [alice, bob]
  end

  # Run the block with +memory+ the only node waiting for entities
  def awaiting(memory, &)
    HTM::Admin::EntityCommands.stub(:nodes_awaiting_entities, -> { HTM::Models::Node.where(id: memory.id) }, &)
  end

  # The enrich steps the block runs, in order, with each step stubbed out
  def enrich_steps(&run)
    steps = []
    HTM::MCP::EnrichPendingTool::KINDS.reduce(run) do |inner, kind|
      -> { HTM::Admin::EnrichCommands.stub(:"process_#{kind}", ->(out:) { (steps << kind) && out && nil }) { inner.call } }
    end.call
    steps
  end

  # Ids of the +limit+ entities the session's memory lists as most mentioned
  def most_mentioned_ids(limit) = HTM::MCP::Session.htm_instance.entities(limit:).map { it[:id] }

  def ids(entries) = entries.map { it["id"] }

  # An entity as the tools echo it
  def brief(entity) = { "id" => entity.id, "name" => entity.name, "type" => entity.entity_type }

  def call(tool, **) = JSON.parse(tool.new.call(**))
end
