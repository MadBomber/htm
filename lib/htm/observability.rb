# frozen_string_literal: true

class HTM
  # Observability module for monitoring and metrics collection
  #
  # Provides comprehensive monitoring of HTM components including:
  # - Connection pool health monitoring with alerts
  # - Query timing and performance metrics
  # - Cache efficiency tracking
  # - Service health checks
  # - Memory usage statistics
  #
  # @example Basic usage
  #   stats = HTM::Observability.collect_all
  #   puts stats[:connection_pool][:status]  # => :healthy
  #
  # @example Connection pool monitoring
  #   pool_stats = HTM::Observability.connection_pool_stats
  #   if pool_stats[:status] == :exhausted
  #     logger.error "Connection pool exhausted!"
  #   end
  #
  # @example Health check
  #   if HTM::Observability.healthy?
  #     puts "All systems operational"
  #   else
  #     puts "Health check failed: #{HTM::Observability.health_check[:issues]}"
  #   end
  #
  module Observability
    # Connection pool utilization thresholds
    POOL_WARNING_THRESHOLD = 0.75  # 75% utilization triggers warning
    POOL_CRITICAL_THRESHOLD = 0.90 # 90% utilization triggers critical

    # Pool status => [log level, label] for statuses worth logging
    POOL_LOG_LEVELS = {
      exhausted: [:error, 'EXHAUSTED'],
      critical: [:warn, 'CRITICAL'],
      warning: [:warn, 'WARNING']
    }.freeze

    # Health check key => PostgreSQL extension name
    EXTENSIONS = { pgvector: 'vector', pg_trgm: 'pg_trgm' }.freeze

    # Timing metrics storage (thread-safe)
    @metrics_mutex = Mutex.new
    @query_timings = []
    @embedding_timings = []
    @tag_extraction_timings = []
    @max_timing_samples = 1000

    class << self
      # Collect all observability metrics
      #
      # @return [Hash] Comprehensive metrics including:
      #   - :connection_pool - Pool stats with health status
      #   - :cache - Query cache hit rates and size
      #   - :circuit_breakers - Service circuit breaker states
      #   - :query_timings - Recent query performance
      #   - :service_timings - Embedding/tag generation times
      #   - :memory_usage - System memory stats
      #
      def collect_all
        {
          connection_pool: connection_pool_stats,
          cache: cache_stats,
          circuit_breakers: circuit_breaker_stats,
          query_timings: query_timing_stats,
          service_timings: service_timing_stats,
          memory_usage: memory_stats,
          collected_at: Time.now
        }
      end

      # Get connection pool statistics with health status
      #
      # @return [Hash] Pool statistics including:
      #   - :size - Maximum pool size
      #   - :connections - Current total connections
      #   - :in_use - Connections currently checked out
      #   - :available - Connections available for checkout
      #   - :utilization - Usage percentage (0.0-1.0)
      #   - :status - Health status (:healthy, :warning, :critical, :exhausted)
      #   - :wait_timeout - Connection wait timeout (ms)
      #
      def connection_pool_stats
        return { status: :unavailable, message: "Database not connected" } unless connected?

        pool = HTM.db.pool

        # Sequel's TimedQueueConnectionPool API:
        # - max_size: maximum pool size
        # - size: number of connections currently in pool (pre-allocated up to max_size)
        # - num_waiting: threads waiting for connections
        #
        # Unlike ActiveRecord, Sequel pre-allocates connections. The key health indicator
        # is num_waiting - if threads are waiting, the pool is under stress.
        stats = pool_stats(pool.max_size, pool.size, pool.num_waiting)

        # Log warnings if pool is stressed
        log_pool_status(stats)

        stats
      rescue StandardError => e
        { status: :error, message: e.message }
      end

      # Get query cache statistics
      #
      # @return [Hash, nil] Cache stats or nil if unavailable
      #
      def cache_stats
        # Try to access LongTermMemory cache stats
        # Note: This requires access to an LTM instance
        {
          info: "Cache stats available via LongTermMemory#stats[:cache]"
        }
      end

      # Get circuit breaker states for every service guarded by one
      #
      # @return [Hash{Symbol => Hash}] :embedding_service, :tag_service, :proposition_service,
      #   :entity_service and :entity_disambiguator, each { state:, failure_count:, last_failure_time: }
      #
      def circuit_breaker_stats
        guarded_services.transform_values do |service|
          service.circuit_breaker.stats.slice(:state, :failure_count, :last_failure_time)
        end
      rescue StandardError => e
        { error: e.message }
      end

      # Services that call an LLM through a circuit breaker
      #
      # @return [Hash{Symbol => Class}] keyed by circuit breaker name
      #
      def guarded_services
        [HTM::EmbeddingService, HTM::TagService, HTM::PropositionService, HTM::EntityService, HTM::EntityDisambiguator]
          .to_h { [it.circuit_breaker_name.to_sym, it] }
      end

      # Record query timing for metrics
      #
      # @param duration_ms [Float] Query duration in milliseconds
      # @param query_type [Symbol] Type of query (:vector, :fulltext, :hybrid)
      #
      def record_query_timing(duration_ms, query_type: :unknown)
        @metrics_mutex.synchronize do
          @query_timings << {
            duration_ms: duration_ms,
            query_type: query_type,
            recorded_at: Time.now
          }

          # Keep only recent samples
          @query_timings.shift if @query_timings.size > @max_timing_samples
        end
      end

      # Record embedding generation timing
      #
      # @param duration_ms [Float] Generation duration in milliseconds
      #
      def record_embedding_timing(duration_ms)
        @metrics_mutex.synchronize do
          @embedding_timings << {
            duration_ms: duration_ms,
            recorded_at: Time.now
          }
          @embedding_timings.shift if @embedding_timings.size > @max_timing_samples
        end
      end

      # Record tag extraction timing
      #
      # @param duration_ms [Float] Extraction duration in milliseconds
      #
      def record_tag_timing(duration_ms)
        @metrics_mutex.synchronize do
          @tag_extraction_timings << {
            duration_ms: duration_ms,
            recorded_at: Time.now
          }
          @tag_extraction_timings.shift if @tag_extraction_timings.size > @max_timing_samples
        end
      end

      # Get query timing statistics
      #
      # @return [Hash] Timing statistics including avg, min, max, p95
      #
      def query_timing_stats
        calculate_timing_stats(@query_timings)
      end

      # Get service timing statistics (embedding and tag extraction)
      #
      # @return [Hash] Timing stats for embedding and tag services
      #
      def service_timing_stats
        {
          embedding: calculate_timing_stats(@embedding_timings),
          tag_extraction: calculate_timing_stats(@tag_extraction_timings)
        }
      end

      # Get memory usage statistics
      #
      # @return [Hash] Memory stats
      #
      def memory_stats
        {
          process_rss_mb: process_memory_mb,
          gc_stats: GC.stat.slice(:count, :heap_allocated_pages, :heap_live_slots)
        }
      rescue StandardError
        { available: false }
      end

      # Perform comprehensive health check
      #
      # @return [Hash] Health check results:
      #   - :healthy - Boolean overall health status
      #   - :checks - Individual check results
      #   - :issues - Array of identified issues
      #
      def health_check
        results = [database_health, pool_health, circuit_breaker_health]
        results << extension_health if connected?
        checks = results.map(&:first).reduce({}, :merge)
        issues = results.flat_map(&:last)
        { healthy: issues.empty?, checks:, issues:, checked_at: Time.now }
      end

      # Quick health check - returns boolean
      #
      # @return [Boolean] true if system is healthy
      #
      def healthy?
        health_check[:healthy]
      end

      # Clear all collected timing metrics
      #
      # @return [void]
      #
      def reset_metrics!
        @metrics_mutex.synchronize do
          @query_timings.clear
          @embedding_timings.clear
          @tag_extraction_timings.clear
        end
      end

      private

      # Each *_health check returns [checks, issues]: a Hash of check name =>
      # passed, and the Array of problems found

      def database_health
        connected = connected?
        [{ database: connected }, connected ? [] : ["Database not connected"]]
      end

      def pool_health
        status = connection_pool_stats[:status]
        issues = %i[critical exhausted].include?(status) ? ["Connection pool #{status}"] : []
        [{ connection_pool: %i[healthy warning].include?(status) }, issues]
      end

      def circuit_breaker_health
        results = circuit_breaker_stats.filter_map do |service, stats|
          circuit_result(service, stats) if stats.is_a?(Hash)
        end
        [results.to_h(&:first), results.filter_map(&:last)]
      end

      # One service's circuit check
      #
      # @param service [Symbol] circuit breaker name, e.g. :tag_service
      # @param stats [Hash] the breaker's stats
      # @return [Array] [[check name, passed], issue or nil]
      def circuit_result(service, stats)
        label = service.to_s.delete_suffix('_service')
        closed = stats[:state] != :open
        [[:"#{label}_circuit", closed], ("#{label.capitalize} service circuit breaker open" unless closed)]
      end

      def extension_health
        checks = {}
        issues = []
        EXTENSIONS.each do |key, extension|
          installed = checks[key] = extension_installed?(extension)
          issues << "#{key} extension not installed" unless installed
        end
        [checks, issues]
      rescue StandardError => e
        [checks.merge(extensions: false), issues + ["Failed to check extensions: #{e.message}"]]
      end

      # Check if Sequel database is connected
      def connected?
        db = HTM.db
        return false unless db

        db.test_connection
      rescue StandardError
        false
      end

      # Pool statistics for a Sequel TimedQueueConnectionPool
      #
      # Unlike ActiveRecord, Sequel pre-allocates connections, so size ==
      # max_size is normal. The key health indicator is the number of threads
      # waiting for a connection: if any wait, the pool is under stress.
      #
      # @param max_size [Integer] maximum pool size
      # @param current_size [Integer] connections currently in the pool
      # @param waiting [Integer] threads waiting for a connection
      # @return [Hash] see #connection_pool_stats
      def pool_stats(max_size, current_size, waiting)
        # Utilization based on waiting threads (pool stress indicator)
        utilization = waiting.positive? ? ((waiting.to_f / max_size) * 100).round(2) : 0.0

        {
          size: max_size,
          connections: current_size,
          in_use: 0,  # Sequel doesn't expose checked-out count; use waiting as stress indicator
          available: max_size,  # All connections are available when not waiting
          waiting:,
          utilization:,
          status: pool_status(max_size, waiting)
        }
      end

      # Healthy when no threads wait; critical when some do; exhausted when
      # more than half the pool size wait
      def pool_status(max_size, waiting)
        return :healthy unless waiting.positive?

        waiting > max_size / 2 ? :exhausted : :critical
      end

      # Check if a PostgreSQL extension is installed
      def extension_installed?(name)
        result = HTM.db.fetch(
          "SELECT COUNT(*) AS cnt FROM pg_extension WHERE extname = ?", name
        ).first
        result[:cnt].to_i.positive?
      end

      # Calculate timing statistics from samples
      def calculate_timing_stats(timings)
        @metrics_mutex.synchronize do
          return { sample_count: 0 } if timings.empty?

          durations = timings.map { |timing| timing[:duration_ms] }.sort
          count = durations.size

          {
            sample_count: count,
            avg_ms: (durations.sum / count).round(2),
            min_ms: durations.first.round(2),
            max_ms: durations.last.round(2),
            p50_ms: percentile(durations, 50).round(2),
            p95_ms: percentile(durations, 95).round(2),
            p99_ms: percentile(durations, 99).round(2)
          }
        end
      end

      # Calculate percentile from sorted array
      def percentile(sorted_array, percentile)
        return 0 if sorted_array.empty?

        rank = (percentile / 100.0 * (sorted_array.size - 1))
        lower = rank.floor
        upper = rank.ceil
        lower_value = sorted_array[lower]

        return lower_value if lower == upper

        (lower_value * (upper - rank)) + (sorted_array[upper] * (rank - lower))
      end

      # Get process memory in MB
      def process_memory_mb
        if RUBY_PLATFORM.include?('darwin')
          # macOS: Use ps command
          `ps -o rss= -p #{Process.pid}`.strip.to_i / 1024.0
        elsif File.exist?('/proc/self/status')
          # Linux: Read from proc
          File.read('/proc/self/status').match(/VmRSS:\s+(\d+)/)[1].to_i / 1024.0
        end
      rescue StandardError
        nil
      end

      # Log pool status based on health
      def log_pool_status(stats)
        level, label = POOL_LOG_LEVELS[stats[:status]]
        return unless level

        in_use, size, utilization = stats.values_at(:in_use, :size, :utilization)
        HTM.logger.public_send(level, "Connection pool #{label}: #{in_use}/#{size} connections in use (#{utilization}%)")
      end
    end
  end
end
