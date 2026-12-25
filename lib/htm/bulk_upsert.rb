# frozen_string_literal: true

class HTM
  # Writes many rows of one table in batches, so that a second run of the
  # same data changes nothing: a row that is there with the same values is
  # not rewritten, and keeps its id and updated_at.
  #
  # Rows are found by a unique key. Rows of the table that are not in the
  # data are left alone.
  class BulkUpsert
    BATCH_SIZE = 1000

    # How many rows were read, and what became of them
    Counts = Data.define(:read, :inserted, :updated) do
      # @return [Integer] rows that were there with the same values
      def unchanged = read - inserted - updated

      # @param other [Counts]
      # @return [Counts] both together
      def +(other) = with(read: read + other.read, inserted: inserted + other.inserted, updated: updated + other.updated)
    end

    # @param table [Symbol]
    # @param key [Array<Symbol>] the columns of a unique index
    # @param columns [Array<Symbol>] the other columns written
    # @param db [Sequel::Database]
    def initialize(table, key:, columns:, db: HTM.db)
      stored, given = [table, :excluded].map { Sequel[it] }.map { |source| columns.map { source[it] } }
      @dataset = db[table].returning(Sequel.lit('(xmax = 0) AS inserted')).insert_conflict(
        target: key,
        update: { **columns.zip(given).to_h, updated_at: Sequel::CURRENT_TIMESTAMP },
        update_where: Sequel.lit('(?) IS DISTINCT FROM (?)', stored, given)
      )
      @columns = [*key, *columns]
    end

    # Write the rows. Call it in a transaction, so that a failure leaves nothing.
    #
    # @param rows [Enumerable<Hash>] a value for every column; no key twice
    # @return [Counts]
    def write(rows)
      rows.each_slice(BATCH_SIZE).sum(Counts.new(read: 0, inserted: 0, updated: 0)) { write_batch(it) }
    end

    # @param batch [Array<Hash>]
    # @return [Counts]
    def write_batch(batch)
      sql     = @dataset.multi_insert_sql(@columns, batch.map { it.values_at(*@columns) }).first
      written = @dataset.with_sql(sql).all
      added   = written.count { it[:inserted] }
      Counts.new(read: batch.size, inserted: added, updated: written.size - added)
    end
  end
end
