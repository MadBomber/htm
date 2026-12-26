# frozen_string_literal: true

require_relative '../knowledge'

module Atlas
  module Routes
    # The knowledge graph's endpoints. Each turns params into a call on the
    # graph Atlas::Knowledge builds once per dataset, and the result into JSON.
    module Knowledge
      def self.registered(app)
        app.helpers do
          # @return [Array<Hash>] entity types with how many entities each has
          def entity_type_counts
            data.entities.group_by(&:type).map { |type, list| { type:, entities: list.size } }.sort_by { -it[:entities] }
          end

          # A relation with the names of its subject and object filled in.
          def with_names(relation)
            relation.merge(subject_name: data.entity(relation[:subject])&.name,
                           subject_type: data.entity(relation[:subject])&.type,
                           object_name: data.entity(relation[:object])&.name,
                           object_type: data.entity(relation[:object])&.type)
          end
        end

        app.get('/api/knowledge/meta') do
          graph = Atlas::Knowledge.for(data)
          json(predicates: graph.predicates, precision: graph.precision, types: entity_type_counts)
        end

        app.get('/api/knowledge/graph') do
          graph = Atlas::Knowledge.for(data)
          json(graph.view(predicate: params['predicate'].then { it unless it.to_s.empty? },
                          min_evidence: integer_param('min_evidence', 1, 1..50),
                          untyped: params['untyped'] != 'false',
                          limit: integer_param('limit', 220, 20..600)))
        end

        app.get('/api/knowledge/relations') do
          graph = Atlas::Knowledge.for(data)
          want = params['predicate'].then { it unless it.to_s.empty? }
          rels = graph.relations
          rels = rels.select { it[:predicate] == want } if want
          json(relations: rels.first(integer_param('limit', 500, 1..4000)).map { with_names(it) },
               total: rels.size)
        end

        app.get('/api/knowledge/leads') { json(leads: Atlas::Knowledge.for(data).leads) }

        app.get('/api/knowledge/ego') do
          graph = Atlas::Knowledge.for(data)
          result = graph.ego(integer_param('entity', 0, 0..2_000_000))
          result ? json(result) : refuse(404, 'There is no such entity in the graph.')
        end

        app.get('/api/knowledge/edge') do
          graph = Atlas::Knowledge.for(data)
          subject = integer_param('subject', 0, 0..2_000_000)
          object  = integer_param('object', 0, 0..2_000_000)
          if params['predicate'].to_s.empty?
            json(graph.cooccurrence_evidence(subject, object))
          else
            json(graph.evidence(subject, params['predicate'], object))
          end
        end

        app.get('/api/knowledge/matrix') do
          graph = Atlas::Knowledge.for(data)
          json(graph.matrix(params['rows'] || 'chemical', params['cols'] || 'disease',
                            n: integer_param('n', 14, 4..30)))
        end
      end
    end
  end
end
