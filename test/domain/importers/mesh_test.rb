# frozen_string_literal: true

require_relative '../../test_helper'
require 'tempfile'
require 'zlib'

# The MeSH importer, against descriptors cut from desc2026
class MeshImporterTest < Minitest::Test
  Mesh = HTM::Domain::Importers::Mesh
  FILE = File.expand_path('../../fixtures/standards/mesh_desc2026_cut.xml', __dir__)

  def test_a_descriptor_has_one_path_and_its_other_positions_as_extra_paths
    down = term('Down Syndrome')
    root = 'diseases:congenital-hereditary-and-neonatal-diseases-and-abnormalities'

    assert_equal 'D004314', down.external_id
    assert_equal "#{root}:congenital-abnormalities:abnormalities-multiple:down-syndrome", down.path
    assert_equal ["#{root}:congenital-abnormalities:chromosome-disorders:down-syndrome",
                  "#{root}:genetic-diseases-inborn:chromosome-disorders:down-syndrome",
                  'diseases:nervous-system-diseases:neurologic-manifestations:neurobehavioral-manifestations:intellectual-disability:down-syndrome'],
                 down.extra_paths
  end

  def test_entry_terms_are_synonyms
    assert_includes term('Down Syndrome').synonyms, 'Trisomy 21'
    refute_includes term('Down Syndrome').synonyms, 'Down Syndrome'
  end

  def test_character_references_are_read
    assert_includes Mesh.vocabulary(FILE).map(&:label).to_a, "Cytochromes c'"
  end

  def test_a_descriptor_without_a_tree_number_is_a_top_term
    assert_equal ['female', []], [term('Female').path, term('Female').extra_paths]
  end

  def test_as_an_authority_the_tree_gives_the_entity_type
    types = Mesh.authority(FILE).to_h { [it.name, it.entity_type] }

    assert_equal %w[disease species cell_line chemical], types.values_at('Down Syndrome', 'Humans', 'HeLa Cells', 'GATA1 Transcription Factor')
    refute_includes types, 'Necroptosis', 'a biological phenomenon is none of the default types'
    assert_equal(['MESH:D004314'], Mesh.authority(FILE, types: { 'C10' => 'disease' }).select { it.name == 'Down Syndrome' }.map(&:external_id).to_a)
  end

  def test_the_longest_position_decides_the_type
    assert_equal 'cell_line', Mesh.entity_type(['A11.251.210.190.400'], Mesh::ENTITY_TYPES)
    assert_nil Mesh.entity_type(['G04.146'], Mesh::ENTITY_TYPES)
  end

  def test_a_gzipped_file_is_read_the_same
    with_file(Zlib.gzip(File.binread(FILE))) { |path| assert_equal Mesh.vocabulary(FILE).to_a, Mesh.vocabulary(path).to_a }
  end

  # untrusted input

  def test_a_file_that_declares_entities_is_refused
    xml = "<!DOCTYPE x [<!ENTITY secret SYSTEM \"file:///etc/passwd\">]>#{File.read(FILE)}"

    with_file(xml) { |path| assert_match(/declares XML entities/, assert_raises(HTM::DomainError) { Mesh.vocabulary(path) }.message) }
  end

  def test_an_undeclared_entity_is_left_as_text
    assert_equal 'a &secret; <b>', Mesh.text('a &secret; &lt;b&gt;')
  end

  def test_a_record_that_never_ends_is_not_read_whole
    with_file('x' * (Mesh::MAX_RECORD + 10)) do |path|
      assert_match(/longer than/, assert_raises(HTM::DomainError) { Mesh.vocabulary(path) }.message)
    end
  end

  def test_another_kind_of_file_is_refused
    assert_raises(HTM::DomainError) { Mesh.vocabulary(__FILE__).to_a }
    assert_raises(HTM::DomainError) { Mesh.vocabulary('/no/such/file.gz').to_a }
  end

  private

  def term(label) = Mesh.vocabulary(FILE).find { it.label == label }

  def with_file(content)
    Tempfile.create('mesh', binmode: true) do |file|
      file.write(content)
      file.flush
      yield file.path
    end
  end
end
