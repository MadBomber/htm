# frozen_string_literal: true

# HTM robot team tasks: htm robots SUBCOMMAND
#
# The robot_lab teams that maintain long-term memory (see
# docs/guides/robot-teams.md). TEAMS are any of tag_curator, consolidator,
# contradiction_detector, archivist, entity_curator; none means robots.teams
# from the config.
#
#   htm robots work                 # constant attention, until Ctrl-C
#   htm robots once tag_curator     # one batch per team, then exit
#   htm robots status               # cases waiting per team
#   htm robots list                 # the robots sharing memory

require_relative "group"
require_relative "memory_command"

class HTM
  class CLI < Thor
    # The robot commands (htm robots SUBCOMMAND): list the robots sharing
    # memory, and run and inspect the memory maintenance teams
    class Robots < Thor
      include Group
      include MemoryCommand

      # Shown as "1000+": status stops counting a team's cases here
      STATUS_LIMIT = 1000

      # What work, once and status say about their TEAMS arguments
      TEAMS_HELP = <<~TEXT
        TEAMS are any of tag_curator, consolidator, contradiction_detector,
        archivist and entity_curator; none means robots.teams from the
        configuration. See docs/guides/robot-teams.md.
      TEXT

      desc "work [TEAMS...]", "Keep the robot teams working on memory until interrupted (Ctrl-C)"
      long_desc TEAMS_HELP, wrap: false
      def work(*teams) = htm_robots { work_until_interrupted(it, names(teams)) }

      desc "once [TEAMS...]", "Give each robot team one batch, then exit"
      long_desc TEAMS_HELP, wrap: false
      def once(*teams) = htm_robots { puts "Handled #{it.supervisor(names(teams)).cycle} cases." }

      desc "status [TEAMS...]", "Show how many cases wait for each robot team (SQL only, no LLM calls)"
      long_desc TEAMS_HELP, wrap: false
      def status(*teams) = htm_robots { print_status(it.status(names(teams), limit: STATUS_LIMIT)) }

      desc "list", "List the robots sharing memory (the hive mind), most recently active first"
      memory_options
      limit_option 50
      def list = memory_console(:Search) { it.robots(limit: options[:limit]) }

      private

      def names(teams) = teams.empty? ? nil : teams

      # Connects HTM and yields HTM::Robots; an unknown team name ends the task cleanly
      def htm_robots
        htm_admin.connect!
        yield HTM::Robots
      rescue ArgumentError => e
        abort e.message
      end

      def work_until_interrupted(robots, team_names)
        stopping = false
        on_interrupt { stopping = true }
        puts "Robot teams at work: #{robots.teams(team_names).map(&:slug).join(', ')} (Ctrl-C to stop)"
        sup = robots.run_until(-> { stopping }, names: team_names)
        puts "Stopped after #{sup.cycles} cycles."
      end

      def on_interrupt(&) = %w[INT TERM].each { |sig| trap(sig, &) }

      def print_status(counts)
        counts.each do |slug, count|
          puts format("  %<slug>-24s %<count>s", slug: slug, count: count >= STATUS_LIMIT ? "#{STATUS_LIMIT}+" : count)
        end
      end
    end
  end
end
