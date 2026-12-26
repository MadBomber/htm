# frozen_string_literal: true

require_relative '../observatory'

module Atlas
  module Routes
    # The charts. All take the same filters: from and to (years), topic, type
    # (of an entity).
    module Observatory
      module Helpers
        # @return [Atlas::Observatory] the slice that the parameters ask for
        def observatory
          number = ->(name) { Integer(params[name], exception: false) if params[name] }
          Atlas::Observatory.new(data, from: number.(:from), to: number.(:to), topic: number.(:topic),
                                       type: params[:type].to_s.then { it unless it.empty? })
        end
      end

      def self.registered(app)
        app.helpers Helpers
        app.get('/api/observatory/charts') { json(observatory.charts) }

        # Apart from the others: the first one after a start works out the map
        app.get('/api/observatory/meaning') { json(observatory.meaning(Atlas::Observatory.field(data))) }
      end
    end
  end
end
