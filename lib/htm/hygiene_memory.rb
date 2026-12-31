# frozen_string_literal: true

class HTM
  # HTM's hygiene API: finds the noise and the secrets already in memory
  # and removes the noise. Mixed into HTM; relies on the host's #forget.
  #
  # The write gate (HTM::WriteGate, write_gate.mode) keeps such content out
  # as it arrives. This is for what was stored before the gate was on, or
  # stored in warn mode.
  module HygieneMemory
    # List the active nodes the write gate objects to. Read-only.
    #
    # @param options [Hash] threshold:, limit:, after_id:, batch_size:, stamped_only:
    #   (see HTM::Hygiene.audit)
    # @return [Hash] { scanned:, last_id:, candidates: } where a candidate is
    #   { node_id:, score:, reasons:, secrets:, action:, preview: }; action is :remove
    #   for noise and :review for a node that holds a secret
    #
    # @example
    #   report = htm.hygiene_audit
    #   report[:candidates].count { it[:action] == :review }  # nodes with a credential to rotate
    #
    # @example Only what warn mode flagged, without scoring anything again
    #   htm.hygiene_audit(stamped_only: true)
    #
    def hygiene_audit(**) = HTM::Hygiene.audit(**)

    # Soft-delete the noise among +candidates+. A dry run unless confirmed.
    #
    # Every node is scored again first. A node that holds a secret is never
    # removed: it is returned under :secrets for a person, because removing
    # it would hide the fact that a credential needs rotating. A node that
    # is not active, or no longer scores as noise, is skipped. Removal is
    # HTM#forget's soft delete, so HTM#restore undoes it.
    #
    # @param candidates [Array<Integer, Hash>] node ids, or the candidates of #hygiene_audit
    # @param confirm [Symbol, nil] :confirmed to remove; anything else is a dry run
    # @param threshold [Float] noise score a node needs to be removed
    #   (default: write_gate.noise_threshold)
    # @return [Hash] { dry_run:, remove: [candidate], removed: [node_id], secrets: [candidate],
    #   skipped: [{ node_id:, reason: }] }; removed is empty on a dry run
    # @raise [ValidationError] for an entry that is not a node id or a candidate
    #
    # @example
    #   plan = htm.hygiene_clean(report[:candidates])            # dry run
    #   htm.hygiene_clean(report[:candidates], confirm: :confirmed)
    #
    def hygiene_clean(candidates, confirm: nil, threshold: HTM.config.write_gate_noise_threshold)
      plan = HTM::Hygiene.plan(HTM::Hygiene.node_ids(candidates), threshold:)
      confirmed = HTM::Confirmation.new(confirm).confirmed?
      noise, secrets = plan.values_at(:remove, :secrets)
      removed = confirmed ? noise.map { it[:node_id] }.each { forget(it) } : []
      HTM.logger.info "Hygiene: removed #{removed.size} noise nodes; #{secrets.size} with a secret left for review" if confirmed
      { dry_run: !confirmed, **plan, removed: }
    end
  end
end
