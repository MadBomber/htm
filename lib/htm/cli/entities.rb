# frozen_string_literal: true

# HTM entity commands: htm entities SUBCOMMAND
#
# The people, organizations, places, products and events memory mentions
# (named entity recognition; see docs/guides/entities.md).
#
#   htm entities list --type person
#   htm entities show "Alice Chen"
#   htm entities nodes "Alice Chen" --as-of 2025-01-01
#   htm entities report "Alice Chen" --json      # what do we hold about her
#   htm entities merge "A. Chen" "Alice Chen"    # htm entities unmerge "A. Chen" undoes it
#   htm entities graph Globex -o globex.html

require_relative "group"
require_relative "memory_command"

class HTM
  class CLI < Thor
    # The entity commands (htm entities SUBCOMMAND): list and describe the
    # entities memory mentions, find the memories about one, correct them by
    # hand (add, remove, merge, unmerge, alias), draw them and extract them again
    class Entities < Thor
      include Group
      include MemoryCommand

      # How every command reads its NAME argument
      NAMING = <<~TEXT
        NAME is the entity's name, one of its aliases or its id (`htm entities
        list` shows them), whatever the case; quote a name of several words.
        The answer is about the entity the name stands for, with everything
        merged into it. When entities of several types share a name, pass
        --type TYPE or use the id.
      TEXT

      class << self
        # --type for the next command, which names one entity
        def type_option = option(:type, banner: "TYPE", desc: "The entity's type, when several types share the name")
      end

      desc "list", "List the entities memory mentions, most mentioned first"
      long_desc <<~DESC, wrap: false
        List the entities that active memories mention, most mentioned first,
        with each one's id, the number of memories mentioning it, its type,
        when it was last mentioned and its other names. Entities nothing
        mentions (any more) are left out; --unmentioned lists those instead,
        by name (`htm entities delete NAME` removes one).

        Entities are found while a memory is stored when entity.enabled is on
        (HTM_ENTITY__ENABLED=true); `htm enrich process_entities` catches up
        on older memories.

        Examples:

          htm entities list
          htm entities list --type person -l 50
          htm entities list --unmentioned
          htm entities list --json | jq '.entities[].name'
      DESC
      memory_options
      limit_option 20
      option :type, banner: "TYPE", desc: "Only entities of this type (person, organization, location, product, event, ...)"
      option :unmentioned, type: :boolean, desc: "List the entities no memory mentions instead"
      def list = entities_console { it.list(limit: options[:limit], unmentioned: options[:unmentioned] == true) }

      desc "show NAME", "Show one entity: its names, when it was mentioned and the entities named with it"
      long_desc <<~DESC, wrap: false
        #{NAMING}
        Examples:

          htm entities show "Alice Chen"
          htm entities show Mercury --type product
          htm entities show 7 --json
      DESC
      memory_options
      type_option
      def show(name) = entities_console { it.show(name) }

      desc "nodes NAME", "List the memories that mention an entity, latest first"
      long_desc <<~DESC, wrap: false
        #{NAMING}
        --as-of TIME: only memories whose state was true at TIME (ISO8601 or
        natural language). --timeframe: only memories that happened then
        ("last week", an ISO8601 date or start..end range).

        Examples:

          htm entities nodes "Alice Chen"
          htm entities nodes "Alice Chen" --as-of 2025-01-01 --full
          htm entities nodes Globex -t "last month" -l 50 --json
      DESC
      memory_options
      full_option
      limit_option 20
      type_option
      option :as_of, banner: "TIME", desc: "Only memories whose state was true at TIME"
      option :timeframe, aliases: "-t", desc: "Only memories from this time ('last week', ISO8601 start..end)"
      def nodes(name)
        entities_console do |console|
          console.nodes(name, as_of: options[:as_of], timeframe: options[:timeframe], limit: options[:limit])
        end
      end

      desc "related NAME", "List the entities mentioned in the same memories as an entity, most shared first"
      long_desc "#{NAMING}\nExamples:\n\n  htm entities related \"Alice Chen\"\n  htm entities related Globex -l 25 --json\n", wrap: false
      memory_options
      limit_option 10
      type_option
      def related(name) = entities_console { it.related(name, limit: options[:limit]) }

      desc "report NAME", "Show what memory holds about an entity: its names, counts and every memory mentioning it"
      long_desc <<~DESC, wrap: false
        Everything memory holds about one entity: its names, how many active
        and soft-deleted memories mention it, the entities named with it, and
        every active memory mentioning it, oldest first, with the names that
        memory uses for it. With --json this is the export to hand over when
        someone asks what is stored about them; `htm forget --entity NAME`
        forgets it.

        #{NAMING}
        Examples:

          htm entities report "Alice Chen" --full
          htm entities report "Alice Chen" --json > alice.json
      DESC
      memory_options
      full_option
      type_option
      def report(name) = entities_console { it.about(name) }

      desc "add NODE_ID NAME", "Record that a memory mentions an entity (created when it is new)"
      long_desc <<~DESC, wrap: false
        Link memory NODE_ID to the entity NAME of type TYPE, and the memory's
        propositions that name it. An unknown NAME becomes a new entity; a
        known name or alias links the entity it stands for. TYPE must be one
        of the configured types (entity.types and entity.custom_types).

        Examples:

          htm entities add 42 "Alice Chen" --type person
          htm entities add 42 Globex --type organization --json
      DESC
      memory_options
      option :type, required: true, banner: "TYPE", desc: "The entity's type (person, organization, location, product, event, ...)"
      def add(id, name) = entities_console { it.add(node_id(id), name) }

      desc "remove NODE_ID NAME", "Remove an entity from a memory: every mention of it there"
      long_desc "The entity and its other mentions stay; the memory's propositions keep theirs.\n\n#{NAMING}", wrap: false
      memory_options
      type_option
      def remove(id, name) = entities_console { it.remove(node_id(id), name) }

      desc "merge FROM INTO", "Merge the entity FROM into the entity INTO (undo with unmerge)"
      long_desc <<~DESC, wrap: false
        From now on FROM's name, aliases and mentions count for INTO. Nothing
        is rewritten, so `htm entities unmerge FROM` undoes it. FROM and INTO
        are names, aliases or ids of entities of one type (entities of
        different types are never merged); --type applies to both, and picks
        each when several types share its name.

        Examples:

          htm entities merge "A. Chen" "Alice Chen"
          htm entities merge 12 7
      DESC
      memory_options
      option :type, banner: "TYPE", desc: "The type of both entities, when several types share a name"
      def merge(from, into) = entities_console { it.merge(from, into) }

      desc "unmerge NAME", "Undo a merge: the merged entity NAME stands for itself again"
      long_desc <<~DESC, wrap: false
        NAME is the merged entity's own name or id (the FROM of the merge),
        not the entity it was merged into. It gets back the aliases and
        mentions it had.

        Example:

          htm entities unmerge "A. Chen"
      DESC
      memory_options
      def unmerge(name) = entities_console { it.unmerge(name) }

      desc "alias NAME ALIAS", "Record another name for an entity"
      long_desc <<~DESC, wrap: false
        ALIAS then finds the entity wherever a NAME is taken, and recall
        ranks the entity's memories up for a query that uses it. An alias
        that is another entity's name is refused: merge the two instead.

        #{NAMING}
        Example:

          htm entities alias "Alice Chen" "Dr. Chen"
      DESC
      memory_options
      type_option
      def alias(name, other_name) = entities_console { it.alias_entity(name, other_name) }

      desc "delete NAME", "Delete an entity that no memory mentions"
      long_desc <<~DESC, wrap: false
        Remove an entity nothing mentions (`htm entities list --unmentioned`
        shows them), such as one left behind by `htm entities remove` or made
        by a mistyped `htm entities add`. Its name then stops being looked
        up, so it no longer makes a name ambiguous.

        An entity that memories still mention is refused: unlink it from
        each (`htm entities remove NODE_ID NAME`) or forget those memories
        (`htm forget --entity NAME`) first. So is one that other entities
        are merged into: `htm entities unmerge` them first.

        #{NAMING}
        Examples:

          htm entities delete Mercury --type person
          htm entities delete 71 --json
      DESC
      memory_options
      type_option
      def delete(name) = entities_console { it.delete(name) }

      desc "graph [NAME]", "Write an interactive graph of an entity (or of the most mentioned entities) to one HTML file"
      long_desc <<~DESC, wrap: false
        Write a self-contained, dark-themed HTML page with an interactive
        force-directed graph (the page `htm tags graph` writes, for entities).

        With NAME: that entity, the latest --limit memories mentioning it
        (default 200) and the other entities those memories mention; every
        mention is a link. Without NAME: the --limit most mentioned entities
        (default 60; only those of --type when given), two of them linked
        when one memory mentions both.

        #{NAMING}
        Examples:

          htm entities graph Globex -o globex.html
          htm entities graph --type person --limit 100
      DESC
      method_option :output, type: :string, default: "entities_graph.html", aliases: "-o", desc: "File to write"
      method_option :title, type: :string, desc: "Page title (default names the entity)"
      method_option :type, type: :string, banner: "TYPE", desc: "NAME's type when several share it; without NAME, only this type"
      method_option :limit, type: :numeric, aliases: "-l", desc: "Memories (with NAME) or entities (without) at most"
      def graph(name = nil)
        htm_task do |admin|
          admin::EntityGraph.for(name, type: options[:type], limit: options[:limit]).write(path: options[:output], title: options[:title])
        end
      end

      desc "rebuild", "Extract the entities of every memory again via the LLM (asks first)"
      long_desc <<~DESC, wrap: false
        Extract entities again for every memory that is not a proposition and
        store them in place of the mentions it has; its propositions then
        inherit again. It makes one LLM call per memory, so it can take long.

        Mentions linked by hand (`htm entities add`, `htm remember
        --entities`) cannot be told from extracted ones and are deleted too.
        Entities, aliases and merges are kept; a memory whose extraction
        fails keeps the mentions it had. It runs whether or not
        entity.enabled is on. Asks for confirmation unless --yes.
      DESC
      option :yes, aliases: "-y", type: :boolean, default: false, desc: "Skip the confirmation prompt"
      def rebuild = htm_task { it::EntityCommands.rebuild(confirm: options[:yes]) }

      private

      # Yield the entities console, its type the command's --type
      def entities_console(&) = memory_console(:Entities, type: options[:type], &)
    end
  end
end
