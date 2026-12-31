# frozen_string_literal: true

require 'securerandom'
require_relative 'citations'
require_relative 'members'

module Atlas
  module Crew
    # One question on its way through the crew: what was planned, found, drawn
    # and written so far, and the events about it. It goes on by itself in a
    # thread, so a page that is closed and opened again can follow it from the start.
    class Run
      # The order they are drawn in. The librarian, the cataloguer and the analyst start together.
      MEMBERS = { planner: Planner, librarian: Librarian, cataloguer: Cataloguer, analyst: Analyst, writer: Writer, skeptic: Skeptic }.freeze

      # What each tool call is called in plain words
      CALLS = {
        'plan' => ->(_) { 'Makes a plan' },
        'search_memory' => ->(a) { "Searches for “#{a[:query]}”" },
        'kept_answers' => ->(_) { 'Looks through the answers you kept' },
        'shelve' => ->(_) { 'Chooses what the writer reads' },
        'enough' => ->(_) { 'Looks no further' },
        'look_up' => ->(a) { "Looks up #{a[:name]}" },
        'list_entities' => ->(a) { "Lists #{Mentions::TYPES.fetch(a[:type].to_s, a[:type])} in articles about #{a[:about]}" },
        'draw_chart' => ->(a) { "Counts #{a[:shows].to_s.tr('_', ' ')}#{" for #{a[:about]}" unless a[:about].to_s.strip.empty?}" },
        'verdict' => ->(a) { "Checks “#{a[:claim]}”" }
      }.freeze

      # Words the librarian wants searched for as well
      attr_accessor :look_again
      attr_reader :id, :question, :parent, :data, :library, :pool, :plan, :charts, :answer, :network, :state, :verdicts

      # @param question [String]
      # @param parent [Hash, nil] the page this follows up on
      # @param model [Model]
      # @param finished [#call] gets the page at the end, before the last event
      def initialize(question, data:, library:, model:, parent: nil, finished: ->(_page) {})
        @id       = "#{Time.now.strftime('%Y%m%d-%H%M%S')}-#{SecureRandom.hex(3)}"
        @question = question
        @parent   = parent
        @data     = data
        @library  = library
        @model    = model
        @finished = finished
        @pool     = Pool.new
        @charts   = []
        @verdicts = {}
        @robots   = {}
        @earlier  = []
        @events   = []
        @steps    = []
        @crew     = []
        @state    = 'working'
        @lock     = Monitor.new
        @news     = @lock.new_cond
        @started  = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        @at       = Time.now
      end

      # Goes through the crew
      # @return [self]
      def go
        emit(:start, id:, question:, parent: parent&.slice(:id, :question), model: @model.name, members: MEMBERS.keys)
        work
        close
        self
      end

      # ── for the page ──

      # @param name [Symbol] the event
      def emit(name, payload = {})
        Thread.handle_interrupt(Stopped => :never) do
          @lock.synchronize do
            note_robot(payload) if name == :robot
            @steps << [name, payload] if %i[tool tool_result].include?(name)
            @events << [name, { at: elapsed, **payload }]
            @news.broadcast
          end
        end
      end

      # Gives every event from the first on, and waits for more until the run is over
      #
      # @param beat [Numeric] seconds of silence after which a :beat is given, so that
      #   whoever writes to a connection notices that nobody is there any more
      # @yieldparam name [Symbol]
      # @yieldparam payload [Hash]
      def follow(beat: 2)
        position = 0
        loop do
          fresh, closed = @lock.synchronize do
            @news.wait(beat) if position >= @events.size && !@closed
            [@events[position..], @closed]
          end
          return if fresh.empty? && closed

          fresh.empty? ? yield(:beat, {}) : fresh.each { |name, payload| yield name, payload }
          position += fresh.size
        end
      end

      # Stops the robot that is at work, too: its request to the model is given up,
      # also when the model has not said a word yet
      def stop!
        @lock.synchronize do
          return if @closed

          @stopped = true
          @robots.each do |robot, thread|
            robot.chat.cancel
            thread.raise(Stopped)
          end
        end
      end

      # For error messages: not all that it holds
      def inspect = "#<#{self.class} #{id} #{state}>"

      def stopped? = @stopped == true
      # Whether the rest of the crew need not begin
      def over?    = stopped? || !@trouble.nil?

      # @return [Hash] all there is to show and to keep. steps: the tool calls,
      #   as they were told to the page; run_id: the run's name in RunLog
      def page
        { id:, question:, asked:, parent: parent&.slice(:id, :question), at: @at.iso8601, seconds: elapsed, state:, message: @message, model: @model.name,
          plan:, charts: shown_charts.map(&:card), answer: answer && answer_card, markdown: answer && !answer.empty? ? answer.markdown(asked) : nil,
          evidence:, earlier: @earlier, crew: @crew, steps: @steps, run_id: network&.memory&.get(:run_id) }
      end

      # ── for the crew ──

      # The question as the planner understood it
      def asked = plan&.dig(:question) || question

      # @return [Hash] what the planner has to know about the memory
      def about
        years = data.articles.filter_map(&:year).minmax.uniq.join(' to ')
        { count: data.articles.size, years:, topics: data.topics.map { it.name.split(', ').first }.join(', ') }
      end

      # @return [String, nil] the question before this one, and what the answer was
      def earlier
        return unless parent

        said = Kept.sound(parent[:answer]).map { it[:text].gsub(Answer::CITATION, '') }.join(' ')
        "Earlier question: #{parent[:asked] || parent[:question]}\nIts answer: #{Text.shorten(said, 700)}"
      end

      def plan!(question: nil, searches: [], names: [], chart: false)
        searches = searches.map { it.to_s.strip }.reject(&:empty?).uniq(&:downcase).first(4)
        question = question.to_s.strip
        asked    = parent && !question.empty? ? question : self.question
        asked, searches = complete(searches, names) if parent && Text.plain(asked) == Text.plain(self.question)
        @plan = { question: asked, searches: searches.empty? ? [asked] : searches, names: names.map { it.to_s.strip }.reject(&:empty?).uniq(&:downcase).first(3), chart: }
        network&.memory&.set(:plan, @plan)
        emit(:plan, @plan)
        @plan
      end

      # Puts memories on the desk
      # @return [Array<Evidence>] the new ones
      def collect(found, weight: 1.0)
        fresh = pool.add(found, weight:)
        emit(:evidence, items: fresh.map { it.card(asked) }) if fresh.any?
        fresh
      end

      # Answers that were kept are shown beside the page. They prove nothing.
      #
      # @param found [Array<Earlier>]
      def earlier!(found)
        return if found.empty?

        @earlier = found.map(&:card)
        emit(:earlier, items: @earlier)
      end

      # Two robots may draw at the same time, so the number is given here
      #
      # @yieldparam number [Integer] of the new chart
      # @yieldreturn [Chart, nil]
      # @return [Chart, nil]
      def draw
        @lock.synchronize do
          chart = yield(@charts.size + 1) or return
          same = @charts.find { it.title == chart.title && it.facts == chart.facts } and return same # both drew it

          @charts << chart
          emit(:chart, chart.card)
          chart
        end
      end

      # @return [Hash{Integer => String}] what each chart says, by its number
      def chart_facts = charts.to_h { [it.number, "#{it.title}. #{it.facts}"] }

      # @param text [String] as the writer wrote it
      # @param only [Integer, nil] see Answer#initialize
      def answer!(text, only: nil)
        @answer = Answer.new(text, pool:, only:, charts: charts.map(&:number))
        network&.memory&.set(:draft, text)
        emit(:answer, answer_card.merge(final: false))
      end

      # @param claim [Integer] its number
      # @param given [Hash] verdict:, why:, quotes:, text: see Answer#judge
      def verdict!(claim, **given) = @verdicts[claim] = given

      # What held up does not answer the question
      def unanswered! = @unanswered = true

      # Applies the verdicts there are; a claim without one stays unchecked
      def judge!
        network&.memory&.set(:verdicts, @verdicts)
        answer&.judge(@verdicts, chart_facts)
        answer.say_unknown if answer && (@unanswered || (answer.empty? && answer.removed.any?)) && !answer.unknown?
      end

      # What robot_lab's hooks report
      #
      # @param robot [Symbol]
      # @param event [RobotLab::Web::Event]
      def heard(robot, event)
        case event.role
        when :delta then emit(:delta, robot:, text: event.content)
        when :tool_call
          emit(:tool, robot:, tool: event.tool_name, says: CALLS.fetch(event.tool_name, ->(_) { event.tool_name }).call(event.content[:args].to_h.transform_keys(&:to_sym)))
        when :tool_result
          result = event.content[:error] || (event.content[:result].is_a?(RubyLLM::Tool::Halt) ? event.content[:result].content : event.content[:result])
          emit(:tool_result, robot:, tool: event.tool_name, ok: event.content[:error].nil?, says: result.to_s.lines.first.to_s.strip)
        end
      end

      # Knows the robot while it works, so that #stop! can reach it. The thread is
      # interrupted only inside the block.
      def during(robot)
        Thread.handle_interrupt(Stopped => :never) do
          @lock.synchronize do
            raise Stopped if stopped?

            @robots[robot] = Thread.current
          end
          Thread.handle_interrupt(Stopped => :immediate) { yield }
        ensure
          @lock.synchronize { @robots.delete(robot) }
        end
      end

      # A robot could not go on: neither can the run
      def trouble!(error) = @trouble = error

      private

      # A follow-up that the planner left as it was: "which of these" finds anything
      # at all, so the earlier question goes with it
      def complete(searches, names)
        before = parent[:asked] || parent[:question]
        ["#{question.sub(/[?.!\s]*\z/, '')}? (After: #{before})", searches.map { |search| "#{search} #{names.first(2).join(' ')}".strip }]
      end

      def work
        @model.check!
        @network = assemble
        @network.run(question)
        conclude
      rescue Model::Unreachable => e
        offline(e.message)
      rescue StandardError => e
        HTM.logger.error "Atlas crew: #{e.class}: #{e.message}\n#{e.backtrace.first(8).join("\n")}"
        offline("The crew came to a halt: #{e.message}")
      end

      def elapsed = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - @started).round(1)

      def assemble
        crew  = MEMBERS.to_h { |name, kind| [name, kind.new(name, self, @model)] }
        first = %i[librarian cataloguer analyst]
        # In threads, not fibers: a database connection belongs to a thread
        network = RobotLab::Network.new(name: 'atlas_crew', concurrency: :threads, memory: RobotLab::Memory.new(network_name: 'atlas_crew', backend: :hash)) do
          task :planner, crew[:planner], depends_on: :none
          first.each { task it, crew[it], depends_on: [:planner] }
          task :writer, crew[:writer], depends_on: first
          task :skeptic, crew[:skeptic], depends_on: [:writer]
        end
        RunLog.listen(network)
        network
      end

      def conclude
        return finish('stopped', 'You stopped the crew. This is what it had by then.') if stopped?
        return offline(explain(@trouble)) if @trouble && answer.nil?

        emit(:answer, answer_card.merge(final: true))
        finish(answer.unknown? || answer.empty? ? 'unknown' : 'answered', (unchecked(@trouble) if @trouble))
      end

      def unchecked(error) = "The skeptic could not finish. What it did not check is marked. #{explain(error)}"

      def explain(error)
        case error
        when RubyLLM::ContextLengthExceededError then 'The question needs more text than the model can read at once. Load the model with a longer context, or ask something narrower.'
        when RubyLLM::Error, Faraday::Error, SystemCallError then "The model stopped answering: #{error.message}"
        else "The crew came to a halt: #{error.message}"
        end
      end

      # Without the model there is no answer, but a word search still finds things
      def offline(message)
        begin
          collect(library.search_words(question)) if pool.empty?
        rescue StandardError => e
          HTM.logger.error "Atlas crew: #{e.class}: #{e.message}"
        end
        finish('offline', message)
      end

      def finish(state, message = nil)
        @state   = state
        @message = message
      end

      def close
        page = @lock.synchronize { self.page }
        @finished.call(page)
        emit(:page, page)
      ensure
        @lock.synchronize do
          @closed = true
          @news.broadcast
        end
      end

      # The analyst's, and those of the cataloguer that the answer uses
      def shown_charts
        used = answer&.claims.to_a.flat_map(&:charts)
        charts.select { it.by == 'analyst' || used.include?(it.number) }
      end

      # An answer that cites charts only rests on the articles they count
      def answer_card
        card = answer.to_h
        return card if card[:article_ids].any?

        used = answer.claims.flat_map(&:charts)
        card.merge(article_ids: charts.select { used.include?(it.number) }.flat_map(&:article_ids).uniq)
      end

      def note_robot(payload)
        return if payload[:state] == 'working'

        @crew.reject! { it[:robot] == payload[:robot] }
        @crew << payload
      end

      def evidence
        cited = answer&.cited_ids.to_a
        pool.best(40).map { it.card(asked).merge(cited: cited.include?(it.id)) }.partition { it[:cited] }.flatten(1)
      end
    end
  end
end
