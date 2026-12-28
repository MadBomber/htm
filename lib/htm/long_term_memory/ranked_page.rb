# frozen_string_literal: true

class HTM
  class LongTermMemory
    # One page of a search that ranks nodes: of its nodes, or with
    # filters.distinct of its documents, each as the best of its nodes
    #
    # How many nodes hold a page of documents is not known before they are
    # read. So the search is run for a window of its best nodes, several times
    # as many as there are documents to find, and again for a larger one while
    # it gives too few documents and has more nodes. A larger window only adds
    # nodes below the ones before, so the documents keep their places and no
    # document is on two pages or on none.
    #
    # @!attribute filters [HTM::SearchFilters]
    # @!attribute order [Array<String>] columns of the search's rows it is ordered by, all highest first
    # @!attribute limit [Integer] rows on the page
    # @!attribute offset [Integer] rows before the page
    RankedPage = Data.define(:filters, :order, :limit, :offset) do
      # @yieldparam count [Integer] nodes to find
      # @yieldparam skipped [Integer] nodes to skip before them
      # @yieldreturn [Sequel::Dataset] the search for them, best first
      # @return [Array<Hash>] the rows, with string keys
      def rows(&)
        found = filters.distinct ? documents(&) : yield(limit, offset).all
        found.map { it.transform_keys(&:to_s) }
      end

      # For a search that scores every match whatever its limit: documents are
      # picked from all of them, as a second search would score them again.
      #
      # @param count [Integer] nodes to find
      # @return [Integer, String] SQL LIMIT of its rows
      def kept(count) = filters.distinct ? 'ALL' : count

      # @yield see #rows
      # @return [Array<Hash>] the best node of each document on the page
      def documents
        wanted = limit + offset
        window = wanted * RankedPage::SPREAD
        loop do
          found = HTM.db.fetch(documents_sql(yield(window, 0).sql)).all
          nodes, documents = found.first.values_at(:seen_nodes, :seen_documents)
          return found.select { it[:id] }.map { it.except(:seen_nodes, :seen_documents) } if documents >= wanted || nodes < window

          window *= RankedPage::GROWTH
        end
      end

      # The page of documents, and beside each row how many nodes and documents
      # the search gave. A page past the end is one row of those counts alone.
      #
      # @param search [String] SQL of the search for nodes
      # @return [String]
      def documents_sql(search)
        document = filters.distinct.text_sql('n')
        <<~SQL
          WITH ranked AS MATERIALIZED (#{search}),
          best AS MATERIALIZED (
            SELECT DISTINCT ON (#{document}) ranked.*
            FROM ranked JOIN nodes n ON n.id = ranked.id
            ORDER BY #{document}, #{order_sql('ranked')}
          ),
          page AS (SELECT * FROM best ORDER BY #{order_sql('best')} LIMIT #{limit} OFFSET #{offset})
          SELECT page.*, seen.*
          FROM (SELECT (SELECT count(*) FROM ranked) AS seen_nodes, (SELECT count(*) FROM best) AS seen_documents) seen
          LEFT JOIN page ON TRUE
          ORDER BY #{order_sql('page')}
        SQL
      end

      # @param table [String]
      # @return [String] ORDER BY list, best first
      def order_sql(table) = order.map { "#{table}.#{it} DESC" }.join(', ')
    end

    # Nodes looked at for each document to find, at first
    RankedPage::SPREAD = 10

    # How many times larger the next window is when one was too small
    RankedPage::GROWTH = 4
  end
end
