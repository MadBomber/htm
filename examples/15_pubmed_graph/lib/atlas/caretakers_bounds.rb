# frozen_string_literal: true

module Atlas
  module Caretakers
    # What a decision may touch: the things of its case and nothing else.
    # HTM checks that for entities and profiles, but takes any memory and any
    # tag a robot names. Checked when the robot decides, so that it hears it
    # and can choose again, and once more before the decision is applied.
    module Bounds
      module_function

      # @param slug [String] the team
      # @param kase [Hash] as Team#pending returned it
      # @param action [Symbol]
      # @param arguments [Hash] what the robot called the tool with
      # @return [nil]
      # @raise [ArgumentError] when it goes beyond the case, or would hide an article's propositions
      def check!(slug, kase, action, arguments)
        case action
        when :merge_tags then within!('tag', kase.values_at(:a, :b), arguments.values_at(:from, :into))
        when :merge_nodes, :supersede_node, :record_conflict, :archive_nodes
          named, retired = nodes_of(action, arguments)
          within!('memory', nodes(slug, kase), named)
          keep_sources!(retired)
        end
      end

      # @return [Array<Integer>] the memories a case is about
      def nodes(slug, kase)
        case slug
        when 'consolidator'           then kase.values_at(:node_id, :other_id).compact
        when 'contradiction_detector' then [kase[:node_id], *kase[:others]]
        when 'archivist'              then kase[:node_ids]
        when 'profile_keeper'         then [kase[:node_id]]
        else []
        end
      end

      # Memories that propositions were taken from. The Atlas shows a
      # proposition under its article, so with the article it would be gone too.
      #
      # @param ids [Array<Integer>]
      # @return [Set<Integer>]
      def sources(ids)
        return Set.new if ids.empty?

        HTM.db[:node_links].join(:nodes, id: :from_node_id)
           .where(kind: 'derived_from', to_node_id: ids, Sequel[:nodes][:deleted_at] => nil, Sequel[:nodes][:epistemic_status] => 'extracted')
           .distinct.select_map(:to_node_id).to_set
      end

      # The things of a case as the database has them now, to tell whether they
      # changed. Dataset would not do: it was read when the app was started.
      #
      # @return [Array]
      def stored(slug, kase)
        case slug
        when 'tag_curator'    then HTM::Models::Tag.where(name: kase.values_at(:a, :b)).order(:id).select_map(%i[id name vocabulary_term_id])
        when 'entity_curator' then HTM::Models::Entity.with_ids(kase.values_at(:a, :b)).order(:id).select_map(%i[id name entity_type merged_into_id updated_at])
        when 'profile_keeper' then stored_nodes(nodes(slug, kase)) + HTM::Profile.of(HTM::EntityLookup.find!(kase[:entity_id])).entries.map { [it.id, it.content] }
        else stored_nodes(nodes(slug, kase))
        end
      end

      def stored_nodes(ids)
        HTM::Models::Node.where(id: ids).order(:id).select_map(%i[id content content_hash updated_at epistemic_status])
      end

      # @return [Array(Array<Integer>, Array<Integer>)] the memories a decision names, and those of them it retires
      def nodes_of(action, arguments)
        retired = case action
                  when :merge_nodes    then HTM::Robots::Tools.ids(arguments[:drop_ids])
                  when :supersede_node then [arguments[:stale_id].to_i]
                  when :archive_nodes  then HTM::Robots::Tools.ids(arguments[:node_ids])
                  else []
                  end
        others = { merge_nodes: :keep_id, supersede_node: :current_id }[action]
        others = action == :record_conflict ? HTM::Robots::Tools.ids(arguments[:node_ids]) : [arguments[others]&.to_i].compact
        [others + retired, retired]
      end

      def within!(kind, own, named)
        strangers = named - own
        return if strangers.empty?

        raise ArgumentError, "#{kind} #{strangers.join(', ')} is not part of this case; act only on #{own.join(' and ')}"
      end

      def keep_sources!(retired)
        found = sources(retired)
        return if found.empty?

        raise ArgumentError, "memory #{found.to_a.join(', ')} is the source of other memories and must stay; keep it, or pass"
      end
    end
  end
end
