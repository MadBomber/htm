# frozen_string_literal: true

module Atlas
  module Caretakers
    # A team's cases as the page shows them: the things side by side, with
    # what a person needs to decide.
    #
    # A side: { kind:, id:, name:, text:, facts: [String], role: }. text is
    # what the page compares word for word. A case one of whose things is
    # gone meanwhile has fewer sides than it should and is left out.
    class Cases
      # @param dataset [Dataset] to say which article a proposition is from
      def initialize(dataset) = @dataset = dataset

      # @param slug [String]
      # @param pairs [Array<Array(String, Hash)>] key and case
      # @return [Array<Hash>] key:, why:, alike: (0 to 1, or nil), sides:, sure: (HTM would act without a robot)
      def show(slug, pairs)
        cases = pairs.map(&:last)
        sides = send(:"#{READERS.fetch(slug)}_sides", cases)
        pairs.zip(sides).filter_map do |(key, kase), found|
          { key:, why: self.class.why(slug, kase), alike: self.class.alike(slug, kase), sides: found, sure: sure?(slug, kase) } if found.size > 1 || slug == 'profile_keeper'
        end
      end

      # In a few words, why these are together
      def self.why(slug, kase)
        case slug
        when 'tag_curator'  then spelled(kase)
        when 'consolidator' then "#{percent(1 - kase[:distance].to_f)} alike in meaning"
        when 'contradiction_detector'
          others = kase[:others].size
          others == 1 ? 'Close in meaning, but not the same statement' : "#{others} memories close in meaning, but not the same statement"
        when 'archivist' then "#{kase[:node_ids].size} memories nobody asked for, all tagged #{kase[:tag]}"
        when 'entity_curator'
          return 'One identifier' if kase[:same_identifier]

          kase[:contained] ? 'One name is part of the other' : spelled(kase)
        else 'A new memory about someone who has a profile'
        end
      end

      # How alike the two are, for the drawing; nil when HTM does not say
      #
      # @return [Float, nil]
      def self.alike(slug, kase)
        return kase[:similarity]&.to_f if %w[tag_curator entity_curator].include?(slug)

        (1 - kase[:distance].to_f if slug == 'consolidator')
      end

      # HTM compares groups of three letters, so two different names can score 100%
      def self.spelled(kase) = kase[:similarity].to_f > 0.99 ? 'Spelled almost the same' : "Spelled #{percent(kase[:similarity])} alike"

      def self.percent(share) = "#{(share.to_f * 100).clamp(0, 100).floor}%"

      # Who reads the sides of each team's cases, #tag_sides and so on
      READERS = { 'tag_curator' => :tag, 'consolidator' => :pair, 'contradiction_detector' => :group, 'archivist' => :archive,
                  'entity_curator' => :entity, 'profile_keeper' => :profile }.freeze

      private

      # The entity curator's obvious pairs
      def sure?(slug, kase)
        slug == 'entity_curator' && !HTM::Robots::Teams::EntityCurator.obvious_rule(kase).nil?
      end

      def tag_sides(cases)
        names = cases.flat_map { it.values_at(:a, :b) }.uniq
        rows  = HTM::Models::Tag.where(name: names).all.to_h { [it.name, it] }
        uses  = HTM.db[:node_tags].where(tag_id: rows.values.map(&:id), deleted_at: nil).group_and_count(:tag_id).to_hash(:tag_id, :count)
        cases.map { |kase| kase.values_at(:a, :b).filter_map { |name| rows[name]&.then { tag_side(it, uses.fetch(it.id, 0)) } } }
      end

      def tag_side(tag, uses)
        found = @dataset.tag(tag.id)&.article_ids.to_a
        { kind: 'tag', id: tag.id, name: tag.name, text: tag.name, article_ids: found,
          facts: ["On #{plural(uses, 'memory', 'memories')} of #{plural(found.size, 'article')}", ('MeSH term' if tag.vocabulary_term_id)].compact,
          examples: found.first(2).filter_map { @dataset.article(it)&.title } }
      end

      def pair_sides(cases)    = node_sides(cases) { it.values_at(:node_id, :other_id) }
      def group_sides(cases)   = node_sides(cases) { [it[:node_id], *it[:others]] }
      def archive_sides(cases) = node_sides(cases) { it[:node_ids] }

      # A profile's entries are the other side
      def profile_sides(cases)
        node_sides(cases) { [it[:node_id]] }.zip(cases).map do |sides, kase|
          profile = HTM::Profile.of(HTM::EntityLookup.find!(kase[:entity_id]))
          sides + [{ kind: 'entity', id: kase[:entity_id], name: profile.entity.name, text: profile.entries.map(&:content).join("\n"),
                     facts: [plural(profile.count, 'entry', 'entries')] }]
        end
      end

      def node_sides(cases)
        ids   = cases.flat_map { yield it }.uniq
        rows  = HTM::Models::Node.where(id: ids).select(:id, :content, :epistemic_status, :occurred_at, :access_count).all.to_h { [it.id, it] }
        cases.map { |kase| (yield kase).filter_map { |id| rows[id]&.then { node_side(it) } } }
      end

      def node_side(node)
        article = @dataset.article_of(node.id)
        whole   = article&.id == node.id
        { kind: whole ? 'article' : 'proposition', id: node.id, name: article ? [article.title, article.year].compact.join(', ') : 'Memory',
          article_ids: [article&.id].compact, text: whole ? "#{article.title}\n\n#{node.content.delete_prefix(article.title).strip}" : node.content,
          facts: [HTM::Epistemics::WORDS.fetch(node.epistemic_status).capitalize, node.occurred_at&.strftime('%b %Y'),
                  ("recalled #{plural(node.access_count, 'time')}" if node.access_count.positive?)].compact }
      end

      def entity_sides(cases)
        ids  = cases.flat_map { it.values_at(:a, :b) }.uniq
        rows = HTM::Models::Entity.canonical.with_ids(ids).all.to_h { [it.id, it] }
        cases.map { |kase| kase.values_at(:a, :b).filter_map { |id| rows[id]&.then { entity_side(it) } } }
      end

      def entity_side(entity)
        known = @dataset.entity(entity.id)
        also  = known&.aliases.to_a - [entity.name]
        { kind: 'entity', id: entity.id, name: entity.name, type: entity.entity_type, text: entity.name, also:, article_ids: known&.article_ids.to_a,
          facts: [entity.entity_type.tr('_', ' ').capitalize, "in #{plural(known&.article_ids.to_a.size, 'article')}"],
          examples: known&.proposition_ids.to_a.first(2).filter_map { @dataset.proposition(it)&.text } }
      end

      def plural(...) = Words.plural(...)
    end
  end
end
