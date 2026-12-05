# frozen_string_literal: true

require_relative '../../lib/htm/migration'

# Bitemporal nodes: when a memory happened, not only when it was stored.
#
# created_at stays the transaction time (when HTM recorded the node). The new
# columns hold the event time:
#
# - occurred_at: when the event happened, or the start of the span a digest
#   or merged node covers. Never NULL: a BEFORE INSERT trigger fills it from
#   created_at, so any insert (and every existing row) has an event time.
# - occurred_until: end of that span (NULL for a single moment)
# - valid_from / valid_until: when a state was true. NULL valid_from means
#   from occurred_at; NULL valid_until means still true.
# - time_source: where occurred_at came from (recorded, stated, inferred,
#   derived, frontmatter, file)
#
# While time_source is 'recorded' the event time follows created_at, so a
# node whose created_at is corrected keeps the two in step.
class AddEventTimeToNodes < HTM::Migration
  TIME_SOURCES = %w[recorded stated inferred derived frontmatter file].freeze

  def up
    alter_table(:nodes) do
      add_column :occurred_at, :timestamptz
      add_column :occurred_until, :timestamptz
      add_column :valid_from, :timestamptz
      add_column :valid_until, :timestamptz
      add_column :time_source, String, null: false, default: 'recorded'
    end

    run "UPDATE nodes SET occurred_at = COALESCE(created_at, now())"
    run "ALTER TABLE nodes ALTER COLUMN occurred_at SET NOT NULL"

    run <<~SQL
      ALTER TABLE nodes
        ADD CONSTRAINT chk_nodes_time_source
        CHECK (time_source IN (#{TIME_SOURCES.map { "'#{it}'" }.join(', ')}))
    SQL
    run <<~SQL
      ALTER TABLE nodes
        ADD CONSTRAINT chk_nodes_occurred_span
        CHECK (occurred_until IS NULL OR occurred_until >= occurred_at)
    SQL
    run <<~SQL
      ALTER TABLE nodes
        ADD CONSTRAINT chk_nodes_valid_span
        CHECK (valid_until IS NULL OR valid_until >= COALESCE(valid_from, occurred_at))
    SQL

    create_trigger

    add_index :nodes, :occurred_at, name: :idx_nodes_occurred_at
    add_index :nodes, :valid_until, name: :idx_nodes_valid_until, where: Sequel.lit('valid_until IS NOT NULL')

    comment_columns
  end

  def down
    run "DROP TRIGGER IF EXISTS nodes_event_time ON nodes"
    run "DROP FUNCTION IF EXISTS nodes_event_time()"
    alter_table(:nodes) do
      drop_constraint :chk_nodes_time_source
      drop_constraint :chk_nodes_occurred_span
      drop_constraint :chk_nodes_valid_span
      drop_column :occurred_at
      drop_column :occurred_until
      drop_column :valid_from
      drop_column :valid_until
      drop_column :time_source
    end
  end

  private

  def create_trigger
    run <<~SQL
      CREATE FUNCTION nodes_event_time() RETURNS trigger
        LANGUAGE plpgsql AS $$
      BEGIN
        IF TG_OP = 'INSERT' THEN
          NEW.created_at := COALESCE(NEW.created_at, now());
          NEW.occurred_at := COALESCE(NEW.occurred_at, NEW.created_at);
        ELSIF NEW.time_source = 'recorded'
              AND NEW.created_at IS DISTINCT FROM OLD.created_at
              AND NEW.occurred_at IS NOT DISTINCT FROM OLD.occurred_at THEN
          NEW.occurred_at := NEW.created_at;
        END IF;
        RETURN NEW;
      END;
      $$
    SQL
    run <<~SQL
      CREATE TRIGGER nodes_event_time
        BEFORE INSERT OR UPDATE OF created_at ON nodes
        FOR EACH ROW EXECUTE FUNCTION nodes_event_time()
    SQL
  end

  def comment_columns
    {
      occurred_at: 'Event time: when it happened (start of the span for digests and merges); defaults to created_at',
      occurred_until: 'End of the event span (digests, merged nodes); NULL for a single moment',
      valid_from: 'When the state became true; NULL means from occurred_at',
      valid_until: 'When the state stopped being true (superseded); NULL means still true',
      time_source: 'Origin of occurred_at: recorded, stated, inferred, derived, frontmatter, file'
    }.each { |column, text| run "COMMENT ON COLUMN nodes.#{column} IS #{db.literal(text)}" }
  end
end
