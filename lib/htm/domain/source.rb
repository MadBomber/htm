# frozen_string_literal: true

require 'zlib'

class HTM
  module Domain
    # Opens a downloaded standard: a plain or a gzipped text file in UTF-8.
    # HTM downloads nothing itself.
    module Source
      GZIP_MAGIC = "\x1F\x8B".b.freeze

      module_function

      # @param file [String, Pathname]
      # @yieldparam io [IO, Zlib::GzipReader] reads UTF-8 text
      # @return [Object] the block's value
      # @raise [HTM::DomainError] when the file cannot be read
      def stream(file, &)
        return File.open(file, 'r:UTF-8', &) unless gzipped?(file)

        Zlib::GzipReader.open(file.to_s, external_encoding: Encoding::UTF_8, &)
      rescue SystemCallError, Zlib::Error => e
        raise HTM::DomainError, "Cannot read #{file}: #{e.message}"
      end

      # @param file [String, Pathname]
      # @return [Boolean]
      def gzipped?(file) = File.binread(file, 2) == GZIP_MAGIC

      # The lines of a file without their line ends, invalid bytes replaced
      #
      # @param file [String, Pathname]
      # @return [Enumerator<String>]
      def lines(file) = enum_for(:each_line, file)

      # @param file [String, Pathname]
      # @yieldparam line [String]
      # @return [void]
      def each_line(file)
        stream(file) do |io|
          while (line = io.gets(chomp: true))
            yield line.scrub
          end
        end
      end
    end
  end
end
