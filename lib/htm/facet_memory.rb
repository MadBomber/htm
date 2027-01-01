# frozen_string_literal: true

class HTM
  # Narrowing a search step by step: how many memories match, and how the
  # matches spread over tags, metadata values, entities and time. Mixed into
  # HTM; relies on the host's @long_term_memory.
  #
  # Looking is not remembering: working memory, access counts, the robot's
  # activity and the recall log stay as they are. No model reads the query;
  # strategy: :vector and :hybrid embed it, unless sources: leaves out :vector.
  module FacetMemory
    # The options of HTM#recall that decide what matches, and what embeds the topic
    MATCH_OPTIONS = (RecallQuery::FILTERS + %i[strategy sources time_axis entity_match tag_match now namespace embedding_service]).freeze

    # How many memories a search matches in all
    #
    # @param topic [String, nil] what to search for; nil or blank counts every memory the filters keep
    # @param matching [Hash] see #facets
    # @return [Integer] the total #facets gives (which also says whether it is exact)
    # @raise [ValidationError, ArgumentError] as for #facets
    #
    # @example
    #   htm.count("amyloid", tags: ["mesh:diseases"])   # => 159
    #   htm.count                                       # => 32784, everything in the namespace
    #   htm.count("amyloid", distinct: "document_id")    # => 57, documents stored as several memories
    #
    def count(topic = nil, **matching) = facets(topic, **matching)[:total]

    # Count the memories a search matches, in all and by value
    #
    # The counts are over every match, not the rows a recall returns, and each
    # is the total of the same search narrowed to that value.
    #
    # What matches, by strategy:
    # - :fulltext (default): the memories holding all the words of the topic. Recall may list
    #   fuzzy matches below them ('match_type' => 'trigram'), which are not counted.
    # - :vector: those at least min_similarity close to it, at most 1,000
    # - :hybrid: either of those, or a mention of an entity the topic names
    # - no topic: every memory the filters keep
    #
    # With distinct: "document_id", a top-level metadata key, documents stored as several memories are
    # counted instead: the total and every count are numbers of different values of that key among the
    # matches. Memories without it are left out, as #recall(distinct:) leaves them out.
    #
    # @param topic [String, nil] what to search for; nil or blank for the filters alone, which may be none
    # @param by [Hash] what to count by, any of:
    #   - tags: true, or { under: "mesh", depth: 1, limit: 20 }: the stored tags below under:, or with
    #     depth: the paths exactly that many levels below it. A memory counts for a tag and all above it.
    #   - metadata: a key, a list of keys, or { "journal" => { limit: 50 } }. The values keep their
    #     JSON type; a list counts for each of its values.
    #   - entity_type: true
    #   - entities: true, or { type: :gene, limit: 20 } for the names a gene has
    #   - time: :year, :month or :day, or { by: :year, zone: "UTC" } (default zone: Ruby's, in which
    #     timeframe: is read too), on the time_axis
    #   limit: is the number of values, the most frequent ones (default 20, at most 1000; for time all)
    # @param except [Symbol, Array<Symbol>] facets counted as if the filter on the same thing were off, so
    #   the values not chosen keep their counts (for metadata, each key without its own filter)
    # @param ids [Boolean] list the ids of the matches, latest first, at most 1,000; with distinct: the
    #   values that tell the documents apart, best match first
    # @param matching [Hash] options of #recall that decide what matches (MATCH_OPTIONS), and
    #   min_similarity: (0.0 to 1.0, default 0.7), what a vector match needs. Also embedding_service:, which
    #   embeds the topic in place of HTM: one that has its vector already spares the call of the model
    # @return [Hash] total:, total_is: (:exact, or :capped when the vector search left close memories out,
    #   of which it takes at most 1,000; the total is then a minimum),
    #   capped: (the names of the facets whose counts are minimums for that reason), ids: when asked
    #   for, and a Hash of value => count for each facet in by:
    # @raise [ValidationError] for an invalid option value
    # @raise [ArgumentError] for an option that does not decide what matches
    #
    # @example
    #   htm.facets("amyloid", tags: ["mesh:diseases"],
    #              by: { tags: { under: "mesh", limit: 20 }, metadata: %w[journal kind], entity_type: true,
    #                    entities: { type: :gene, limit: 20 }, time: :year })
    #   # => { total: 159, total_is: :exact, capped: [],
    #   #      tags: { "mesh:diseases:dementia" => 41 },
    #   #      metadata: { "journal" => { "Cell Rep" => 12 }, "kind" => { "review" => 30 } },
    #   #      entity_type: { "gene" => 88 }, entities: { "APP" => 70 }, time: { 2024 => 31, 2025 => 44 } }
    #
    def facets(topic = nil, by: {}, except: [], ids: false, **matching)
      FacetRequest.build(topic, matching, by:, except:, ids:).answer(@long_term_memory)
    end
  end

  # What HTM#facets was asked, checked
  #
  # @!attribute query [RecallQuery] the topic and the options that decide what matches
  # @!attribute closeness [Hash] min_similarity:, when it was given
  # @!attribute counting [Hash] facets:, except: and ids: for LongTermMemory#count_facets
  FacetRequest = Data.define(:query, :closeness, :counting) do
    # @param topic [String, nil]
    # @param options [Hash] what matches: FacetMemory::MATCH_OPTIONS and min_similarity:
    # @return [FacetRequest]
    # @raise [ValidationError, ArgumentError] see HTM#facets
    def self.build(topic, options, by:, except:, ids:)
      closeness = options.slice(:min_similarity).compact
      options   = options.except(:min_similarity)
      unknown   = options.keys - FacetMemory::MATCH_OPTIONS
      raise ArgumentError, "unknown matching option(s): #{unknown.join(', ')}" if unknown.any?

      reader = HTM::LongTermMemory::Facets::Reader
      new(query: RecallQuery.build(topic, **options),
          closeness: closeness.to_h { |name, value| [name, HTM::Epistemics.confidence!(value, name.to_s)] },
          counting: { facets: reader.facets(by), except: reader.names!(except, 'except'), ids: InputValidator.boolean!(ids, 'ids') })
    end

    # @return [HTM::LongTermMemory::Matching]
    def matching
      text, filters = query.scoped_filters
      HTM::LongTermMemory::Matching.new(query: text, strategy: query.strategy, sources: query.sources, filters:, **closeness)
    end

    # @param long_term_memory [HTM::LongTermMemory]
    # @return [Hash] see HTM#facets
    def answer(long_term_memory)
      query.in_scope { long_term_memory.count_facets(matching, embedding_service: query.embedding_service, **counting) }
    end
  end
end
