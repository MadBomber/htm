# frozen_string_literal: true

class HTM
  # The audit behind HTM#hygiene_audit and HTM#hygiene_clean: scores the
  # nodes already in memory with HTM::WriteGate and lists the ones it would
  # have kept out. Read-only: nothing here changes a node.
  #
  # A candidate is a plain Hash:
  #
  #   { node_id:, score:, reasons:, secrets:, action:, preview: }
  #
  # action is :remove for noise and :review for a node that holds a secret.
  # A node with a secret is for a person: removing it would hide the fact
  # that a credential needs rotating. Its preview is nil, so the secret is
  # never repeated in a report; reasons and secrets hold labels only.
  #
  # A file chunk is assessed for secrets only, as it was when it was
  # loaded: a document may legitimately hold a stack trace.
  #
  # @example
  #   report = HTM::Hygiene.audit(limit: 100)
  #   report[:candidates].first  # => { node_id: 42, score: 0.96, reasons: ["looks like a stack trace"], ... }
  #
  module Hygiene
    # Nodes read per query
    BATCH_SIZE = 500

    # Characters of content shown for a noise candidate
    PREVIEW_LENGTH = 80

    # The columns an assessment needs; embeddings are never loaded
    COLUMNS = %i[id content metadata source_id].freeze

    module_function

    # Score active nodes and list the ones the write gate objects to
    #
    # @param threshold [Float] noise score a candidate needs (default: write_gate.noise_threshold)
    # @param limit [Integer, nil] stop after this many candidates
    # @param after_id [Integer] start after this node id (to continue an audit that hit its limit)
    # @param batch_size [Integer] nodes read per query
    # @param stamped_only [Boolean] list only the nodes warn mode stamped, from the
    #   stamp, without scoring anything again
    # @return [Hash] { scanned:, last_id:, candidates: } where last_id is the last node
    #   examined (pass it as after_id to continue)
    #
    def audit(threshold: HTM.config.write_gate_noise_threshold, limit: nil, after_id: 0, batch_size: BATCH_SIZE,
              stamped_only: false)
      found = stamped_only ? ->(row) { from_stamp(row) } : ->(row) { candidate(row, threshold:) }
      collect(each_row(nodes(stamped_only:), batch_size:, after_id:), found, limit)
    end

    # Sort the nodes a caller wants cleaned by what may happen to each,
    # scoring every one again: the list is not trusted to be current
    #
    # @param node_ids [Array<Integer>]
    # @param threshold [Float] noise score a node needs to be removed
    # @return [Hash] { remove: [candidate], secrets: [candidate], skipped: [{ node_id:, reason: }] }
    #
    def plan(node_ids, threshold: HTM.config.write_gate_noise_threshold)
      ids = node_ids.uniq
      rows = ids.each_slice(BATCH_SIZE).flat_map { nodes.where(id: it).all }.to_h { [it[:id], it] }
      sorted = { remove: [], secrets: [], skipped: [] }
      ids.each { |id| sort(sorted, id, rows[id], threshold) }
      sorted
    end

    # @param candidates [Array<Integer, Hash, #node_id>] node ids, or audit candidates (Symbol or String keys)
    # @return [Array<Integer>] the node ids
    # @raise [HTM::ValidationError] for an entry with no positive Integer id
    def node_ids(candidates)
      Array(candidates).map do |entry|
        id = entry.is_a?(Hash) ? entry[:node_id] || entry['node_id'] : entry
        id = id.to_i if id.is_a?(String) && id.match?(/\A\d+\z/)
        raise HTM::ValidationError, 'hygiene_clean needs node ids or audit candidates' unless id.is_a?(Integer) && id.positive?

        id
      end
    end

    # @param stamped_only [Boolean] only the nodes that carry a write gate stamp
    # @return [Sequel::Dataset] active nodes, the columns an assessment needs
    def nodes(stamped_only: false)
      dataset = HTM.db[:nodes].where(deleted_at: nil).where(HTM::Namespace.condition(:nodes)).select(*COLUMNS)
      stamped_only ? dataset.where(Sequel.lit('jsonb_exists(metadata, ?)', HTM::WriteGate::STAMP_KEY)) : dataset
    end

    # Walk a dataset in id order, one batch per query (keyset pagination),
    # so the table is never held in memory
    #
    # @param dataset [Sequel::Dataset] with an id column
    # @param batch_size [Integer]
    # @param after_id [Integer]
    # @return [Enumerator<Hash>] the rows
    def each_row(dataset, batch_size: BATCH_SIZE, after_id: 0)
      Enumerator.new do |rows|
        loop do
          batch = dataset.where { id > after_id }.order(:id).limit(batch_size).all
          batch.each { rows << it }
          break if batch.size < batch_size

          after_id = batch.last[:id]
        end
      end
    end

    # @param rows [Enumerable<Hash>]
    # @param found [#call] row => candidate or nil
    # @param limit [Integer, nil] candidates at most
    # @return [Hash] { scanned:, last_id:, candidates: }
    def collect(rows, found, limit)
      candidates = []
      report = { scanned: 0, last_id: nil, candidates: }
      rows.each do |row|
        report[:scanned] += 1
        report[:last_id] = row[:id]
        entry = found.call(row)
        candidates << entry if entry
        break if limit && candidates.size >= limit
      end
      report
    end

    # @param row [Hash] :id, :content, :source_id
    # @param threshold [Float]
    # @return [Hash, nil] the node's candidate, or nil when the gate has no objection to it
    def candidate(row, threshold:)
      assessment = assess(row)
      return unless assessment.flagged?(threshold)

      entry(row, **assessment.to_h.slice(:score, :reasons, :secrets))
    end

    # @param row [Hash] :content, :source_id
    # @return [HTM::WriteGate::Assessment] secrets only for a file chunk
    def assess(row) = HTM::WriteGate.assess(row[:content], scope: row[:source_id] ? :secrets : :all)

    # @param row [Hash] :id, :content, :metadata
    # @return [Hash, nil] the candidate warn mode stamped on the node, or nil without a stamp
    def from_stamp(row)
      stamp = row[:metadata].to_h[HTM::WriteGate::STAMP_KEY] or return

      entry(row, score: stamp['score'].to_f, reasons: Array(stamp['reasons']), secrets: Array(stamp['secrets']))
    end

    # @param row [Hash] :id, :content
    # @return [Hash] a candidate; a node with a secret gets action :review and no preview
    def entry(row, score:, reasons:, secrets:)
      secret = secrets.any?
      { node_id: row[:id], score:, reasons:, secrets:, action: secret ? :review : :remove,
        preview: secret ? nil : preview(row[:content]) }
    end

    # @param content [String]
    # @return [String] its first PREVIEW_LENGTH characters on one line
    def preview(content)
      line = content.to_s.gsub(/\s+/, ' ').strip
      line.length > PREVIEW_LENGTH ? "#{line[0, PREVIEW_LENGTH]}..." : line
    end

    # Put node +id+ where it belongs in +sorted+ (see #plan)
    #
    # @param sorted [Hash] { remove:, secrets:, skipped: } (added to)
    # @param id [Integer]
    # @param row [Hash, nil] the active node, when there is one
    # @param threshold [Float]
    # @return [void]
    def sort(sorted, id, row, threshold)
      skipped = sorted[:skipped]
      return skipped << { node_id: id, reason: 'not an active node' } unless row

      found = candidate(row, threshold:)
      return skipped << { node_id: id, reason: 'does not score as noise' } unless found

      sorted[found[:secrets].any? ? :secrets : :remove] << found
    end
  end
end
