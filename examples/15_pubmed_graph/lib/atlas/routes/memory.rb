# frozen_string_literal: true

require_relative '../caretakers'
require_relative '../health'
require_relative '../health_life'
require_relative '../health_notes'

module Atlas
  module Routes
    # The Memory view: the caretakers and their cases, the health of the
    # memory, its life so far, and what the robots wrote
    module Memory
      def self.registered(app)
        app.helpers Helpers
        caretakers(app)
        proposals(app)
        health(app)
      end

      # Turns what the logic raises into answers the page can show
      module Helpers
        def answered
          json(yield)
        rescue Caretakers::Proposals::Gone => e
          refuse 409, e.message
        rescue HTM::NotFoundError
          refuse 404, 'This note is not there.'
        rescue ArgumentError, HTM::Error, HTM::ValidationError => e
          refuse 422, "HTM refuses this: #{e.message}"
        end

        def team_param(name)
          HTM::Robots.team_classes.key?(name) ? name : refuse(404, 'There is no such team.')
        end

        # The searches have results, and the page has names, from before the change
        def reread(result)
          Atlas::Memory.forget_recalls
          Dataset.reload!
          result
        end
      end

      def self.caretakers(app)
        # Starts looking for cases the first time; ask again until ready
        app.get '/api/memory/caretakers' do
          queue = Caretakers.queue.look
          status = queue.status
          json(ready: queue.ready?, model: Caretakers.settings[:model],
               teams: Caretakers::Words::TEAMS.map { |slug, words| { slug:, **words, **status[slug] } })
        end

        app.post('/api/memory/look') { json(ready: Caretakers.queue.look(again: true).ready?) }

        app.get '/api/memory/cases/:team' do |slug|
          json(cases: Caretakers.cases(team_param(slug), integer_param(:offset, 0, 0..100_000), integer_param(:limit, 12, 1..60), data))
        end

        app.post '/api/memory/ask' do
          team, key = body_json.values_at('team', 'case')
          team_param(team)
          events do |send|
            proposal = Caretakers.proposals.ask(team, key.to_s, &send)
            proposal ? send.call(:proposal, proposal) : send.call(:undecided, {})
          rescue Caretakers::Proposals::Busy, Caretakers::Proposals::Gone => e
            send.call(:refusal, { error: e.message })
          end
        end
      end

      def self.proposals(app)
        app.get('/api/memory/proposals') { json(open: Caretakers.proposals.list('open'), applied: Caretakers.proposals.list('applied')) }
        app.post('/api/memory/proposals/:id/apply')   { |id| answered { reread(Caretakers.proposals.apply(id)) } }
        app.post('/api/memory/proposals/:id/dismiss') { |id| answered { Caretakers.proposals.dismiss(id) } }
        app.post('/api/memory/proposals/:id/undo')    { |id| answered { reread(Caretakers.proposals.undo(id)) } }
      end

      def self.health(app)
        app.get('/api/memory/health') { json(Health.report(again: params[:again] == '1')) }
        app.get('/api/memory/closeness') do
          queue = Caretakers.queue.look
          json(state: queue.status['consolidator'][:state], limit: Caretakers.settings.dig(:consolidator, :max_distance).to_f, distances: queue.distances.map { it.round(4) })
        end
        app.get('/api/memory/life') { json(timeline: Health::Life.timeline, heat: Health::Life.heat(data), **Health::Life.recalls(data)) }
        app.get('/api/memory/notes') { json(notes: Health::Notes.all(data)) }
        app.post('/api/memory/notes/:id/forget')  { |id| answered { { forgotten: Health::Notes.forget(id.to_i).tap { Atlas::Memory.forget_recalls } } } }
        app.post('/api/memory/notes/:id/restore') { |id| answered { { restored: Health::Notes.restore(id.to_i).tap { Atlas::Memory.forget_recalls } } } }
      end
    end
  end
end
