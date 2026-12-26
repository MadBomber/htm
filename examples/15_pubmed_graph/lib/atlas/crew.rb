# frozen_string_literal: true

require_relative 'crew/library'
require_relative 'crew/kept'
require_relative 'crew/model'
require_relative 'crew/run'
require_relative 'crew/run_log'
require_relative 'crew/pages'

module Atlas
  # A network of six robots (robot_lab) that answers a question from the
  # memory: the planner makes searches of it, the librarian and the cataloguer
  # look things up, the analyst draws a chart if one helps, the writer writes
  # from what they found, and the skeptic holds each claim against its source.
  #
  # What must be right is not left to them. Ruby counts, draws, checks that a
  # cited memory was found, and compares numbers.
  module Crew
    LONGEST = 500 # characters of a question

    # The crew is at work on another question
    class Busy < StandardError; end
    # A question that cannot be asked. The message is for the page.
    class Refused < StandardError; end

    @guard = Mutex.new

    class << self
      attr_writer :model, :pages, :kept

      def model = @model ||= Model.new
      def pages = @pages ||= Pages.new
      def kept  = @kept ||= Kept.new

      # @return [Run, nil] the one at work
      def current = @guard.synchronize { @run }

      # Puts the crew to work, in a thread of its own
      #
      # @param question [String]
      # @param after [String, nil] id of the page the question follows up on
      # @return [Run]
      # @raise [Refused, Busy]
      def ask(question, data:, after: nil)
        question = question.to_s.squeeze(" \n\t").strip
        raise Refused, 'Type a question first.' if question.empty?
        raise Refused, "That is too long for one question. Shorten it to #{LONGEST} characters." if question.size > LONGEST

        @guard.synchronize do
          raise Busy, "The crew is still working on “#{@run.question}”. Wait for it, or stop it first." if @run

          @run = Run.new(question, data:, model:, library: Library.new(data, kept:), parent: after && pages.find(after), finished: method(:finished))
          Thread.new(@run) { work(it) }
          @run
        end
      end

      # Keeps an answer as a memory, or lets it go again
      #
      # @param page [Hash]
      # @return [Hash] the page, with kept: the id of the memory or nil
      def keep(page, keep: true)
        if keep
          raise Refused, 'There is no answer to keep on this page.' unless page[:state] == 'answered'
          raise Refused, 'Nothing on this page was checked and supported, so there is nothing to keep.' if Kept.sound(page[:answer]).empty?

          page[:kept] ||= kept.keep(page)
        elsif page[:kept]
          kept.let_go(page[:kept])
          page[:kept] = nil
        end
        pages.save(page)
      end

      # Removes a page, and the memory that was made of it: without the page
      # nobody could let go of that any more
      #
      # @param id [String]
      # @return [Boolean] whether there was such a page
      def remove(id)
        page = pages.find(id) or return false
        kept.let_go(page[:kept]) if page[:kept]
        pages.remove(id)
      end

      private
      # Whatever goes wrong, the crew is free afterwards
      def work(run)
        run.go
      rescue StandardError => e
        HTM.logger.error "Atlas crew: #{e.class}: #{e.message}\n#{e.backtrace.first(8).join("\n")}"
      ensure
        @guard.synchronize { @run = nil if @run.equal?(run) }
      end

      # The page is written before the crew is free, so that a follow-up finds it
      def finished(page)
        pages.save(page)
      ensure
        @guard.synchronize { @run = nil }
      end
    end
  end
end
