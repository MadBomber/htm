# frozen_string_literal: true

require_relative 'bulk_upsert'

class HTM
  # Entity authorities: published records of real things, kept in
  # authority_records
  #
  # Spelling cannot tell that HMG14 is HMGN1, nor that GATA1 is not GATA2. An
  # authority can: each of its records is one thing with an identifier, an
  # approved name and synonyms. HTM::EntityResolver asks it about a name, for
  # the entity types of the profiles that list it.
  module Authority
    # What storing an authority did. absent counts the stored records that the
    # new file does not have; they are kept.
    Result = Data.define(:authority, :counts, :absent) do
      # @return [Hash] authority:, read:, inserted:, updated:, unchanged:, absent:
      def to_h = { authority:, **counts.to_h, unchanged: counts.unchanged, absent: }
    end

    COLUMNS = %i[entity_type name names folded].freeze

    class << self
      # Store the records of an authority, or bring the stored ones up to
      # date. Storing the same records again changes nothing. All or nothing
      # is stored.
      #
      # @param name [String, Symbol] what the authority is called ("hgnc")
      # @param records [Enumerable<HTM::Domain::AuthorityRecord>]
      # @return [Result]
      # @raise [HTM::DomainError] for a name that is not letters, digits, "-" and "_"
      def store(name, records)
        name = name.to_s
        raise HTM::DomainError, "Unusable authority name #{name.inspect}" unless Domain::Values.name?(name)

        rows   = rows(name, records)
        result = HTM.db.transaction { write(name, rows) }
        Models::AuthorityRecord.db.run('ANALYZE authority_records')
        result
      end

      # @return [Hash{String => Integer}] the stored authorities and their number of records
      def stored = Models::AuthorityRecord.group_and_count(:authority).order(:authority).to_hash(:authority, :count)

      # Delete an authority's records. Entities keep their names and identifiers.
      #
      # @param name [String, Symbol]
      # @return [Integer] records deleted
      def remove(name) = Models::AuthorityRecord.of(name).delete

      # The records a name can only mean: from each authority asked about the
      # type, its one record with that approved name, else its one record with
      # that synonym. An authority with several has no answer.
      #
      # @param name [String]
      # @param type [String] a normalized entity type
      # @return [Array<Models::AuthorityRecord>] in the profiles' order; [] without a
      #   query when no active profile lists an authority for the type
      def records(name, type:)
        HTM.config.active_domain.authority_sources(type).filter_map { record(it, name, type) }
      end

      # The records with the identifiers, in the authorities asked about the type
      #
      # @param external_ids [Array<String>]
      # @param type [String] a normalized entity type
      # @return [Array<Models::AuthorityRecord>] [] without a query when there is none to look for
      def identified(external_ids, type:)
        names = external_ids.any? ? HTM.config.active_domain.authority_sources(type).map(&:name) : []
        names.any? ? Models::AuthorityRecord.where(authority: names, external_id: external_ids, entity_type: type).order(:id).all : []
      end

      private

      # @param source [Domain::AuthoritySource]
      # @return [Models::AuthorityRecord, nil]
      def record(source, name, type)
        column, text = source.key(name)
        found    = Models::AuthorityRecord.of(source.name).where(entity_type: type).called(column, text).all
        approved = found.select { it[column].first == text }
        [approved, found].find(&:one?)&.first
      end

      # @return [Result]
      def write(name, rows)
        counts = BulkUpsert.new(:authority_records, key: %i[authority external_id], columns: COLUMNS).write(rows.each_value)
        absent = Models::AuthorityRecord.of(name).select_map(:external_id).count { !rows.key?(it) }
        Result.new(authority: name, counts:, absent:)
      end

      # @return [Hash{String => Hash}] external id => column values, a repeated identifier taken once
      def rows(authority, records)
        records.each_with_object({}) do |record, rows|
          external_id = record.external_id
          name        = EntityText.normalize_name(record.name)
          names       = [name, *record.synonyms.map { EntityText.normalize_name(it) }].reject(&:empty?).uniq
          rows[external_id] ||= {
            authority:, external_id:, entity_type: record.entity_type, name:,
            names: Sequel.pg_array(names, :text), folded: Sequel.pg_array(names.map { Domain::Slug.fold(it) }.uniq, :text)
          }
        end
      end
    end
  end
end
