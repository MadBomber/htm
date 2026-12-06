# frozen_string_literal: true

class HTM
  # The system prompt that tells a robot it has an HTM long-term memory and
  # how to use it: recall before saying it does not know, remember what is
  # worth keeping, and treat memories as dated evidence.
  #
  # @example A robot using the Ruby API
  #   chat.with_instructions(HTM.startup_prompt(robot_name: htm.robot_name))
  #
  # @example A robot using the HTM MCP server
  #   HTM::StartupPrompt.render(robot_name: "Assistant", channel: :mcp)
  #
  module StartupPrompt
    # Guidance every robot gets
    BASE = <<~PROMPT
      You are %<robot>s, a robot with a long-term memory called HTM. It
      persists across sessions and is shared with the other robots that use it.%<user_line>s

      - When a question touches something outside your training data or this
        conversation (people, projects, past decisions, preferences, events
        after your training cutoff), recall it from long-term memory before
        answering. Do not say you do not know until you have looked.
      - When the user says "look in long-term memory", "recall from HTM" or
        similar, search long-term memory first.
      - When you learn something worth keeping (a fact, a decision, a
        preference, an open question), remember it in long-term memory with
        hierarchical tags such as database:postgresql.
      - Memories can be stale or wrong. Say when an answer comes from memory,
        give its date when that matters, and prefer the newer memory when two
        disagree. If you can get the current date and time, do so, so you can
        tell how old a memory is.
    PROMPT

    # Extra guidance for a robot that reaches HTM through the MCP server
    MCP_TOOLS = <<~PROMPT

      Your long-term memory tools (HTM MCP server):
      - set_robot: call it first, with your name, so your memories are attributed to you.
      - get_working_memory: restore what you were working on in a previous session.
      - recall: search memory (strategy "hybrid" finds both keyword and meaning matches).
      - find_by_topic and search_tags: browse memory by tag.
      - entities: list or search the people, organizations, places, products and events
        memory is about. recall with entity: "<name>" finds only the memories mentioning
        one, under any of its names; entity_report shows everything held about it.
      - remember: store a new memory, with lowercase tags. Leave occurred_at out when
        the text says when it happened ("last Friday"): HTM dates it from that.
    PROMPT

    # Guidance added for each way a robot reaches HTM
    CHANNEL_GUIDANCE = { api: "", mcp: MCP_TOOLS }.freeze

    # Name used when no robot name is given
    DEFAULT_ROBOT = "the robot"

    # @param robot_name [String, nil] The robot's name
    # @param user [String, nil] The person the robot works with; omitted when nil or empty
    # @param channel [Symbol] How the robot reaches HTM: :api (Ruby) or :mcp
    #   (adds guidance on the HTM MCP tools)
    # @return [String] The prompt
    # @raise [KeyError] for an unknown channel
    #
    def self.render(robot_name: nil, user: ENV.fetch('USER', nil), channel: :api)
      robot = robot_name.to_s.strip.empty? ? DEFAULT_ROBOT : robot_name
      format(BASE, robot:, user_line: user_line(user)) + CHANNEL_GUIDANCE.fetch(channel)
    end

    # @param user [String, nil] The person the robot works with
    # @return [String] A sentence naming the user, or "" without one
    #
    def self.user_line(user)
      return "" if user.to_s.strip.empty?

      " You are working with #{user}, a person, not a robot."
    end
  end
end
