# frozen_string_literal: true

require_relative '../overview'

module Atlas
  module Routes
    # The landing view: one request brings all it draws
    module Overview
      def self.registered(app)
        app.get('/api/overview') { json(Atlas::Overview.build(data)) }
      end
    end
  end
end
