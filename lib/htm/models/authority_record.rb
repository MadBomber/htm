# frozen_string_literal: true

class HTM
  module Models
    # AuthorityRecord: one real thing in an imported authority file, with its
    # identifier, approved name and synonyms (see HTM::Authority)
    class AuthorityRecord < Sequel::Model(:authority_records)
      plugin :validation_helpers
      plugin :timestamps, update_on_create: true

      # Other names of a record that no other record of its authority and type
      # has. PostgreSQL compares them folded, since aliases ignore case.
      OWN_NAMES_SQL = <<~SQL
        SELECT given.name FROM unnest(:names) AS given(name)
        WHERE NOT EXISTS (SELECT 1 FROM authority_records other
                          WHERE other.folded @> ARRAY[btrim(regexp_replace(lower(given.name), '[^[:alnum:]]+', ' ', 'g'))]
                          AND other.authority = :authority AND other.entity_type = :type AND other.id <> :id)
      SQL

      def validate
        super
        validates_presence %i[authority external_id entity_type name]
      end

      dataset_module do
        # @param name [String, Symbol] an authority's name
        def of(name) = where(authority: name.to_s)

        # The records with a name (see HTM::Domain::AuthoritySource#key)
        #
        # @param column [Symbol] names or folded; the approved name is the first of either
        # @param text [String] as that column holds names
        def called(column, text) = where(Sequel.lit('? @> ARRAY[?]::text[]', column, text))
      end

      # The names that can only mean this record. A synonym two records share
      # says nothing about which of them is meant.
      #
      # @return [Array<String>]
      def own_names
        db.fetch(OWN_NAMES_SQL, names: Sequel.pg_array(names.to_a, :text), authority:, type: entity_type, id:).select_map(:name)
      end
    end
  end
end
