# frozen_string_literal: true

# HTM memory commands: search, remember, inspect and forget memories
#
#   htm recall "how do we store embeddings" --strategy hybrid --timeframe "last week"
#   htm remember "We chose PostgreSQL" --tags database:postgresql decision
#   htm show 42
#   htm timeline "where does Alice live"
#   htm first_mention "Alice moved to Berlin"
#   htm confirm 88 --evidence 91
#   htm forget 42 43            # soft delete; htm restore 42 43 brings them back
#   htm recall travel --entity "Alice Chen"

require_relative "group"
require_relative "memory_command"

class HTM
  # The memory commands at the root of the CLI (htm recall, htm remember,
  # ...): search, store, inspect and forget memories as a robot
  class CLI < Thor
    include MemoryCommand

    map "search" => :recall

    # htm remember's event-time options, passed on to HTM#remember
    EVENT_TIME_OPTIONS = %w[occurred_at occurred_until valid_from valid_until].freeze

    # Epistemic statuses (HTM::Epistemics::STATUSES; a literal, the CLI loads before HTM)
    STATUSES = %w[asserted extracted inferred hypothesis].freeze

    desc "recall QUERY...", "Search memory by meaning, keywords or both (alias: search)"
    long_desc <<~DESC, wrap: false
      Search long-term memory. QUERY is every argument joined by spaces, or
      stdin when it is omitted or "-". Found memories join the robot's working
      memory, as they do through the MCP server. An option the command does
      not have is an error; put -- before words that start with a dash
      (htm recall -- -5 degrees).

      --strategy: hybrid (default) combines vector similarity and full-text
      ranking; vector finds memories by meaning (needs embeddings); fulltext
      matches keywords and works without an LLM.

      --timeframe: natural language ("today", "last week", "few days ago",
      "last month"), an ISO8601 date (that whole day), an ISO8601 range
      "2026-01-01..2026-01-31" (through the end day), or "auto" to take
      it from the query
      ("what did we decide last week about postgres").

      --metadata key:value ...: only memories whose metadata contains every
      pair. Values that read as JSON (2, true, null) match that type.

      --time-axis: what --timeframe reads. event (default) is when the memory
      happened (a span overlapping the timeframe matches); recorded is when
      HTM stored it.

      --as-of TIME: only memories whose state was true at TIME (ISO8601 or
      natural language): valid from (or occurred) by then and not yet
      invalidated, e.g. what was true before a decision changed.

      --relevance ranks by a composite score (semantic, tag, recency, access);
      --boost TAG ... raises memories carrying those tags.

      --history follows each result with the states it replaced (superseded,
      merged or archived memories), each labelled with what changed and when.
      Those earlier states do not join working memory.

      --status STATUS ...: only memories known that way: asserted (stated
      directly), extracted (copied from a source: propositions, file
      chunks), inferred (concluded from other memories) or hypothesis.
      --status asserted extracted keeps direct evidence only.
      --min-confidence N keeps memories at least N confident (0 to 1; an
      unrated memory counts as 1).

      --entity NAME: only memories mentioning that entity (its name, an
      alias or its id; see `htm entities list`). Repeat it for several
      entities: memories mentioning any of them, or with --entity-match all
      every one. An unknown name matches nothing. --entity-type TYPE keeps
      memories mentioning an entity of that type (person, organization,
      ...; several as person,organization) and is where the names are
      looked up. A hybrid search also ranks up the memories about entities
      the query names.

      Examples:

        htm recall pgvector
        htm search "how are embeddings stored" -s vector -l 5 --full
        htm recall deployment -t "last week" -m environment:production
        htm recall "what did we decide last month about caching" -t auto
        htm recall deploys -t "last week" --time-axis recorded
        htm recall "where does Alice live" --as-of 2025-01-01
        htm recall "where does Alice live" --history
        htm recall "Alice" --status asserted extracted --min-confidence 0.8
        htm recall travel --entity "Alice Chen" --entity Globex --entity-match all
        htm recall "what moved" --entity-type location -t "last month"
        htm recall postgres --json | jq '.results[].id'
    DESC
    memory_options
    full_option
    limit_option 10
    option :strategy, aliases: "-s", default: "hybrid", enum: %w[hybrid vector fulltext], desc: "Search strategy"
    option :timeframe, aliases: "-t", desc: "Only memories from this time (see above)"
    option :metadata, aliases: "-m", type: :hash, banner: "KEY:VALUE ...", desc: "Only memories with this metadata"
    option :time_axis, default: "event", enum: %w[event recorded], desc: "Time --timeframe reads: when it happened or when it was stored"
    option :as_of, banner: "TIME", desc: "Only memories whose state was true at TIME"
    option :relevance, type: :boolean, desc: "Rank by composite relevance and show the score"
    option :boost, type: :array, banner: "TAG ...", desc: "Tags that raise relevance (with --relevance)"
    option :history, type: :boolean, desc: "Follow each result with the states it replaced"
    option :status, type: :array, banner: "STATUS ...", desc: "Only memories known this way (#{STATUSES.join(', ')})"
    option :min_confidence, type: :numeric, banner: "N", desc: "Only memories at least N confident (0-1)"
    option :entity, repeatable: true, banner: "NAME", desc: "Only memories mentioning this entity (repeat for several)"
    option :entity_match, default: "any", enum: %w[any all], desc: "With several --entity: any of them, or all"
    option :entity_type, banner: "TYPE", desc: "Only memories mentioning an entity of this type"
    def recall(*words)
      memory_console(:Search) do |console|
        console.recall(text_from(words), strategy: options[:strategy], limit: options[:limit],
                                         timeframe: options[:timeframe], metadata: metadata_option,
                                         query_tags: options[:boost], with_relevance: options[:relevance],
                                         time_axis: options[:time_axis], as_of: options[:as_of],
                                         include_history: options[:history] == true, status: options[:status],
                                         min_confidence: options[:min_confidence], **entity_filters)
      end
    end

    desc "remember [TEXT...]", "Store a memory (TEXT, or stdin when omitted or -)"
    long_desc <<~DESC, wrap: false
      Store TEXT in long-term memory and the robot's working memory. Its
      embedding and tags (and propositions, when enabled) are generated by
      the configured LLM before the command returns. An option the command
      does not have is an error; put -- before text that starts with a dash
      (htm remember -- -5 degrees outside).

      When it happened: --occurred-at TIME (ISO8601 or natural language),
      else a time the text states ("yesterday", "3 days ago", "March 3,
      2025"), else now. --occurred-until ends a span. --valid-from and
      --valid-until bound when a stated state was true.

      --supersedes ID ... replaces memories that are no longer true: each is
      retired (soft-deleted, its validity ended) in the same transaction and
      stays in the new memory's timeline. --reason says why; --transition
      says what kind of change it was: removed, restored or changed.

      How it is known: --status asserted (default: stated directly),
      extracted (copied from a source), inferred (concluded from other
      memories) or hypothesis (unconfirmed). --confidence N rates it from 0
      to 1. --evidence ID ... names the memories it rests on; each is linked
      and shown in recall and working-memory context. Confirm a hypothesis
      or inference later with `htm confirm`.

      --entities NAME:TYPE ... names the entities it mentions, each as the
      name, a colon and the type (person, organization, location, product,
      event, ...); quote one with spaces. They are linked whether or not
      entity.enabled is on; an unknown name becomes a new entity.

      Examples:

        htm remember "The API rate limit is 1000 requests a minute" -t api:rate-limiting
        htm remember "User prefers dark mode" -m category:preference priority:high
        git log -1 --format=%B | htm remember -t project:htm
        htm remember "Deployed v2 to production" --occurred-at 2026-03-03
        htm remember "Alice lives in Berlin" --valid-from 2025-06-01
        htm remember "Alice lives in Berlin" --supersedes 41 --reason "moved" --transition changed
        htm remember "Alice probably moved to Berlin" --status inferred --confidence 0.6 --evidence 12 15
        htm remember "Alice joined Globex" --entities "Alice Chen:person" Globex:organization
    DESC
    memory_options
    option :tags, aliases: "-t", type: :array, default: [], banner: "TAG ...", desc: "Tags to add (e.g. database:postgresql)"
    option :metadata, aliases: "-m", type: :hash, banner: "KEY:VALUE ...", desc: "Metadata to store"
    option :occurred_at, banner: "TIME", desc: "When it happened (default: a time the text states, else now)"
    option :occurred_until, banner: "TIME", desc: "When it stopped happening (for a span)"
    option :valid_from, banner: "TIME", desc: "When the stated state became true"
    option :valid_until, banner: "TIME", desc: "When the stated state stopped being true"
    option :supersedes, type: :array, banner: "ID ...", desc: "Memories this one replaces (kept in its timeline)"
    option :reason, banner: "TEXT", desc: "Why the superseded memories are wrong now"
    option :transition, enum: %w[removed restored changed], desc: "Kind of change (with --supersedes)"
    option :status, default: "asserted", enum: STATUSES, desc: "How it is known"
    option :confidence, type: :numeric, banner: "N", desc: "Confidence in it, 0 to 1"
    option :evidence, type: :array, banner: "ID ...", desc: "Memories it rests on"
    option :entities, type: :array, banner: "NAME:TYPE ...", desc: "Entities it mentions (e.g. \"Alice Chen:person\")"
    def remember(*words)
      supersedes = node_ids_option(:supersedes)
      evidence = node_ids_option(:evidence)
      memory_console(:Edit) do |console|
        console.remember(text_from(words), tags: options[:tags], metadata: metadata_option,
                                           supersedes:, reason: options[:reason], transition: options[:transition],
                                           status: options[:status], confidence: options[:confidence], evidence:,
                                           entities: HTM::Admin::EntityCommands.parse_known(options[:entities]),
                                           **options.slice(*EVENT_TIME_OPTIONS).transform_keys(&:to_sym))
      end
    end

    desc "confirm ID --evidence ID...", "Confirm a memory: mark it asserted on the strength of other memories"
    long_desc <<~DESC, wrap: false
      Upgrade an inferred memory or hypothesis (or an extracted fact) to
      asserted. Each --evidence memory is linked as confirming it, keeping
      the status it had before, so `htm show ID` explains the change.
      --confidence N sets its new confidence (0 to 1).

      Examples:

        htm confirm 88 --evidence 91 --reason "Alice said so herself"
        htm confirm 88 -e 91 92 --confidence 0.95
    DESC
    memory_options
    option :evidence, aliases: "-e", type: :array, required: true, banner: "ID ...", desc: "Memories that confirm it"
    option :reason, banner: "TEXT", desc: "Why the evidence settles it"
    option :confidence, type: :numeric, banner: "N", desc: "Its new confidence, 0 to 1"
    def confirm(id)
      evidence = Array(options[:evidence]).map { node_id(it) }
      memory_console(:Edit) do |console|
        console.confirm(node_id(id), evidence:, reason: options[:reason], confidence: options[:confidence])
      end
    end

    desc "first_mention QUERY...", "When was something first mentioned, and can memory establish it?"
    long_desc <<~DESC, wrap: false
      Search for QUERY (every argument joined by spaces, or stdin) and judge
      the matches. Direct evidence is a memory stated (asserted) or
      extracted from a source, with a known event time; inferred memories,
      hypotheses and memories whose date was read from their text are
      indirect. The first mention is established only when no indirect
      evidence points earlier than the earliest direct match; otherwise the
      earlier indirect matches are listed so you can see what is uncertain.

      Examples:

        htm first_mention "Alice moved to Berlin"
        htm first_mention rate limit -s hybrid -t "last year" --json
    DESC
    memory_options
    limit_option 50
    option :strategy, aliases: "-s", default: "fulltext", enum: %w[hybrid vector fulltext], desc: "Search strategy"
    option :timeframe, aliases: "-t", desc: "Only memories from this time (as for recall)"
    def first_mention(*words)
      memory_console(:Search) do |console|
        console.first_mention(text_from(words), strategy: options[:strategy], limit: options[:limit],
                                                timeframe: options[:timeframe])
      end
    end

    desc "show ID", "Show one memory in full: content, tags, entities, metadata, status, how it is known, links, timestamps, source"
    memory_options
    def show(id) = memory_console(:Search) { it.show(node_id(id)) }

    desc "timeline [QUERY...|ID]", "Show how a memory (or with --entity what is known of an entity) changed over time"
    long_desc <<~DESC, wrap: false
      Show the history of a memory: every state it went through (including
      superseded, merged and archived ones, which recall leaves out) and the
      change between each pair, with its kind (removed, restored, changed)
      and reason, oldest first.

      With a node ID (any state in the history, retired or not) shows that
      history. Otherwise QUERY (every argument joined by spaces, or stdin)
      is searched with --strategy and the histories of its top --limit
      matches are shown, one per distinct history.

      --entity NAME takes the place of QUERY: one history of the entity's
      latest 200 memories and the states they replaced, in time order.
      NAME is its name, an alias or its id (see `htm entities list`);
      --entity-type TYPE picks one when several types share the name.
      --strategy and --limit do not apply.

      Examples:

        htm timeline "where does Alice live"
        htm timeline 42
        htm timeline rate limit -s hybrid -l 3 --json
        htm timeline --entity "Alice Chen"
    DESC
    memory_options
    limit_option 5
    option :strategy, aliases: "-s", default: "fulltext", enum: %w[hybrid vector fulltext], desc: "Search strategy for QUERY"
    option :depth, type: :numeric, default: 25, desc: "Links to follow at most"
    option :entity, banner: "NAME", desc: "Show the history of the memories mentioning this entity instead"
    option :entity_type, banner: "TYPE", desc: "The entity's type, when several types share the name"
    def timeline(*words)
      memory_console(:Search) do |console|
        depth = options[:depth].to_i
        next console.entity_timeline(options[:entity], type: options[:entity_type], depth:) if entity_alone?(words)

        console.timeline(text_from(words), strategy: options[:strategy], limit: options[:limit], depth:)
      end
    end

    desc "forget [ID...]", "Forget memories by ID, with --matching by text, or with --entity all that mention an entity"
    long_desc <<~DESC, wrap: false
      Soft delete memories: they disappear from searches and `htm restore ID`
      brings them back. --permanent deletes them for good (asks first unless
      --yes). Name the memories by their IDs, with --matching TEXT or with
      --entity NAME: one of the three, never two together.

      --entity NAME forgets every memory mentioning that entity (its name,
      an alias or its id; --entity-type TYPE picks one when several types
      share the name). It shows how many memories that is and asks first
      unless --yes. It is a soft delete: `htm restore ID` brings each
      memory back, `htm deleted` lists them, and `htm purge` later removes
      them for good. The entity itself stays known, mentioned by nothing.
      `htm entities report NAME` shows beforehand what would go.

      Examples:

        htm forget 42 43
        htm forget --matching "test data"
        htm forget 42 --permanent --yes
        htm forget --entity "Alice Chen"
    DESC
    memory_options
    yes_option
    option :matching, banner: "TEXT", desc: "Forget every memory whose content contains TEXT (case-insensitive)"
    option :permanent, type: :boolean, desc: "Delete for good instead of soft deleting"
    option :entity, banner: "NAME", desc: "Forget every memory mentioning this entity (soft delete; asks first)"
    option :entity_type, banner: "TYPE", desc: "The entity's type, when several types share the name"
    def forget(*ids)
      permanent = options[:permanent]
      text = options[:matching]
      memory_console(:Edit) do |console|
        one_selector!(ids)
        next console.forget_entity(soft_entity, type: options[:entity_type]) if options[:entity]

        text ? console.forget_matching(text, permanent:) : console.forget(node_ids(ids), permanent:)
      end
    end

    desc "restore ID...", "Restore soft-deleted memories"
    memory_options
    def restore(*ids) = memory_console(:Edit) { it.restore(node_ids(ids)) }

    desc "deleted", "List soft-deleted memories, newest deletions first"
    memory_options
    full_option
    limit_option 20
    def deleted = memory_console(:Edit) { it.deleted(limit: options[:limit]) }

    desc "purge", "Permanently delete memories soft-deleted more than --days ago (asks first)"
    memory_options
    yes_option
    option :days, type: :numeric, default: 30, desc: "Purge memories soft-deleted more than this many days ago"
    option :before, banner: "TIME", desc: "Purge memories soft-deleted before this ISO8601 time (overrides --days)"
    def purge
      memory_console(:Edit) do |console|
        console.purge(HTM::Admin::MemoryCommands.cutoff(days: options[:days], before: options[:before]))
      end
    end

    desc "tag ID TAG...", "Add tags to a memory (a:b:c also adds a and a:b)"
    memory_options
    def tag(id, *tags) = memory_console(:Edit) { it.tag(node_id(id), tags) }

    desc "untag ID TAG", "Remove one tag from a memory"
    memory_options
    def untag(id, tag) = memory_console(:Edit) { it.untag(node_id(id), tag) }

    desc "related ID", "Memories linked to one by similar embeddings or shared entities, strongest link first"
    memory_options
    full_option
    limit_option 10
    option :min_weight, type: :numeric, default: 0.0, desc: "Minimum link weight, 0.0-1.0"
    def related(id)
      memory_console(:Search) { it.related(node_id(id), limit: options[:limit], min_weight: options[:min_weight]) }
    end

    desc "propositions [TEXT...]", "Break text (or stdin) into atomic factual propositions with the LLM"
    memory_options
    option :remember, type: :boolean, desc: "Store each proposition as a memory"
    def propositions(*words)
      memory_console(:Search) do |console|
        text = text_from(words)
        options[:remember] ? console.remember_propositions(text) : console.propositions(text)
      end
    end

    desc "stats", "Memory statistics: nodes, enrichment coverage, tags, robots, files, relationships, entities"
    memory_options
    def stats = memory_console(:Search, &:stats)

    private

    # recall's entity filters, as HTM#recall names them
    def entity_filters
      { entities: options[:entity], entity_match: options[:entity_match], entity_type: options[:entity_type] }
    end

    # Whether timeline is asked about --entity
    #
    # @raise [HTM::Admin::Error] when a QUERY comes with it
    def entity_alone?(words)
      return false unless options[:entity]
      return true if words.empty?

      raise HTM::Admin::Error, "Error: give a QUERY or --entity, not both"
    end

    # Checks that forget is told which memories one way only
    #
    # @raise [HTM::Admin::Error] for two or three of IDs, --matching and --entity
    def one_selector!(ids)
      return if [ids.any?, options[:matching], options[:entity]].count { it } < 2

      raise HTM::Admin::Error, "Error: give node IDs, --matching TEXT or --entity NAME, not several of them"
    end

    # forget --entity's entity; refuses --permanent, which an entity's memories never get in one step
    #
    # @raise [HTM::Admin::Error]
    def soft_entity
      return options[:entity] unless options[:permanent]

      raise HTM::Admin::Error, "Error: --entity soft deletes only; remove the memories for good later with `htm purge`"
    end
  end
end
