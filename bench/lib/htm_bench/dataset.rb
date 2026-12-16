# frozen_string_literal: true

require "digest"
require "fileutils"
require "net/http"
require "uri"

class HTM
  module Bench
    # The benchmark's data: LoCoMo's locomo10.json, downloaded when it is
    # needed and never kept in the repository.
    #
    # It comes from the LoCoMo repository at a pinned commit and must match
    # a known SHA-256, so every run reads the same bytes. It goes to
    # bench/data/ (ignored by git, left out of the gem), or to the directory
    # HTM_BENCH_DATA_DIR names.
    module Dataset
      FILE_NAME = "locomo10.json"
      COMMIT = "cbfbc1dba6bc53d00625212a0f22d55ffee7c1fc"
      URL = "https://raw.githubusercontent.com/snap-research/locomo/#{COMMIT}/data/#{FILE_NAME}".freeze
      SHA256 = "79fa87e90f04081343b8c8debecb80a9a6842b76a7aa537dc9fdf651ea698ff4"
      DEFAULT_DIRECTORY = File.expand_path("../../data", __dir__)
      MAX_REDIRECTS = 5
      NOTICE = <<~NOTICE
        LoCoMo (Maharana et al., ACL 2024), https://github.com/snap-research/locomo
        Licence: Creative Commons Attribution-NonCommercial 4.0 (CC BY-NC 4.0),
        https://github.com/snap-research/locomo/blob/main/LICENSE.txt
        Use it for non-commercial purposes only, and credit its authors.
      NOTICE

      class << self
        # @param directory [String, nil] nil for HTM_BENCH_DATA_DIR, else bench/data
        # @return [String] where the file is, or goes
        def path(directory = nil) = File.join(directory || ENV.fetch("HTM_BENCH_DATA_DIR", DEFAULT_DIRECTORY), FILE_NAME)

        # @param file [String]
        # @param sha256 [String] the checksum it must have
        # @return [Boolean] true when the file is there with the right checksum
        def present?(file = path, sha256: SHA256) = File.file?(file) && Digest::SHA256.file(file).hexdigest == sha256

        # Downloads the file unless it is already there, verified
        #
        # @param file [String] where it goes
        # @param out [IO] gets the licence notice and what was done
        # @param sha256 [String] the checksum it must have
        # @param download [#call] given the URL, returns the body
        # @return [String] the file
        # @raise [HTM::Error] when the download does not have the checksum (nothing is kept)
        def fetch(file = path, out: $stdout, sha256: SHA256, download: method(:get))
          out.write(NOTICE)
          if present?(file, sha256:)
            out.write("Already downloaded and verified: #{file}\n")
            return file
          end

          out.write("Downloading #{URL}\n")
          store(download.call(URL), file, sha256)
          out.write("Downloaded and verified (sha256 #{sha256}): #{file}\n")
          file
        end

        # @param url [String]
        # @param redirects [Integer] how many more redirects may be followed
        # @return [String] the body
        # @raise [HTM::Error] for anything but a success
        def get(url, redirects = MAX_REDIRECTS)
          response = Net::HTTP.get_response(URI(url))
          case response
          when Net::HTTPSuccess then response.body
          when Net::HTTPRedirection
            raise HTM::Error, "too many redirects downloading #{URL}" if redirects.zero?

            get(response["location"], redirects - 1)
          else raise HTM::Error, "downloading #{url} failed: #{response.code} #{response.message}"
          end
        end

        private

        def store(body, file, sha256)
          actual = Digest::SHA256.hexdigest(body)
          raise HTM::Error, "the download's sha256 is #{actual}, not #{sha256}; nothing was kept" unless actual == sha256

          FileUtils.mkdir_p(File.dirname(file))
          partial = "#{file}.part"
          File.binwrite(partial, body)
          File.rename(partial, file)
        end
      end
    end
  end
end
