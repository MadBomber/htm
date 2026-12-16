# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../../bench/lib/htm_bench'
require 'fileutils'
require 'stringio'

# The download of the benchmark's data: verified, never trusted unverified,
# and never repeated once it is there. No network: the download is a stand-in.
class BenchDatasetTest < Minitest::Test
  D = HTM::Bench::Dataset
  BODY = '[{"sample_id": "conv-1"}]'

  def setup
    @directory = File.expand_path("../../tmp/bench-dataset-test-#{Process.pid}", __dir__)
    @file = D.path(@directory)
    @downloads = []
  end

  def teardown
    FileUtils.rm_rf(@directory)
  end

  def test_a_verified_download_is_kept_and_the_licence_shown
    out = StringIO.new

    assert_equal @file, D.fetch(@file, out:, sha256: sha(BODY), download: download(BODY))
    assert_equal BODY, File.read(@file)
    assert_includes out.string, 'CC BY-NC 4.0'
    assert_includes out.string, 'non-commercial purposes only'
    assert_equal [D::URL], @downloads
  end

  def test_a_download_with_the_wrong_checksum_is_not_kept
    error = assert_raises(HTM::Error) { D.fetch(@file, out: StringIO.new, sha256: sha(BODY), download: download('tampered')) }

    assert_includes error.message, 'nothing was kept'
    refute D.present?(@file, sha256: sha(BODY))
    assert_empty Dir.glob(File.join(@directory, '*'))
  end

  def test_a_verified_copy_is_not_downloaded_again
    D.fetch(@file, out: StringIO.new, sha256: sha(BODY), download: download(BODY))
    D.fetch(@file, out: StringIO.new, sha256: sha(BODY), download: download(BODY))

    assert_equal 1, @downloads.size
  end

  def test_a_changed_copy_is_downloaded_again
    FileUtils.mkdir_p(@directory)
    File.write(@file, 'edited')
    D.fetch(@file, out: StringIO.new, sha256: sha(BODY), download: download(BODY))

    assert_equal BODY, File.read(@file)
  end

  private

  def sha(text) = Digest::SHA256.hexdigest(text)

  def download(body)
    lambda { |url|
      @downloads << url
      body
    }
  end
end
