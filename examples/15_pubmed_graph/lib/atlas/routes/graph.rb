# frozen_string_literal: true

require_relative '../export'

module Atlas
  module Routes
    # Every point and line, and the same as a page to take away
    module Graph
      def self.registered(app)
        app.get('/api/graph') { json(Export.columns(data.graph)) }

        # An attachment: the page has its script in it, which the policy of this
        # site does not let run
        app.get '/export/graph.html' do
          content_type :html
          attachment Export::FILE_NAME
          Export.page(data.graph, database: HTM.config.actual_database_name)
        end
      end
    end
  end
end
