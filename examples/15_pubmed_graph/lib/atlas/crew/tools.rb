# frozen_string_literal: true

require 'robot_lab'
require_relative 'chart'

module Atlas
  module Crew
    # Someone pressed Stop
    class Stopped < StandardError; end

    # What the robots can do. Few, with few parameters, for a small model.
    #
    # The first line of every result is a sentence for whoever watches; the
    # model reads all of it. Most end the robot's turn (halt), so that a
    # robot costs one call to the model.
    module Tools
      # What the tools of one run have in common
      class Tool < RobotLab::Tool
        # A tool is not interrupted: it may be in the middle of a query, and the
        # connection would be of no use to the next one
        def call(...) = Thread.handle_interrupt(Stopped => :never) { super }

        def inspect = "#<#{self.class}>"

        # @param run [Run]
        def initialize(run)
          super()
          @run = run
        end

        # Without the modules it is in, which ruby_llm would put in front
        def name = self.class.name.split('::').last.gsub(/(?<=[a-z])(?=[A-Z])/, '_').downcase

        private

        # @param found [Array<Evidence>]
        # @param wanted [String] decides which sentences of an article are shown
        # @return [String] what is new, in short lines
        def report(found, wanted, new: @run.collect(found))
          return 'Found nothing that has to do with it.' if found.empty?

          "Found #{Text.plural(found.size, 'memory', 'memories')}, #{new.size == found.size ? 'all' : new.size} new.\n#{new.map { Text.shorten(it.line(wanted, 1), 200) }.join("\n")}"
        end
      end

      # The planner's
      class Plan < Tool
        description 'Hands your plan to the crew. Call it once.'
        parameters({ type: 'object', required: %w[question searches names chart],
                     properties: {
                       question: { type: 'string', description: 'The question, complete in itself: put in what "they" or "it" stands for' },
                       searches: { type: 'array', items: { type: 'string' }, description: '2 to 4 different search phrases of 2 to 6 words' },
                       names: { type: 'array', items: { type: 'string' }, description: '1 to 3 names of diseases, genes, drugs or treatments the question is about' },
                       chart: { type: 'boolean', description: 'true only if the question asks how many, how often, which are most common, or how something changed over the years' }
                     } })

        def execute(question: nil, searches: [], names: [], chart: false)
          plan = @run.plan!(question:, searches: Array(searches), names: Array(names), chart: chart == true || chart.to_s == 'true')
          halt "#{Text.plural(plan[:searches].size, 'search', 'searches')}, #{plan[:chart] ? 'and a chart' : 'no chart needed'}."
        end
      end

      # The librarian's
      class SearchMemory < Tool
        description 'Searches the memory for texts about something.'
        parameter :query, type: 'string', description: '2 to 6 words'

        def execute(query:) = report(@run.library.search(query), query)
      end

      class Shelve < Tool
        description 'Puts the memories that help to answer on the desk of the writer. Call it once.'
        parameters({ type: 'object', required: %w[ids search_again],
                     properties: { ids: { type: 'array', items: { type: 'integer' }, description: '4 to 12 numbers of memories, the most helpful first. None if none helps' },
                                   search_again: { type: 'string', description: 'If something the question asks for is not there: 2 to 5 other words to search for. Else empty' } } })

        def execute(ids: [], search_again: '')
          chosen = @run.pool.favor([ids].flatten.map { it.to_s.to_i }.uniq.first(12))
          @run.look_again = search_again.to_s.strip
          halt "Put #{Text.plural(chosen.size, 'memory', 'memories')} on the writer’s desk#{", and wants more about “#{@run.look_again}”" unless @run.look_again.empty?}."
        end
      end

      class KeptAnswers < Tool
        description 'Looks for answers that were kept.'
        parameter :query, type: 'string', description: 'The question'

        def execute(query:)
          found = @run.library.kept(query)
          @run.earlier!(found)
          @run.collect(@run.library.memories(found.flat_map(&:memory_ids).uniq), weight: 0.3)
          found.empty? ? 'No answer that was kept is about this.' : "Found #{Text.plural(found.size, 'kept answer')}: #{found.map(&:question).join(' / ')}"
        end
      end

      # Any robot's, to say that nothing needs to be done
      class Enough < Tool
        description 'Says that nothing more is needed.'
        parameter :reason, type: 'string', description: 'Why, in under 12 words'

        def execute(reason: '') = halt(reason.to_s.strip.empty? ? 'Nothing more is needed.' : Text.shorten(reason.to_s.strip, 160))
      end

      # The cataloguer's
      class LookUp < Tool
        description 'Looks up one disease, gene, drug or treatment by its name.'
        parameter :name, type: 'string', description: 'The name'

        def execute(name:)
          found = @run.library.entity(name, about: @run.asked)
          return halt("The memory knows nothing by the name #{name}.") unless found

          @run.collect(found[:evidence], weight: 0.6)
          halt "#{found[:entity].name}: in #{Text.plural(found[:articles], 'article')}, most often with #{found[:related].first(4).join(', ')}."
        end
      end

      class ListEntities < Tool
        description 'Lists everything of one type in the articles about something, for questions like "which drugs" or "which genes".'
        parameters({ type: 'object', required: %w[about type],
                     properties: { about: { type: 'string', description: 'What the articles are about, one or two words, such as leukemia' },
                                   type: { type: 'string', enum: Mentions::TYPES.keys, description: 'The type of the things that are asked for, not of the subject. chemical: drugs; biological_process: treatments and procedures' } } })

        def execute(about:, type:)
          return halt("There is no type #{type}.") unless Mentions::TYPES.key?(type)

          about = Text.as_asked(about, @run.asked)
          found = @run.library.entities(about:, type:)
          return halt("No #{Mentions::TYPES[type]} in articles about #{about}.") if found.empty?

          @run.collect(found.filter_map { it[:evidence] }, weight: 0.8)
          # A list to answer from; where the question is about numbers, the analyst draws the one chart
          @run.draw { |number| Chart.build(@run.data, shows: 'entities', about:, type:, number:, by: 'cataloguer') } unless @run.plan[:chart]
          halt "Found #{found.size} #{Mentions::TYPES[type]} in articles about #{about}: #{found.first(5).map { it[:entity].name }.join(', ')}#{" and #{found.size - 5} more" if found.size > 5}."
        end
      end

      # The analyst's. The model says what to count; Chart counts.
      class DrawChart < Tool
        description 'Draws one chart. The numbers are counted for you.'
        parameters({ type: 'object', required: %w[shows about],
                     properties: { shows: { type: 'string', enum: Chart.menu.keys, description: Chart.menu.map { |key, text| "#{key}: #{text}" }.join('; ') },
                                   about: { type: 'string', description: 'What the articles are about, one or two words, such as exercise. Empty for all articles. ' \
                                                                         'To compare over the years: exercise vs leukemia' },
                                   type: { type: 'string', enum: Mentions::TYPES.keys, description: 'Only for entities. chemical is also for drugs' } } })

        def execute(shows:, about: '', type: nil)
          about = about.to_s.split(/(\s+(?:vs\.?|versus|and)\s+|\s*[,;]\s*)/i).each_slice(2).map { |name, joint| "#{Text.as_asked(name, @run.asked)}#{joint}" }.join
          chart = @run.draw { |number| Chart.build(@run.data, shows:, about:, type: (type unless type.to_s.empty?), number:) }
          return halt("There is nothing to count about #{about}.") unless chart

          halt "Drew “#{chart.title}”, #{Text.plural(chart.article_ids.size, 'article')}."
        rescue ArgumentError => e
          e.message
        end
      end

      # The skeptic's, used in its name when a claim has been checked: it puts the
      # check in the trace and in the log
      class Verdict < Tool
        description 'Your verdict on one claim.'
        parameters({ type: 'object', required: %w[claim verdict],
                     properties: { claim: { type: 'string' }, verdict: { type: 'string' }, problem: { type: 'string' } } })

        SAYS = { 'supported' => 'Its sources say this', 'corrected' => 'Put right', 'partly' => 'Only in part', 'unsupported' => 'Struck out' }.freeze

        def execute(claim:, verdict:, problem: nil) = "#{SAYS.fetch(verdict)}#{": #{problem}" if problem}"
      end
    end
  end
end
