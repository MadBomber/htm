# frozen_string_literal: true

class HTM
  class LongTermMemory
    # One page of a search that ranks nodes. With filters.distinct it is a page
    # of documents: a DocumentPage.
    #
    # @!attribute filters [HTM::SearchFilters]
    # @!attribute order [Array<String>] columns of the search's rows it is ordered by, all highest first
    # @!attribute scores [Array<String>] columns its rows have after those of the node (NODE_COLUMNS)
    # @!attribute limit [Integer] rows on the page
    # @!attribute offset [Integer] rows before the page
    RankedPage = Data.define(:filters, :order, :scores, :limit, :offset) do
      # @param filters [HTM::SearchFilters]
      # @return [RankedPage] a DocumentPage when the filters name a document key
      def self.for(filters:, **) = (filters.distinct ? DocumentPage : self).new(filters:, **)

      # @yieldparam count [Integer] nodes to find
      # @yieldparam skipped [Integer] nodes to skip before them
      # @yieldreturn [Sequel::Dataset] the search for them, best first
      # @return [Array<Hash>] the rows, with string keys
      def rows = yield(limit, offset).all.map { it.transform_keys(&:to_s) }

      # The LIMIT of a search that scores every match whatever its limit
      #
      # @param count [Integer] nodes to find
      # @return [Integer, String] SQL LIMIT of its rows
      def kept(count) = count

      # @return [String] one more SELECT column of a table of nodes, for #short_sql
      def document_column = ''

      # @param table [String] matches of a search, with #document_column
      # @param count [Integer] nodes to find
      # @return [String] SQL condition: they do not fill the page, so worse matches are needed too
      def short_sql(table, count) = "(SELECT count(*) FROM #{table}) < #{count}"
    end

    # What every search gives of a node, in this order
    RankedPage::NODE_COLUMNS = %w[id content access_count restated_count created_at occurred_at token_count].freeze

    # One page of the documents a search finds, each as the best of its nodes
    #
    # How many nodes hold a page of documents is not known before they are
    # read. So the search is run for a window of its best nodes, several times
    # as many as there are documents to find, and again for a larger one while
    # it gives too few documents and has more nodes.
    #
    # This needs a search whose larger window only adds nodes below those of a
    # smaller one. Then the documents keep their places, and no document is on
    # two pages or on none.
    class DocumentPage < RankedPage
      # Nodes looked at for each document to find, at first
      SPREAD = 10

      # How much larger than expected the next window is
      MARGIN = 1.5

      # How many times larger than the last the next window is, at least and at most
      GROWTH = [2, 10].freeze

      # @yield see RankedPage#rows
      # @return [Array<Hash>] the best node of each document on the page, with string keys
      def rows(&)
        window = wanted * SPREAD
        loop do
          found = HTM.db.fetch(documents_sql(yield(window, 0).sql)).all
          nodes, documents = found.first.values_at(:seen_nodes, :seen_documents)
          return page_rows(found) if documents >= wanted || nodes < window

          window = wider(window, nodes:, documents:)
        end
      end

      # @param found [Array<Hash>] rows of #documents_sql
      # @return [Array<Hash>] those of nodes, without the counts, with string keys
      def page_rows(found)
        found.select { it[:id] }.map { it.except(:seen_nodes, :seen_documents).transform_keys(&:to_s) }
      end

      # Documents are picked from all matches, as a second search would score
      # them again.
      #
      # @return [String]
      def kept(_count) = 'ALL'

      # @return [String]
      def document_column = ", #{filters.distinct.text_sql} AS document"

      # @return [String]
      def short_sql(table, _count) = "(SELECT count(DISTINCT document) FROM #{table}) < #{wanted}"

      # @return [Integer] documents up to the end of the page
      def wanted = limit + offset

      # The next window after one that was too small: what the page needs at
      # the number of nodes seen for each document, and some more. That number
      # is high when a long document comes first, hence the upper bound.
      #
      # @param window [Integer] the last one
      # @param nodes [Integer] nodes the search gave for it; can be more than it asked for (see #kept)
      # @param documents [Integer] documents those are of
      # @return [Integer]
      def wider(window, nodes:, documents:)
        expected = wanted * MARGIN * nodes / documents
        expected.ceil.clamp(*GROWTH.map { it * [window, nodes].max })
      end

      # The page of documents, and beside each row how many nodes and documents
      # the search gave. A page past the end is one row of those counts alone.
      # Only what ranks the nodes is kept of a window; the text is read for the
      # rows on the page.
      #
      # @param search [String] SQL of the search for nodes
      # @return [String]
      def documents_sql(search)
        <<~SQL
          WITH ranked AS MATERIALIZED (
            SELECT #{columns_sql('found', order | scores)}, #{filters.distinct.text_sql('n')} AS document
            FROM (#{search}) found JOIN nodes n ON n.id = found.id
          ),
          best AS MATERIALIZED (SELECT DISTINCT ON (document) * FROM ranked ORDER BY document, #{order_sql('ranked')}),
          page AS (SELECT * FROM best ORDER BY #{order_sql('best')} LIMIT #{limit} OFFSET #{offset})
          SELECT #{[columns_sql('n', NODE_COLUMNS), *scores.map { "page.#{it}" }].join(', ')}, seen.*
          FROM (SELECT (SELECT count(*) FROM ranked) AS seen_nodes, (SELECT count(*) FROM best) AS seen_documents) seen
          LEFT JOIN (page JOIN nodes n ON n.id = page.id) ON TRUE
          ORDER BY #{order_sql('page')}
        SQL
      end

      # @param table [String]
      # @param names [Array<String>]
      # @return [String] SELECT list
      def columns_sql(table, names) = names.map { "#{table}.#{it}" }.join(', ')

      # @param table [String]
      # @return [String] ORDER BY list, best first
      def order_sql(table) = order.map { "#{table}.#{it} DESC" }.join(', ')
    end
  end
end
