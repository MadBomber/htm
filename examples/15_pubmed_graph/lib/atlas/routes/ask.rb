# frozen_string_literal: true

require_relative '../crew'

module Atlas
  module Routes
    # The crew of robots that answers questions
    module Ask
      # Whoever was listening is gone
      GONE = [IOError, SystemCallError, (Puma::ConnectionError if defined?(Puma::ConnectionError))].compact.freeze

      # In place of the events helper: the run goes on when a reader leaves, but
      # the server's thread must not wait with it. A comment is written in every
      # silence, which fails once the connection is closed.
      module Streams
        # @param run [Crew::Run]
        def stream_run(run)
          content_type 'text/event-stream'
          headers 'Cache-Control' => 'no-cache', 'X-Accel-Buffering' => 'no'
          stream do |out|
            run.follow { |name, payload| out << (name == :beat ? ": still here\n\n" : "event: #{name}\ndata: #{JSON.generate(payload)}\n\n") }
            out << "event: done\ndata: {}\n\n"
          rescue *GONE
            nil
          end
        end
      end

      def self.registered(app)
        app.helpers Streams

        # Events: start, robot, plan, tool, tool_result, earlier, evidence, chart, delta, answer, page
        app.post '/api/ask' do
          given = body_json
          run = begin
            Crew.ask(given['question'], after: given['after'], data:)
          rescue Crew::Refused => e
            refuse 400, e.message
          rescue Crew::Busy => e
            refuse 409, e.message
          end
          stream_run(run)
        end

        # The run that is going on, from its first event on
        app.post '/api/ask/follow' do
          run = Crew.current or refuse(404, 'The crew is not working on anything.')
          stream_run(run)
        end

        app.post('/api/ask/stop') { json(stopped: !Crew.current&.stop!.nil?) }
        app.get('/api/ask/current') { json(Crew.current&.then { { id: it.id, question: it.question } } || {}) }

        # robot_lab-audit's log, for the Memory view
        app.get('/api/ask/runs') { json(Crew::RunLog.runs(limit: integer_param('limit', 30, 1..200), pages: Crew.pages.list(limit: 200))) }

        app.get('/api/ask/pages') { json(Crew.pages.list.map { it.except(:run_id, :crew) }) }
        app.get('/api/ask/pages/:id') { json(Crew.pages.find(params['id']) || refuse(404, 'This page is not there any more.')) }
        app.delete('/api/ask/pages/:id') { json(removed: Crew.remove(params['id'])) }

        app.post '/api/ask/pages/:id/keep' do
          page = Crew.pages.find(params['id']) || refuse(404, 'This page is not there any more.')
          json(kept: Crew.keep(page, keep: body_json.fetch('keep', true) == true)[:kept])
        rescue Crew::Refused => e
          refuse 400, e.message
        end
      end
    end
  end
end
