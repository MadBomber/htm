# frozen_string_literal: true

require_relative 'namespace'

class HTM
  # Lets one caller at a time look for a row and create it if it is missing
  #
  # Two robots, threads or jobs that both find nothing would both insert: the
  # second one fails on a unique index, or stores a duplicate where there is
  # none. The lock is a PostgreSQL advisory lock on the row's key, so it works
  # across processes, and callers with other keys, or in another namespace, do
  # not wait. Look for the row again inside the block.
  #
  # @example
  #   Tag.first(name:) || HTM::CreationLock.hold(:tag, name) { Tag.first(name:) || Tag.create(name:) }
  #
  module CreationLock
    # @param kind [Symbol] what is created
    # @param key [Array<Object>] what identifies it
    # @yield in a transaction, once no other caller holds the lock; it is
    #   released when the outermost transaction ends
    # @return [Object] the block's value
    #
    def self.hold(kind, *key)
      db = HTM.db
      db.transaction do
        db.fetch('SELECT pg_advisory_xact_lock(hashtextextended(?, 0))', "htm:#{[HTM::Namespace.home, kind, *key].join(':')}").all
        yield
      end
    end
  end
end
