# frozen_string_literal: true

class HTM
  # How each memory is known: its epistemic status, its confidence and the
  # evidence it rests on.
  #
  # Statuses, strongest first:
  # - asserted:   stated directly by the user or an authoritative source
  # - extracted:  copied out of a source with no new claim (propositions, file chunks)
  # - inferred:   concluded from other nodes (digests, rewritten merges)
  # - hypothesis: recorded explicitly as unconfirmed
  #
  # A node's evidence is the nodes it has derived_from links to. Asserted
  # and extracted nodes are direct evidence; inferred and hypothesis nodes,
  # and any node whose event time was inferred from its text, are indirect.
  #
  # @example
  #   HTM::Epistemics.labels([12, 88])
  #   # => { 12 => "[stated 2026-11-21]", 88 => "[inferred from #12, 2026-11-22, confidence 0.60]" }
  #
  module Epistemics
    STATUSES = %w[asserted extracted inferred hypothesis].freeze
    DIRECT   = %w[asserted extracted].freeze
    # Direct statuses are equally strong; a newer extracted fact may retire an older asserted one
    STRENGTH = { 'asserted' => 0, 'extracted' => 0, 'inferred' => 1, 'hypothesis' => 2 }.freeze
    WORDS    = { 'asserted' => 'stated', 'extracted' => 'extracted', 'inferred' => 'inferred',
                 'hypothesis' => 'hypothesis' }.freeze

    module_function

    # @param value [String, Symbol] a status
    # @param name [String] the option name for the error message
    # @return [String]
    # @raise [ValidationError] for an unknown status
    def status!(value, name = 'status')
      text = value.to_s.strip.downcase
      return text if STATUSES.include?(text)

      raise HTM::ValidationError, "#{name} must be one of: #{STATUSES.join(', ')} (got #{value.inspect})"
    end

    # @param value [nil, String, Symbol, Array] statuses to keep
    # @return [Array<String>, nil] nil when there is no filter
    # @raise [ValidationError] for an unknown status
    def statuses!(value)
      list = Array(value).flat_map { it.to_s.split(',') }.map(&:strip).reject(&:empty?)
      list.empty? ? nil : list.map { status!(it) }.uniq
    end

    # @param value [nil, Numeric, String] a confidence from 0.0 to 1.0
    # @param name [String] the option name for the error message
    # @return [Float, nil]
    # @raise [ValidationError] unless nil or a number from 0 to 1
    def confidence!(value, name = 'confidence')
      return nil if value.nil? || value.to_s.strip.empty?

      number = Float(value, exception: false)
      return number if number && number.between?(0.0, 1.0)

      raise HTM::ValidationError, "#{name} must be a number from 0 to 1 (got #{value.inspect})"
    end

    # @return [Boolean] true when status +a+ is weaker than +b+ (inferred is weaker than asserted)
    def weaker?(a, b) = STRENGTH.fetch(a.to_s) > STRENGTH.fetch(b.to_s)

    # @param node [#epistemic_status, #time_source]
    # @return [Boolean] true when the node is direct evidence: asserted or
    #   extracted, with an event time that was not guessed from its text
    def direct?(node) = DIRECT.include?(node.epistemic_status) && node.time_source != 'inferred'

    # The nodes each of +ids+ rests on (derived_from links), lowest id first
    #
    # @param ids [Array<Integer>]
    # @return [Hash{Integer => Array<Integer>}]
    def evidence(ids) = linked(ids, :derived_from)

    # The nodes each of +ids+ conflicts with (contradicts links, either way)
    #
    # @param ids [Array<Integer>]
    # @return [Hash{Integer => Array<Integer>}]
    def conflicts(ids)
      ids = Array(ids).map(&:to_i)
      return {} if ids.empty?

      found = Hash.new { |hash, key| hash[key] = [] }
      HTM::Models::NodeLink.of_kind(:contradicts).touching(ids).select_map(%i[from_node_id to_node_id]).each do |from, to|
        found[from] << to if ids.include?(from)
        found[to] << from if ids.include?(to)
      end
      found.transform_values { it.uniq.sort }
    end

    # Links +node_id+ derived_from each evidence id
    #
    # @param node_id [Integer]
    # @param evidence_ids [Array<Integer>]
    # @param process [String, Symbol] what made the links (NodeLink::PROCESSES)
    # @param robot_id [Integer, nil]
    # @return [void]
    def record_evidence(node_id, evidence_ids, process:, robot_id: nil)
      (Array(evidence_ids).map(&:to_i).uniq - [node_id.to_i]).each do |evidence_id|
        HTM::Models::NodeLink.link(from: node_id, to: evidence_id, kind: :derived_from, process:, robot_id:)
      end
    end

    # Recall rows with each node's epistemic_status, confidence, evidence
    # and conflicts added
    #
    # @param rows [Array<Hash>] rows with an 'id' (string keys)
    # @return [Array<Hash>]
    def annotate(rows)
      ids = rows.map { it['id'].to_i }
      return rows if ids.empty?

      known = HTM::Models::Node.with_deleted.where(Sequel[:nodes][:id] => ids)
                               .select_map([Sequel[:nodes][:id], :epistemic_status, :confidence])
                               .to_h { |id, status, confidence| [id, [status, confidence]] }
      evidence  = evidence(ids)
      conflicts = conflicts(ids)
      rows.map do |row|
        id = row['id'].to_i
        status, confidence = known[id]
        row.merge('epistemic_status' => status, 'confidence' => confidence,
                  'evidence' => evidence.fetch(id, []), 'conflicts' => conflicts.fetch(id, []))
      end
    end

    # Context labels for +ids+, e.g. "[stated 2026-11-21]" or
    # "[inferred from #88, 2026-11-22, confidence 0.60]". A date read from
    # the content is marked with a tilde ("~2026-11-22").
    #
    # @param ids [Array<Integer>]
    # @return [Hash{Integer => String}]
    def labels(ids)
      ids = Array(ids).map(&:to_i)
      return {} if ids.empty?

      nodes    = HTM::Models::Node.with_deleted.where(Sequel[:nodes][:id] => ids).all
      evidence = evidence(ids)
      files    = HTM::Models::FileSource.where(id: nodes.filter_map(&:source_id)).select_map(%i[id file_path]).to_h
      nodes.to_h { [it.id, label(it, evidence.fetch(it.id, []), files[it.source_id])] }
    end

    # @param node [HTM::Models::Node]
    # @param evidence_ids [Array<Integer>]
    # @param file_path [String, nil] the file a chunk came from
    # @return [String]
    def label(node, evidence_ids = [], file_path = nil)
      source = if evidence_ids.any? then "from #{evidence_ids.map { "##{it}" }.join(', ')}"
               elsif file_path then "from #{File.basename(file_path)}"
               end
      head = [WORDS.fetch(node.epistemic_status), source].compact.join(' ')
      date = node.occurred_at&.strftime('%Y-%m-%d')
      date = "~#{date}" if date && node.time_source == 'inferred'
      text = [head, date].compact.join(source ? ', ' : ' ')
      text += format(', confidence %.2f', node.confidence) if node.confidence
      "[#{text}]"
    end

    # Upgrades a node to asserted on the strength of +evidence+, recording
    # a confirms link from each evidence node that keeps the prior status
    #
    # @param node_id [Integer] the node to confirm
    # @param evidence [Array<Integer>] nodes that confirm it (at least one)
    # @param reason [String, nil]
    # @param confidence [Float, nil] the node's new confidence (unchanged when nil)
    # @param robot_id [Integer, nil]
    # @return [Hash] { node_id:, epistemic_status:, prior_status:, confidence:, evidence: }
    # @raise [ValidationError] without evidence, or for unknown evidence
    # @raise [NotFoundError] when the node is not active
    def confirm(node_id, evidence:, reason: nil, confidence: nil, robot_id: nil)
      node = HTM::Models::Node.first(id: node_id.to_i) or raise HTM::NotFoundError, "No active node #{node_id}"
      evidence_ids = confirmation_evidence!(node.id, evidence)
      prior = node.epistemic_status

      HTM.db.transaction do
        evidence_ids.each do |evidence_id|
          HTM::Models::NodeLink.link(from: evidence_id, to: node.id, kind: :confirms, reason:, prior_status: prior,
                                     process: :caller, robot_id:)
        end
        changes = { epistemic_status: 'asserted' }
        changes[:confidence] = confidence unless confidence.nil?
        HTM.db[:nodes].where(id: node.id).update(changes)
      end
      { node_id: node.id, epistemic_status: 'asserted', prior_status: prior,
        confidence: confidence.nil? ? node.confidence : confidence, evidence: evidence_ids }
    end

    # What memory can establish about when something was first mentioned.
    #
    # Direct evidence is asserted or extracted with a known event time;
    # everything else is indirect. The first mention is established only
    # when no indirect evidence points earlier than the earliest direct one.
    #
    # @param nodes [Array<HTM::Models::Node>] the matches to judge
    # @return [Hash] { established:, earliest_direct:, earlier_indirect:, earliest_known:, matches: }
    #   where earliest_direct is an entry (or nil), earlier_indirect a list of
    #   entries, earliest_known the earliest event time among all matches
    def first_mention(nodes)
      evidence = evidence(nodes.map(&:id))
      direct, indirect = nodes.sort_by { [it.occurred_at, it.id] }.partition { direct?(it) }
      first = direct.first
      earlier = first ? indirect.select { it.occurred_at < first.occurred_at } : indirect
      {
        established: !first.nil? && earlier.empty?,
        earliest_direct: first && mention_entry(first, evidence),
        earlier_indirect: earlier.map { mention_entry(it, evidence) },
        earliest_known: nodes.map(&:occurred_at).min,
        matches: nodes.size
      }
    end

    # @return [Hash] a node as a first-mention entry
    def mention_entry(node, evidence)
      { node_id: node.id, content: node.content, epistemic_status: node.epistemic_status, confidence: node.confidence,
        at: node.occurred_at, time_source: node.time_source, evidence: evidence.fetch(node.id, []) }
    end

    # @return [Hash{Integer => Array<Integer>}] targets of +kind+ links from each of +ids+
    def linked(ids, kind)
      ids = Array(ids).map(&:to_i)
      return {} if ids.empty?

      HTM::Models::NodeLink.of_kind(kind).where(from_node_id: ids).order(:to_node_id)
                           .select_map(%i[from_node_id to_node_id])
                           .group_by(&:first).transform_values { it.map(&:last) }
    end

    # @return [Array<Integer>] evidence ids, each a known node other than +node_id+
    # @raise [ValidationError]
    def confirmation_evidence!(node_id, evidence)
      ids = HTM::InputValidator.node_ids!(evidence, 'evidence')
      raise HTM::ValidationError, 'confirm needs at least one evidence node id' if ids.empty?
      raise HTM::ValidationError, 'a node cannot be its own evidence' if ids.include?(node_id)

      missing = ids - HTM::Models::Node.with_deleted.where(Sequel[:nodes][:id] => ids).select_map(Sequel[:nodes][:id])
      raise HTM::ValidationError, "evidence: no node #{missing.join(', ')}" if missing.any?

      ids
    end
  end
end
