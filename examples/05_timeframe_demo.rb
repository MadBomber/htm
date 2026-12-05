#!/usr/bin/env ruby
# frozen_string_literal: true

# Timeframe Demo - time-based recall
#
# Part 1 shows every input recall's timeframe: accepts and what it becomes.
# Part 2 stores memories with event times and recalls them: a timeframe
# reads when a memory happened (occurred_at), not when HTM stored it, unless
# time_axis: :recorded says otherwise; as_of keeps what was true at a moment.
#
# Prerequisites:
# 1. Set up examples database: asgard examples setup
# 2. Install dependencies: bundle install
# 3. LM Studio serving the embedding and tag models (enrichment runs inline)
#
# Run via:
#   asgard examples timeframe_demo
#   ruby examples/05_timeframe_demo.rb [--reset]

require_relative 'examples_helper'

# Helpers for the demo's output and its seeded memories
module TimeframeDemo
  # Metadata that marks this demo's memories, so a rerun replaces them
  MARK = { 'demo' => '05_timeframe_demo' }.freeze

  module_function

  # @param days [Integer] how many days back
  # @param now [Time] the reference moment
  # @return [Time] midnight +days+ days before +now+
  def days_ago(days, now: Time.now)
    date = now.to_date - days
    Time.new(date.year, date.month, date.day)
  end

  # @param time [Time, nil]
  # @return [String] "YYYY-MM-DD HH:MM", or "-" for nil
  def stamp(time) = time ? time.strftime('%Y-%m-%d %H:%M') : '-'

  # @param range [Range<Time>]
  # @return [String] the range's ends as stamps
  def span(range) = "#{stamp(range.begin)} .. #{stamp(range.end)}"

  # Permanently delete the memories an earlier run of this demo stored
  #
  # @param db [Sequel::Database]
  # @return [Integer] rows deleted
  def clear_previous_run(db)
    db[:nodes].where(Sequel.lit('metadata @> ?::jsonb', JSON.generate(MARK))).delete
  end

  # @param db [Sequel::Database]
  # @param ids [Array<Integer>]
  # @return [Array<Hash>] the event-time columns of those nodes, by id
  def event_times(db, ids)
    db[:nodes].where(id: ids).order(:id)
              .select(:id, :content, :created_at, :occurred_at, :occurred_until,
                      :valid_from, :valid_until, :time_source).all
  end

  # @param row [Hash] a node row from event_times
  # @return [String] the row as a block of labeled lines
  def describe(row)
    <<~ROW
      [#{row[:id]}] #{row[:content]}
           time_source: #{row[:time_source]}   recorded: #{stamp(row[:created_at])}
           occurred:    #{stamp(row[:occurred_at])} .. #{stamp(row[:occurred_until])}
           valid:       #{stamp(row[:valid_from])} .. #{stamp(row[:valid_until])}
    ROW
  end

  # @param code [String] the recall call being shown
  # @param results [Array<String>] what recall returned
  # @return [String] the call and its results
  def report(code, results)
    found = results.empty? ? ['(nothing)'] : results.map { "- #{it}" }
    indent("#{code}\n#{indent(found.join("\n"), 2)}\n\n", 3)
  end

  # @param text [String]
  # @param width [Integer] spaces to put before each non-blank line
  # @return [String]
  def indent(text, width) = text.gsub(/^(?=.)/, ' ' * width)
end

ExamplesHelper.reset_if_requested!
ExamplesHelper.require_database!

HTM.configure do |config|
  config.week_start = :sunday # or :monday
  # Propositions would add nodes this demo neither marks nor shows
  config.proposition.enabled = false
end

print <<~HEADER
  ╔══════════════════════════════════════════════════════════════════╗
  ║                    HTM Timeframe Demo                            ║
  ║                                                                  ║
  ║  Time-based recall: timeframes, event time, time_axis, as_of     ║
  ╚══════════════════════════════════════════════════════════════════╝

  Configuration:
    week_start:       #{HTM.configuration.week_start}
    infer_event_time: #{HTM.config.infer_event_time}

  Every memory carries two clocks:
    recorded time  created_at                      when HTM stored it
    event time     occurred_at .. occurred_until   when it happened

  A timeframe filters on EVENT time by default: a memory matches when its
  span overlaps the timeframe. time_axis: :recorded reads created_at.

HEADER

# ═════════════════════════════════════════════════════════════════════════════
# PART 1 - What a timeframe can be
# ═════════════════════════════════════════════════════════════════════════════
puts <<~TEXT
  #{'=' * 70}
  PART 1: TIMEFRAME INPUTS
  #{'=' * 70}

TEXT

today = Date.today
now   = Time.now

print <<~SECTION
  1. NO TIMEFRAME (nil)
     htm.recall('PostgreSQL', timeframe: nil)    # no time condition

  2. DATE, DATETIME OR TIME (the whole day)
     htm.recall('meetings', timeframe: Date.today)
     htm.recall('events',   timeframe: DateTime.now)
     htm.recall('logs',     timeframe: Time.now)

     Date.today   => #{TimeframeDemo.span(HTM::Timeframe.normalize(today))}
     DateTime.now => #{TimeframeDemo.span(HTM::Timeframe.normalize(DateTime.now))}
     Time.now     => #{TimeframeDemo.span(HTM::Timeframe.normalize(now))}

  3. RANGE (an exact window)
     htm.recall('updates', timeframe: (Time.now - 7 * 86_400)..Time.now)

  4. STRING (natural language, via Chronic)
SECTION

["yesterday", "last week", "last month", "today", "few days ago", "last weekend",
 "weekend before last", "2 weekends ago"].each do |expr|
  result = HTM::Timeframe.normalize(expr)
  next unless result

  shown = result.is_a?(Range) ? TimeframeDemo.span(result) : TimeframeDemo.stamp(result)
  puts format('     %<expr>-22s => %<shown>s', expr: "'#{expr}'", shown:)
end
puts

puts <<~SECTION
  5. :auto (take the timeframe out of the query text)
     htm.recall('what did we discuss last week about databases', timeframe: :auto)

SECTION

["what did we discuss last week about databases",
 "show me notes from yesterday about PostgreSQL",
 "recent discussions about embeddings"].each do |query|
  result = HTM::Timeframe.normalize(:auto, query: query)
  timeframe = result.timeframe
  shown = timeframe.is_a?(Range) ? TimeframeDemo.span(timeframe) : TimeframeDemo.stamp(timeframe)
  print TimeframeDemo.indent(<<~AUTO, 5)
    Original:  '#{query}'
    Cleaned:   '#{result.query}'
    Extracted: '#{result.extracted}' => #{shown}

  AUTO
end

days_since_friday = (today.wday + 2) % 7
days_since_friday = 7 if days_since_friday.zero?
last_friday = today - days_since_friday
fridays = HTM::Timeframe.normalize([last_friday, last_friday - 7])
windows = fridays.each_with_index.map { |range, i| "[#{i + 1}] #{TimeframeDemo.span(range)}" }

print <<~SECTION
  6. ARRAY (several windows, OR'd together)
     htm.recall('standup notes', timeframe: [last_friday, last_friday - 7])

     #{windows.join("\n   ")}

     SQL (event axis): a node's span overlaps any window
       WHERE (occurred_at <= w1_end AND COALESCE(occurred_until, occurred_at) >= w1_start)
          OR (occurred_at <= w2_end AND COALESCE(occurred_until, occurred_at) >= w2_start)

SECTION

# ═════════════════════════════════════════════════════════════════════════════
# PART 2 - Event time in action
# ═════════════════════════════════════════════════════════════════════════════
puts <<~TEXT
  #{'=' * 70}
  PART 2: EVENT TIME, TIME AXES AND as_of
  #{'=' * 70}

TEXT

removed = TimeframeDemo.clear_previous_run(HTM.db)
puts "Removed #{removed} memories from an earlier run of this demo." if removed.positive?

htm  = HTM.new(robot_name: "Timeframe Demo Robot")
mark = TimeframeDemo::MARK

puts "Storing memories (enrichment runs inline, so this takes a moment)..."
puts

ids = [
  # stated: the caller says when it happened
  htm.remember("Deployed version 2 of the billing service to production",
               occurred_at: TimeframeDemo.days_ago(45), metadata: mark),
  # inferred: HTM reads "Yesterday" from the text
  htm.remember("Yesterday the billing team rolled back the invoice cache change", metadata: mark),
  # a span: an event with a start and an end
  htm.remember("Billing team planning offsite in Denver",
               occurred_at: TimeframeDemo.days_ago(10), occurred_until: TimeframeDemo.days_ago(8),
               metadata: mark),
  # recorded: no time stated or written, so it happened when it was stored
  htm.remember("Bob joined the billing on-call rotation", metadata: mark),
  # states with a validity window
  htm.remember("Alice lived in Austin",
               valid_from: TimeframeDemo.days_ago(730), valid_until: TimeframeDemo.days_ago(180), metadata: mark),
  htm.remember("Alice lives in Berlin", valid_from: TimeframeDemo.days_ago(180), metadata: mark)
]

puts "Stored (note the two clocks and the time_source):"
puts
TimeframeDemo.event_times(HTM.db, ids).each { print TimeframeDemo.describe(it) }
puts

recall = ->(topic, **options) { htm.recall(topic, metadata: mark, **options) }
window = TimeframeDemo.days_ago(60)..TimeframeDemo.days_ago(30)
offsite_day = today - 9

puts <<~TEXT
  7. EVENT TIME (the default time_axis: :event)
     Every memory above was stored today; the timeframe still finds each
     one by when it happened.

TEXT
print TimeframeDemo.report("htm.recall('billing')", recall.call("billing"))
print TimeframeDemo.report("htm.recall('billing', timeframe: 60.days.ago..30.days.ago)",
                           recall.call("billing", timeframe: window))
print TimeframeDemo.report("htm.recall('billing', timeframe: 'yesterday')",
                           recall.call("billing", timeframe: "yesterday"))
print TimeframeDemo.report("htm.recall('billing', timeframe: 'today')",
                           recall.call("billing", timeframe: "today"))
print TimeframeDemo.report("htm.recall('what did billing do yesterday', timeframe: :auto)",
                           recall.call("what did billing do yesterday", timeframe: :auto))

puts <<~TEXT
  8. SPANS OVERLAP
     The offsite ran from 10 to 8 days ago. A search for the middle day
     finds it, though neither end falls on that day.

TEXT
print TimeframeDemo.report("htm.recall('billing', timeframe: Date.new(#{offsite_day.strftime('%Y, %-m, %-d')}))",
                           recall.call("billing", timeframe: offsite_day))

puts <<~TEXT
  9. RECORDED TIME (time_axis: :recorded)
     Reads created_at instead: when HTM stored the memory.

TEXT
print TimeframeDemo.report("htm.recall('billing', timeframe: 60.days.ago..30.days.ago, time_axis: :recorded)",
                           recall.call("billing", timeframe: window, time_axis: :recorded))
print TimeframeDemo.report("htm.recall('billing', timeframe: 'today', time_axis: :recorded)",
                           recall.call("billing", timeframe: "today", time_axis: :recorded))

puts <<~TEXT
  10. WHAT WAS TRUE THEN (as_of)
      Keeps memories whose state held at that moment: valid_from (else
      occurred_at) at or before it, and valid_until unset or after it.

TEXT
print TimeframeDemo.report("htm.recall('Alice')", recall.call("Alice"))
print TimeframeDemo.report("htm.recall('Alice', as_of: 1.year.ago)",
                           recall.call("Alice", as_of: TimeframeDemo.days_ago(365)))
print TimeframeDemo.report("htm.recall('Alice', as_of: Time.now)", recall.call("Alice", as_of: Time.now))
print TimeframeDemo.report("htm.recall('Alice', as_of: '3 years ago')", recall.call("Alice", as_of: "3 years ago"))

# ═════════════════════════════════════════════════════════════════════════════
# Summary
# ═════════════════════════════════════════════════════════════════════════════
print <<~WRAPUP
  #{'=' * 70}
  SUMMARY
  #{'=' * 70}

  timeframe:
    | Input           | Behavior                                    |
    |-----------------|---------------------------------------------|
    | nil             | No time filter                              |
    | Date            | Entire day (00:00:00 to 23:59:59)           |
    | DateTime / Time | Entire day containing that moment           |
    | Range           | Exact time window                           |
    | String          | Natural language parsing via Chronic        |
    | :auto           | Extract from query, return cleaned query    |
    | Array           | Multiple time windows OR'd together         |

  time_axis:
    | :event (default) | occurred_at .. occurred_until overlaps it  |
    | :recorded        | created_at falls in it                     |

  as_of: memories valid at that moment (Time, Date or String)

  remember sets event time:
    | time_source | How                                                  |
    |-------------|------------------------------------------------------|
    | stated      | remember(text, occurred_at: ..., occurred_until: ...) |
    | inferred    | the text says it ("yesterday", "3 days ago", ...)     |
    | recorded    | nothing better known: occurred_at = created_at        |

  Special keywords: few, a few, several => #{HTM::TimeframeExtractor::FEW};
  recently => last #{HTM::TimeframeExtractor::FEW} days;
  this weekend, last weekend, N weekends ago, weekend before last => Sat-Sun

  CLI: htm recall billing -t "last month" --time-axis recorded
       htm recall Alice --as-of 2024-12-31
  See docs/guides/event-time.md

  ╔══════════════════════════════════════════════════════════════════╗
  ║                      Demo Complete                               ║
  ╚══════════════════════════════════════════════════════════════════╝
WRAPUP
