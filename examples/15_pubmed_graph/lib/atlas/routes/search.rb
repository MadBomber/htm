# frozen_string_literal: true

require_relative '../search'

module Atlas
  module Routes
    # HTM's searches, side by side
    module Search
      def self.registered(app)
        app.get('/api/search/choices') { json(Atlas::Search.choices(data)) }

        # Events: "plan", then a "column" for each strategy as soon as it is there
        app.post '/api/search' do
          search = begin
            Atlas::Search.new(body_json, data)
          rescue Atlas::Search::Refused => e
            refuse 400, e.message
          end
          events do |send|
            send.call(:plan, search.plan)
            Atlas::Search::STRATEGIES.each { send.call(:column, search.column(it)) }
          end
        end
      end
    end
  end
end
