# frozen_string_literal: true

class HTM
  # pgvector's search settings, applied to every pooled connection
  #
  # The HNSW index hands PostgreSQL a list of candidates, and deleted or
  # filtered rows are taken out of it afterwards. With hnsw.iterative_scan off
  # (the default before pgvector 1.0) the scan ends there, so a search can
  # return fewer rows than its limit while matching rows exist. With
  # strict_order the scan goes on until the limit is met or
  # hnsw.max_scan_tuples rows have been visited, nearest first.
  #
  # hnsw.ef_search is the size of that list: larger finds more of the true
  # nearest rows and takes longer.
  module VectorSession
    ITERATIVE_SCAN = 'strict_order'

    # hnsw.ef_search when database.hnsw_ef_search is not set
    DEFAULT_EF_SEARCH = 200

    @warned = false
    @lock   = Mutex.new

    module_function

    # Apply the settings to a new connection. A server that lacks or refuses
    # one goes on without it, with one warning per process.
    #
    # @param conn [PG::Connection]
    # @param ef_search [Integer]
    # @return [void]
    #
    def prepare(conn, ef_search: DEFAULT_EF_SEARCH)
      wanted = settings(ef_search:)
      missing = load_library(conn) ? wanted.keys - known(conn) : []
      warn_missing(missing) if missing.any?
      wanted.except(*missing).each { |name, value| conn.exec("SET #{name} = #{value}") }
    rescue PG::ServerError => e
      warn_once("PostgreSQL refused a vector search setting: #{e.message.strip}")
    end

    # @param names [Array<String>] the settings this pgvector lacks
    # @return [void]
    #
    def warn_missing(names)
      warn_once("this pgvector has no #{names.join(' or ')}: " \
                'filtered vector searches can return fewer rows than asked for')
    end

    # @param ef_search [Integer]
    # @return [Hash{String => Object}] pgvector setting => value
    #
    def settings(ef_search:)
      { 'hnsw.ef_search' => Integer(ef_search), 'hnsw.iterative_scan' => ITERATIVE_SCAN }
    end

    # Load pgvector's library into the session, which defines its settings.
    # What it supports is asked of the library, not of pg_extension: a server
    # can run a newer library than the version recorded there.
    #
    # @param conn [PG::Connection]
    # @return [Boolean] false before the extension is created; PostgreSQL then
    #   keeps the settings until the library is loaded
    #
    def load_library(conn)
      conn.exec("SELECT '{1:1}/1'::sparsevec")
      true
    rescue PG::UndefinedObject
      false
    end

    # @param conn [PG::Connection] with the library loaded
    # @return [Array<String>] the names of the hnsw settings it has
    #
    def known(conn) = conn.exec("SELECT name FROM pg_settings WHERE name LIKE 'hnsw.%'").values.flatten

    # Log +message+ unless this process already logged one
    #
    # @return [void]
    #
    def warn_once(message)
      first = @lock.synchronize { !@warned && (@warned = true) }
      HTM.logger.warn("VectorSession: #{message}") if first
    end

    # Forget the warning already given (for tests)
    def reset_warning! = @lock.synchronize { @warned = false }
  end
end
