# frozen_string_literal: true

require 'securerandom'

# Shared by the entity tests: names and node contents carrying one random
# marker per test, and the teardown that removes everything carrying it.
module EntityTestSupport
  def setup
    skip_without_database
    configure_htm_with_mocks
    @marker = "Zq#{SecureRandom.hex(4)}"
  end

  def teardown
    return unless database_available? && @marker

    HTM::Models::Node.dataset.unfiltered.where(Sequel.like(:content, "%#{@marker}%")).delete
    HTM::Models::Entity.with_deleted.where(Sequel.like(:name, "%#{@marker}%")).delete
    reset_htm_configuration
  end

  private

  # A name unique to this test
  def named(name) = "#{name} #{@marker}"

  def entity(name, type: 'person') = HTM::Models::Entity.create(name: named(name), entity_type: type)

  def node(text, **attributes)
    HTM::Models::Node.create(content: "#{text} #{@marker}", token_count: 3, **attributes)
  end

  # A proposition of +source+ holding +text+
  def proposition(text, source)
    fact = node(text, epistemic_status: 'extracted')
    HTM::Models::NodeLink.link(from: fact.id, to: source.id, kind: :derived_from, process: :proposition_job)
    fact
  end

  def mention(node, entity, surface_text: entity.name, **details)
    HTM::Models::NodeEntity.link(node_id: node.id, entity_id: entity.id, surface_text:, **details)
  end
end
