# frozen_string_literal: true

require_relative 'test_helper'
require_relative '../lib/atlas/knowledge/rules'
require_relative '../lib/atlas/knowledge/extractor'
require_relative '../lib/atlas/knowledge/cooccurrence'
require_relative '../lib/atlas/knowledge/analysis'

# The triple rules are the heart of the knowledge view, so they are tested on
# their own, with sentences made here and no database. Extractor takes a small
# allows() so the domain profile is not needed either; one test checks the real
# HTM::Domain is wired in.
class AtlasKnowledgeTest < Minitest::Test
  include Atlas::Knowledge

  # A permissive domain for most tests: it allows the pairs these sentences use.
  ALLOW = lambda do |subject, predicate, object|
    {
      treats: [%w[chemical disease]],
      causes: [%w[chemical disease], %w[gene disease], %w[variant disease]],
      has_phenotype: [%w[disease disease]],
      biomarker_for: [%w[gene disease], %w[chemical disease]],
      gene_associated_with_condition: [%w[gene disease]],
      regulates: [%w[gene gene], %w[chemical gene], %w[chemical biological_process], %w[gene biological_process]],
      interacts_with: [%w[chemical chemical], %w[gene gene], %w[chemical gene], %w[gene chemical]],
      expressed_in: [%w[gene anatomy], %w[gene cell_type]],
      part_of: [%w[anatomy anatomy], %w[biological_process biological_process]]
    }.fetch(predicate, []).include?([subject.to_s, object.to_s])
  end

  def extractor = Extractor.new(allows: ALLOW)

  def read(text, *specs) = extractor.triples(text, mentions(text, *specs))

  def only(text, *specs)
    found = read(text, *specs)
    assert_equal 1, found.size, "expected one triple, got #{found.map { [it.subject_type, it.predicate, it.object_type] }}"
    found.first
  end

  # ── Rules: cues and direction ──

  def test_reads_treats_forward
    triple = only('Cytarabine treats leukemia.', ['Cytarabine', :chemical], ['leukemia', :disease])
    assert_equal :treats, triple.predicate
    refute triple.negated
  end

  def test_reads_treats_reverse_when_the_chemical_comes_second
    triple = only('Children were treated with sildenafil.', ['Children', :disease], ['sildenafil', :chemical])
    assert_equal :treats, triple.predicate
    assert_equal 'sildenafil', the_surface(triple.subject_id)
  end

  def test_reads_causes_in_both_directions
    forward = only('GATA1 causes leukemia.', ['GATA1', :gene], ['leukemia', :disease])
    assert_equal :causes, forward.predicate
    reverse = only('Pancreatitis caused by alcohol.', ['Pancreatitis', :disease], ['alcohol', :chemical])
    assert_equal :causes, reverse.predicate
    assert_equal 'alcohol', the_surface(reverse.subject_id) # the chemical is the cause
  end

  def test_reads_biomarker_from_elevated_in
    triple = only('TREM2 is elevated in dementia.', ['TREM2', :gene], ['dementia', :disease])
    assert_equal :biomarker_for, triple.predicate
  end

  def test_reads_regulates_from_downregulation
    triple = only('The drug downregulates TP53.', ['drug', :chemical], ['TP53', :gene])
    assert_equal :regulates, triple.predicate
  end

  def test_reads_expressed_in
    triple = only('NKCC1 expression in hippocampus.', ['NKCC1', :gene], ['hippocampus', :anatomy])
    assert_equal :expressed_in, triple.predicate
  end

  # ── negation ──

  def test_marks_negation_in_the_between_text
    triple = only('Cytarabine did not treat leukemia.', ['Cytarabine', :chemical], ['leukemia', :disease])
    assert_equal :treats, triple.predicate
    assert triple.negated
  end

  # ── has_phenotype and the cohort rule ──

  def test_cohort_before_sets_the_subject
    triple = only('Children with Down syndrome often have strabismus.',
                  ['Down syndrome', :disease], ['strabismus', :disease])
    assert_equal :has_phenotype, triple.predicate
    assert_equal 'Down syndrome', the_surface(triple.subject_id)
  end

  def test_adjectival_cohort_is_the_base_condition
    # "Down syndrome patients with X": Down syndrome is the population, X the finding
    triple = only('Down syndrome patients with congenital heart disease were studied.',
                  ['Down syndrome', :disease], ['congenital heart disease', :disease])
    assert_equal 'Down syndrome', the_surface(triple.subject_id)
    assert_equal 'congenital heart disease', the_surface(triple.object_id)
  end

  def test_two_separate_cohorts_yield_nothing
    assert_empty read('People with asthma and people with eczema were enrolled.',
                      ['asthma', :disease], ['eczema', :disease])
  end

  def test_an_enumeration_is_not_a_phenotype
    assert_empty read('Patients with low back pain, long COVID, and diabetes joined.',
                      ['low back pain', :disease], ['diabetes', :disease])
  end

  def test_two_conditions_sharing_one_cohort_noun_are_not_a_phenotype
    # "DiGeorge syndrome and Down syndrome patients": one trailing cohort noun
    # over two base conditions joined by "and" — neither is a finding of the other
    assert_empty read('DiGeorge syndrome and Down syndrome patients were enrolled.',
                      ['DiGeorge syndrome', :disease], ['Down syndrome', :disease])
  end

  def test_a_with_without_contrast_is_not_a_relation
    # a trial comparing arms, not one condition having another
    assert_empty read('Mucositis was increased in patients with Down syndrome compared with patients without Down syndrome.',
                      ['Mucositis', :disease], ['Down syndrome', :disease])
  end

  # ── guards ──

  def test_a_name_inside_another_is_not_a_relation
    assert_empty read('Myeloid leukemia of Down syndrome resembles myeloid leukemia.',
                      ['Myeloid leukemia of Down syndrome', :disease], ['myeloid leukemia', :disease])
  end

  def test_a_far_apart_pair_is_left_untyped
    text = 'Cytarabine, given in the long and detailed protocol of the trial, and also leukemia.'
    assert_empty read(text, ['Cytarabine', :chemical], ['leukemia', :disease])
  end

  def test_a_control_is_never_the_subject
    assert_empty read('Placebo treats leukemia.', ['Placebo', :chemical], ['leukemia', :disease])
  end

  def test_domain_must_allow_the_pair
    # expressed_in(disease, disease) is not in ALLOW, so nothing is kept
    assert_empty read('Asthma expression in eczema.', ['Asthma', :disease], ['eczema', :disease])
  end

  def test_uses_the_real_domain_profile_by_default
    found = Extractor.new.triples('Cytarabine treats leukemia.',
                                  mentions('Cytarabine treats leukemia.', ['Cytarabine', :chemical], ['leukemia', :disease]))
    assert_equal [:treats], found.map(&:predicate)
    # has_phenotype(chemical, disease) is not in the profile, so a chemical cohort reads nothing by that predicate
    assert HTM::Domain.allows?(:chemical, :treats, :disease)
    refute HTM::Domain.allows?(:chemical, :has_phenotype, :disease)
  end

  def test_each_entity_is_mentioned_once_even_when_repeated
    text = 'Cytarabine treats leukemia; leukemia is a cancer.'
    specs = [['Cytarabine', :chemical], ['leukemia', :disease], ['leukemia', :disease]]
    found = extractor.triples(text, mentions_allowing_repeats(text, specs))
    assert_equal 1, found.size
    assert_equal :treats, found.first.predicate
  end

  # ── Cooccurrence (nPMI) ──

  def test_npmi_is_one_when_always_together
    assert_in_delta 1.0, Cooccurrence.npmi(2, 2, 2, 10), 1e-9
  end

  def test_npmi_is_zero_when_independent
    assert_in_delta 0.0, Cooccurrence.npmi(5, 2, 1, 10), 1e-9 # df_ab == df_a*df_b/N
  end

  def test_edges_drop_rare_and_self_pairs
    # 1 and 2 share two articles (better than chance); 3 shares only one with each
    sets = { 1 => [1, 2, 3], 2 => [1, 2, 4], 3 => [1] }
    edges = Cooccurrence.edges(sets, 10, min_shared: 2)
    assert_equal [[1, 2]], edges.map { [it.a, it.b] }
    assert_equal [1, 2], edges.first.articles
  end

  def test_a_hub_does_not_out_score_a_tight_pair
    # hub 1 is in every article; 2 and 3 are only ever together
    sets = { 1 => (1..10).to_a, 2 => [1, 2], 3 => [1, 2] }
    edges = Cooccurrence.edges(sets, 10, min_shared: 2)
    tight = edges.find { it.a == 2 && it.b == 3 }
    hub   = edges.find { [it.a, it.b].include?(1) }
    assert tight.npmi > (hub&.npmi || -1), 'the tight pair should score above the hub pair'
  end

  # ── Analysis ──

  def test_communities_split_two_cliques
    adjacency = { 1 => [2, 3], 2 => [1, 3], 3 => [1, 2], 4 => [5, 6], 5 => [4, 6], 6 => [4, 5] }
    labels = Analysis.communities(adjacency)
    assert_equal labels[1], labels[2]
    assert_equal labels[2], labels[3]
    assert_equal labels[4], labels[6]
    refute_equal labels[1], labels[4]
  end

  def test_betweenness_finds_the_bridge
    # a path 1-2-3-4-5: node 3 is on the most shortest paths
    adjacency = { 1 => [2], 2 => [1, 3], 3 => [2, 4], 4 => [3, 5], 5 => [4] }
    score = Analysis.betweenness(adjacency)
    assert_equal 3, score.max_by { |_node, value| value }.first
  end

  def test_gaps_are_pairs_that_never_meet_but_share_neighbours
    # A and C never link, but share B1, B2, B3
    adjacency = {
      a: %i[b1 b2 b3], c: %i[b1 b2 b3],
      b1: %i[a c], b2: %i[a c], b3: %i[a c]
    }
    gaps = Analysis.gaps(adjacency, min_shared: 3)
    assert_equal 1, gaps.size
    assert_equal %i[a c], [gaps.first.a, gaps.first.c].sort
    assert_equal %i[b1 b2 b3], gaps.first.shared.sort
  end

  def test_no_gap_when_the_pair_already_meets
    adjacency = { a: %i[c b1 b2 b3], c: %i[a b1 b2 b3], b1: %i[a c], b2: %i[a c], b3: %i[a c] }
    assert_empty Analysis.gaps(adjacency, min_shared: 3)
  end

  # ── Against the real corpus (skips when the database is not reachable) ──

  # The graph built from the htmatlas_pubmed copy, or nil. Only ever the copy:
  # the contract forbids touching htm_pubmed, so these run solely when the
  # process is pointed at htmatlas (HTM_SERVICE__NAME=htmatlas).
  def self.live_graph
    return @live_graph if defined?(@live_graph)

    @live_graph =
      if ENV['HTM_SERVICE__NAME'] == 'htmatlas'
        begin
          Atlas.prepare!
          Atlas::Knowledge.for(Atlas::Dataset.current)
        rescue StandardError, LoadError
          nil
        end
      end
  end

  def live = self.class.live_graph || skip('set HTM_SERVICE__NAME=htmatlas to run against the corpus copy')

  def test_the_layout_in_node
    skip 'node is not installed' unless system('node', '--version', out: File::NULL, err: File::NULL)

    assert system('node', File.join(__dir__, 'knowledge_layout_test.mjs'))
  end

  def test_no_lead_pair_shares_an_article
    graph = live
    data = Atlas::Dataset.current
    offenders = graph.leads.select do |lead|
      a = data.entity(lead[:a][:id]).article_ids.to_set
      c = data.entity(lead[:c][:id]).article_ids.to_set
      a.intersect?(c)
    end
    assert_empty offenders.map { "#{it[:a][:name]} / #{it[:c][:name]}" },
                 'a lead must join two things that never appear in the same article'
  end

  def test_each_lead_arm_rests_on_a_different_article
    graph = live
    bad = graph.leads.flat_map { |lead| lead[:via] }.reject { (it[:ab] + it[:bc]).uniq.size >= 2 }
    assert_empty bad, 'A-B and B-C must be backed by more than one article between them'
  end

  def test_ego_has_neighbours_whenever_a_raw_co_mention_exists
    graph = live
    data = Atlas::Dataset.current
    sets = data.entities.to_h { [it.id, it.article_ids.to_set] }
    empties = data.entities.select do |entity|
      has_co = data.entities.any? { it.id != entity.id && sets[it.id].intersect?(sets[entity.id]) }
      has_co && graph.ego(entity.id)[:nodes].size <= 1
    end
    assert_empty empties.map(&:name), 'every entity named with another must show a neighbourhood'
  end

  private

  def the_surface(entity_id) = @surfaces.fetch(entity_id)

  # Mentions where the id is the surface's object_id; remember the surface text.
  def mentions(text, *specs)
    @surfaces ||= {}
    specs.map do |surface, type|
      id = surface.object_id
      @surfaces[id] = surface
      Extractor::Mention.new(entity_id: id, type: type.to_s, surface:, at: text.index(surface))
    end
  end

  # For the "mentioned twice" test: two mentions share one entity id.
  def mentions_allowing_repeats(text, specs)
    @surfaces ||= {}
    disease_id = 'disease-leukemia'.object_id
    specs.map do |surface, type|
      id = surface.downcase == 'leukemia' ? disease_id : surface.object_id
      @surfaces[id] = surface
      Extractor::Mention.new(entity_id: id, type: type.to_s, surface:, at: text.index(surface))
    end
  end
end
