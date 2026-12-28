# frozen_string_literal: true

require_relative '../../lib/htm/migration'

# The domain profiles given to a namespace with HTM::Domain.assign
#
# A namespace without a row uses domain.namespaces or domain.profiles of the
# configuration, so nothing changes until a domain is assigned.
class CreateNamespaceDomains < HTM::Migration
  def up
    create_table(:namespace_domains) do
      String :namespace, text: true, primary_key: true
      column :profiles, 'text[]', null: false
      column :created_at, :timestamptz, null: false, default: Sequel::CURRENT_TIMESTAMP
      column :updated_at, :timestamptz, null: false, default: Sequel::CURRENT_TIMESTAMP
    end
    run "COMMENT ON TABLE namespace_domains IS 'The domain profiles assigned to a namespace; one without a row uses the configured ones'"
    run "COMMENT ON COLUMN namespace_domains.profiles IS 'Names of domain profiles, in order of precedence'"
  end

  def down = drop_table(:namespace_domains)
end
