# frozen_string_literal: true

require_relative 'test_helper'
require 'archspec'
require 'yaml'

# Archspec.rb states the designed architecture. ArchSpec checks only the
# files a component names, so a library file in no component would be
# checked against nothing: these tests keep every file in a layer.
class ArchspecTest < Minitest::Test
  ROOT = File.expand_path('..', __dir__)
  SPEC = File.join(ROOT, 'Archspec.rb')

  def setup
    @definition = ArchSpec::Definition.new
    @definition.base_dir = ROOT
    @definition.extend(ArchSpec::DSL::Context)
    @definition.instance_eval(File.read(SPEC), SPEC)
  end

  def test_every_library_file_belongs_to_a_component
    missing = library_files - component_files.values.flatten

    assert_empty missing, "add to a component in Archspec.rb: #{missing.join(', ')}"
  end

  def test_every_file_pattern_matches_a_file
    unmatched = specs.flat_map { |spec| spec.file_patterns.reject { files_of(it).any? }.map { "#{spec.name}: #{it}" } }

    assert_empty unmatched, "Archspec.rb names files that are not there: #{unmatched.join(', ')}"
  end

  def test_a_file_is_in_one_layer
    layers = component_files.except(:enrichment_jobs)
    twice = library_files.select { |file| layers.count { |_, files| files.include?(file) } > 1 }

    assert_empty twice, "in more than one layer: #{twice.join(', ')}"
  end

  def test_the_todo_lists_only_known_exceptions
    entries = YAML.safe_load_file(File.join(ROOT, 'archspec_todo.yml')).fetch('violations')

    assert_equal ['HTM::Epistemics references HTM::InputValidator',
                  'HTM::Models::NodeLink::TRANSITIONS references HTM::TRANSITIONS'], entries.map { it['evidence'] }.sort
  end

  private

  def specs = @definition.component_specs.then { it.is_a?(Hash) ? it.values : it }

  def files_of(pattern) = Dir.glob(pattern, base: ROOT)

  def library_files = files_of('lib/**/*.rb')

  # @return [Hash{Symbol => Array<String>}]
  def component_files = specs.to_h { |spec| [spec.name, spec.file_patterns.flat_map { files_of(it) }.uniq] }
end
