# frozen_string_literal: true

require_relative '../reader'

module Atlas
  module Routes
    # One thing, for the drawer
    module Reader
      KINDS = { 'articles' => :article, 'propositions' => :proposition, 'entities' => :entity, 'tags' => :tag, 'topics' => :topic }.freeze

      def self.registered(app)
        KINDS.each do |plural, kind|
          app.get("/api/#{plural}/:id") do |id|
            number = Integer(id, 10, exception: false) or refuse(404, "There is no #{kind} #{id}.")
            json(Atlas::Reader.new(data).public_send(kind, number) || refuse(404, "There is no #{kind} #{id} in this memory."))
          end
        end
      end
    end
  end
end
