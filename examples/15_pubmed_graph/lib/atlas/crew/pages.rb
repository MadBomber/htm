# frozen_string_literal: true

require 'fileutils'

module Atlas
  module Crew
    # The pages the crew wrote, one JSON file each. They are not memories: an
    # answer goes to HTM only when someone keeps it.
    class Pages
      FOLDER = File.join(ROOT, 'tmp', 'pages')
      ID     = /\A\d{8}-\d{6}-\h{6}\z/

      # @param folder [String]
      def initialize(folder = FOLDER) = @folder = folder

      # @param page [Hash] see Run#page
      # @return [Hash] the page
      def save(page)
        FileUtils.mkdir_p(@folder)
        file = path(page[:id])
        File.write("#{file}.new", JSON.generate(page))
        File.rename("#{file}.new", file) # never half a page
        page
      end

      # @return [Hash, nil] with Symbol keys; nil for an id that does not exist or is none
      def find(id) = path(id)&.then { read(it) }&.then { doubted(it) }

      # @return [Array<Hash>] id:, question:, asked:, parent:, at:, state:, seconds:, kept:, run_id:, crew:, articles: of each, the newest first
      def list(limit: 60)
        Dir[File.join(@folder, '*.json')].max(limit).filter_map { read(it) }.map do |page|
          page.slice(:id, :question, :asked, :parent, :at, :state, :seconds, :kept, :run_id, :crew).merge(articles: page.dig(:answer, :article_ids).to_a.size)
        end
      end

      # @return [Boolean] whether there was one
      def remove(id) = path(id)&.then { File.exist?(it) && File.delete(it) == 1 } || false

      private

      def path(id) = (File.join(@folder, "#{id}.json") if id.to_s.match?(ID))

      # Pages from before each claim had to show its words in the source called too much
      # supported, and have no counts: nothing on them counts as checked
      def doubted(page)
        answer = page[:answer]
        return page if answer.nil? || answer[:counts]

        claims = answer[:blocks].flat_map { it[:claims] }.each { it.merge!(verdict: nil, was: nil, why: nil) }
        answer[:counts] = { stated: claims.size, supported: 0, corrected: 0, partly: 0, unchecked: claims.size, removed: answer[:removed].to_a.size }
        page.merge(markdown: nil)
      end

      def read(file)
        JSON.parse(File.read(file), symbolize_names: true)
      rescue Errno::ENOENT, JSON::ParserError
        nil
      end
    end
  end
end
