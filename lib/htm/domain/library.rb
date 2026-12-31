# frozen_string_literal: true

require 'yaml'

class HTM
  module Domain
    # The profiles that come with the gem
    BUNDLED_PATH = File.expand_path('../domains', __dir__)

    # The profile files that can be activated by name: those in the user
    # directory (domain.path), then those that come with the gem. A user file
    # with the name of a bundled profile is used in its place.
    #
    # Files are data: they are read with YAML.safe_load and may hold plain
    # values only, no Ruby objects, symbols or aliases.
    Library = Data.define(:path) do
      # @param file [String, Pathname]
      # @return [Object] the parsed file
      # @raise [HTM::DomainError] when it cannot be read or is not plain YAML
      def self.read(file)
        YAML.safe_load_file(file)
      rescue SystemCallError, Psych::Exception => e
        raise HTM::DomainError, "Cannot read domain profile #{file}: #{e.message}"
      end

      # @param path [String, nil] the user directory; nil for the bundled profiles only
      def initialize(path: nil) = super(path: path.to_s.then { File.expand_path(it) unless it.empty? })

      # @return [Array<String>] the directories searched, in order
      def directories = [path, BUNDLED_PATH].compact

      # @return [Hash{String => String}] profile name => file, sorted by name
      def files
        directories.reverse.flat_map { Dir.glob("#{it}/*.{yml,yaml}") }.to_h { [File.basename(it, '.*'), it] }.sort.to_h
      end

      # @return [Array<String>] the names that can be given to domain.profiles
      def names = files.keys

      # @param name [String, Symbol]
      # @return [Profile]
      # @raise [HTM::DomainError] when there is no such profile, or its file is
      #   not usable or calls itself something else
      def profile(name)
        known = files
        file  = known.fetch(name.to_s) do |wanted|
          raise HTM::DomainError, "Unknown domain profile #{wanted.inspect} (available: #{known.keys.join(', ')})"
        end
        Profile.from(self.class.read(file), source: file).tap { it.check_name!(file) }
      end

      # @return [Array<Profile>] every profile; an unusable file raises
      def profiles = names.map { profile(it) }
    end
  end
end
