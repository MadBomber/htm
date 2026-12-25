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

    # @return [Boolean] true when +status+ is weaker than +other+ (inferred is weaker than asserted)
    def weaker?(status, other) = STRENGTH.fetch(status.to_s) > STRENGTH.fetch(other.to_s)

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

    # Recall rows with each node's namespace, epistemic_status, confidence,
    # evidence and conflicts added
    #
    # @param rows [Array<Hash>] rows with an 'id' (string keys)
    # @return [Array<Hash>]
    def annotate(rows)
      ids = rows.map { it['id'].to_i }
      return rows if ids.empty?

      known     = known_as(ids)
      evidence  = evidence(ids)
      conflicts = conflicts(ids)
      rows.zip(ids).map do |row, id|
        status, confidence, namespace = known[id]
        row.merge('namespace' => namespace, 'epistemic_status' => status, 'confidence' => confidence,
                  'evidence' => evidence.fetch(id, []), 'conflicts' => conflicts.fetch(id, []))
      end
    end

    # @return [Hash{Integer => Array}] [epistemic_status, confidence, namespace] of each of +ids+
    def known_as(ids)
      HTM::Models::Node.with_deleted.with_ids(ids)
                       .select_map([HTM::Models::Node::ID, :epistemic_status, :confidence, :namespace])
                       .to_h { |id, *known| [id, known] }
    end

    # The node columns a label is made from, besides the id
    LABEL_COLUMNS = %i[epistemic_status confidence occurred_at time_source source_id].freeze

    # Context labels for +ids+, e.g. "[stated 2026-11-21]" or
    # "[inferred from #88, 2026-11-22, confidence 0.60]". A date read from
    # the content is marked with a tilde ("~2026-11-22").
    #
    # @param ids [Array<Integer>]
    # @return [Hash{Integer => String}]
    def labels(ids)
      ids = Array(ids).map(&:to_i)
      return {} if ids.empty?

      nodes    = HTM::Models::Node.with_deleted.with_ids(ids).select(HTM::Models::Node::ID, *LABEL_COLUMNS).all
      evidence = evidence(ids)
      files    = HTM::Models::FileSource.where(id: nodes.filter_map(&:source_id)).select_map(%i[id file_path]).to_h
      nodes.to_h do |node|
        id = node.id
        [id, label(node, evidence.fetch(id, []), files[node.source_id])]
      end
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
      text = [head, label_date(node)].compact.join(source ? ', ' : ' ')
      confidence = node.confidence
      text += format(', confidence %.2f', confidence) if confidence
      "[#{text}]"
    end

    # A node's event date, with a tilde when it was read from the content
    def label_date(node)
      date = node.occurred_at&.strftime('%Y-%m-%d')
      date && node.time_source == 'inferred' ? "~#{date}" : date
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
      id = node.id
      evidence_ids = confirmation_evidence!(id, evidence)
      prior = node.epistemic_status
      confidence = node.confidence if confidence.nil?

      HTM.db.transaction do
        evidence_ids.each do |evidence_id|
          HTM::Models::NodeLink.link(from: evidence_id, to: id, kind: :confirms, reason:, prior_status: prior,
                                     process: :caller, robot_id:)
        end
        node.this.update(epistemic_status: 'asserted', confidence:)
      end
      { node_id: id, epistemic_status: 'asserted', prior_status: prior, confidence:, evidence: evidence_ids }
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
      earlier = earlier_than(indirect, first&.occurred_at)
      {
        established: !first.nil? && earlier.empty?,
        earliest_direct: first && mention_entry(first, evidence),
        earlier_indirect: earlier.map { mention_entry(it, evidence) },
        earliest_known: nodes.map(&:occurred_at).min,
        matches: nodes.size
      }
    end

    # @return [Array] the +nodes+ that happened before +time+ (all of them when time is nil)
    def earlier_than(nodes, time) = time ? nodes.select { it.occurred_at < time } : nodes

    # @return [Hash] a node as a first-mention entry
    def mention_entry(node, evidence)
      id = node.id
      { node_id: id, content: node.content, epistemic_status: node.epistemic_status, confidence: node.confidence,
        at: node.occurred_at, time_source: node.time_source, evidence: evidence.fetch(id, []) }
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

      HTM::InputValidator.known_nodes!(ids, HTM::Models::Node.with_deleted, 'evidence: no node')
    end
  end
end
