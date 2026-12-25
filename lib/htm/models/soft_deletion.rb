# frozen_string_literal: true

class HTM
  module Models
    # Soft deletion of a row with a deleted_at column, for the models whose
    # default scope leaves deleted rows out. The model provides .with_deleted.
    # Node has its own version, which cascades to the rows that hang off it.
    module SoftDeletion
      # Soft delete: the row leaves the default scope and stays stored
      #
      # @return [Boolean] true
      #
      def soft_delete!
        update(deleted_at: Time.now)
        true
      end

      # Restore a soft-deleted row
      #
      # @return [Boolean] true
      #
      def restore!
        # The default scope excludes deleted rows, so update through with_deleted
        self.class.with_deleted.where(id:).update(deleted_at: nil)
        self.deleted_at = nil
        true
      end

      # @return [Boolean] whether the row is soft-deleted
      #
      def deleted? = !deleted_at.nil?
    end
  end
end
