# Module HTM::LongTermMemory::SearchExplanation <a id="module-HTM-LongTermMemory-SearchExplanation"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/long_term_memory/search_explanation.rb |

Why a search returned a row: the 'explain' hash of recall(explain: true)

Each explained row gains

    'explain' => {
      'strategy'    => 'hybrid',            # the search that ran: 'hybrid', 'vector' or 'fulltext'
      'searches'    => {                    # one entry for each search that found the node
        'fulltext' => { 'rank' => 3, 'score' => 1.06, 'score_name' => 'text_rank', 'rrf_term' => 0.0159 },
        'tags'     => { 'rank' => 1, 'score' => 2, 'score_name' => 'tag_match_count',
                        'matched_tags' => ['database:postgresql'], 'rrf_term' => 0.0164 }
      },
      'rrf_score'   => 0.0323,              # the fused score; nil when one search ran alone
      'adjustments' => []                   # what changed the order after the search, in the order applied
    }

'rank' is the node's 1-based rank in that search and 'score' the raw score the
search ranked it on, named by 'score_name'. A score that is a list (the tags a
node matched) counts as its size and is kept under its own name. 'rrf_term' is
what the search added to the RRF score, 1 / (RRF_K + rank); a search that ran
alone has none.

'adjustments' holds one { 'stage' => name, 'score' => value } for each stage
that scored the row again after the search. Relevance scoring (with_relevance)
is the only such stage today.

The hybrid entries are built from HybridSearch::RrfSql::SOURCES, so a search
added there is explained without a change here.

Nothing here queries the database or changes a row it is given: the rows of a
cached search stay as they were cached.

A search asks SearchExplanation.for(explain) for what to do with its rows:
this module when explain is true, otherwise Unexplained, which answers the
same calls by handing the rows back.

## Constants
### `BY_OPTION` <a id="constant-BY_OPTION"></a> <a id="BY_OPTION-constant"></a>
What explains a search's rows, by the search's explain: value

### `SINGLE_SCORES` <a id="constant-SINGLE_SCORES"></a> <a id="SINGLE_SCORES-constant"></a>
For a search that ran alone: the row column holding its raw score, and the
score's name

## Public Class Methods
### `adjusted(rows, stage, score_key)` <a id="method-c-adjusted"></a> <a id="adjusted-class_method"></a>
Record a stage that scored the rows again after the search
- **`@param`** `rows` [Array<Hash>] rows, explained or not
- **`@param`** `stage` [String] name of the stage
- **`@param`** `score_key` [String] the row column holding the stage's score
- **`@return`** [Array<Hash>] the rows, the explained ones copied with the
stage appended to their adjustments

### `build(strategy, searches, rrf_score = nil)` <a id="method-c-build"></a> <a id="build-class_method"></a>
- **`@param`** `strategy` [String] the search that ran
- **`@param`** `searches` [Hash{String => Hash}] the entry of each search that found the node
- **`@param`** `rrf_score` [Float, nil] the fused score, for hybrid search
- **`@return`** [Hash] the 'explain' hash, with no adjustments yet

### `candidates(rows)` <a id="method-c-candidates"></a> <a id="candidates-class_method"></a>
Explain the rows of one search that is known only by its rows: the candidates
of search_with_relevance, which come from vector search, full-text search or
neither
- **`@param`** `rows` [Array<Hash>] the rows of one search, best first
- **`@return`** [Array<Hash>] copies of the rows, each with 'explain' (see .single)

### `for(explain)` <a id="method-c-for"></a> <a id="for-class_method"></a>
- **`@param`** `explain` [Object] a search's explain: option
- **`@return`** [Module] SearchExplanation for true, otherwise Unexplained

### `hybrid(rows, sources: HybridSearch::RrfSql::SOURCES)` <a id="method-c-hybrid"></a> <a id="hybrid-class_method"></a>
- **`@param`** `rows` [Array<Hash>] hybrid search rows (see HybridSearch::RrfRows.normalize)
- **`@param`** `sources` [Hash{Symbol => HybridSearch::RrfSql::Source}] the searches hybrid search fuses
- **`@return`** [Array<Hash>] copies of the rows, each with 'explain'

### `hybrid_search(row, source)` <a id="method-c-hybrid_search"></a> <a id="hybrid_search-class_method"></a>
- **`@param`** `row` [Hash] hybrid search row the source ranked
- **`@param`** `source` [HybridSearch::RrfSql::Source]
- **`@return`** [Hash] 'rank', 'score', 'score_name', the score's list if it has one, 'rrf_term'

### `hybrid_searches(row, sources)` <a id="method-c-hybrid_searches"></a> <a id="hybrid_searches-class_method"></a>
- **`@param`** `row` [Hash] hybrid search row
- **`@param`** `sources` [Hash{Symbol => HybridSearch::RrfSql::Source}]
- **`@return`** [Hash{String => Hash}] source name => its entry, for the sources that ranked the row

### `raw_score(value, source)` <a id="method-c-raw_score"></a> <a id="raw_score-class_method"></a>
- **`@param`** `value` [Numeric, Array, nil] what the source's ranked CTE carries for the row
- **`@param`** `source` [HybridSearch::RrfSql::Source]
- **`@return`** [Hash] 'score' and 'score_name'; a list scores as its size and is kept under its column name

### `single(rows, strategy)` <a id="method-c-single"></a> <a id="single-class_method"></a>
- **`@param`** `rows` [Array<Hash>] the rows of one search, best first
- **`@param`** `strategy` [String, Symbol] 'vector' or 'fulltext'; anything else
is no search (rows chosen by time), explained with no searches
- **`@return`** [Array<Hash>] copies of the rows, each with 'explain'

### `single_search(row, strategy, rank)` <a id="method-c-single_search"></a> <a id="single_search-class_method"></a>
- **`@param`** `row` [Hash] a row of the search
- **`@param`** `strategy` [String] 'vector' or 'fulltext'
- **`@param`** `rank` [Integer] the row's 1-based position in the search's results
- **`@return`** [Hash{String => Hash}] the one search's entry; {} for a strategy that is no search

### `strategy_of(row)` <a id="method-c-strategy_of"></a> <a id="strategy_of-class_method"></a>
- **`@param`** `row` [Hash] a search row
- **`@return`** [String] the search whose score column the row carries:
'vector' or 'fulltext'; 'recent' for a row with neither (chosen by time)
