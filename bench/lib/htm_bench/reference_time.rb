# frozen_string_literal: true

require "date"
require "time"

class HTM
  module Bench
    # Time as a question sees it. A question is asked on its reference date,
    # so "last week" is the week before that date, whatever today is.
    #
    # HTM#recall resolves a time phrase against the wall clock and takes no
    # reference time, so the harness resolves the phrase here and gives
    # recall an explicit range.
    module ReferenceTime
      # Before any conversation
      EPOCH = Time.utc(1970, 1, 1)

      # The first day of the week: 0 is Sunday, HTM's default week_start
      WEEK_START = 0

      UNITS = { "day" => 1, "week" => 7 }.freeze

      class << self
        # @param phrase [String, nil] "yesterday", "today", "this week", "last
        #   week", "this month", "last month", "N days ago", "N weeks ago" (a
        #   whole week), "last N days", "past N weeks"
        # @param reference [Date] the day the question is asked
        # @return [Range<Date>, nil] the days the phrase covers, never past the
        #   reference date; nil without a phrase
        # @raise [ArgumentError] for a phrase it does not know
        def days(phrase, reference)
          text = phrase.to_s.strip.downcase
          return nil if text.empty?

          named(text, reference) || counted(text, reference) || raise(ArgumentError, "unknown time phrase: #{phrase.inspect}")
        end

        # @param text [String] lowercase phrase
        # @param reference [Date]
        # @return [Range<Date>, nil] nil unless it is one of the named phrases
        def named(text, reference)
          week = week_start(reference)
          month = Date.new(reference.year, reference.month, 1)
          { "today" => reference..reference, "yesterday" => (reference - 1)..(reference - 1),
            "this week" => week..reference, "last week" => (week - 7)..(week - 1),
            "this month" => month..reference, "last month" => month.prev_month..(month - 1) }[text]
        end

        # @param text [String] lowercase phrase
        # @param reference [Date]
        # @return [Range<Date>, nil] nil unless it counts days or weeks
        def counted(text, reference)
          if (match = text.match(/\A(?<count>\d+) (?<unit>day|week)s? ago\z/))
            ago(Integer(match[:count]), match[:unit], reference)
          elsif (match = text.match(/\A(?:in the )?(?:last|past) (?<count>\d+) (?<unit>day|week)s?\z/))
            (reference - (Integer(match[:count]) * UNITS.fetch(match[:unit])))..reference
          end
        end

        # @param count [Integer]
        # @param unit [String] "day" or "week"
        # @param reference [Date]
        # @return [Range<Date>] that day, or the whole week holding the day that many weeks back
        def ago(count, unit, reference)
          day = reference - (count * UNITS.fetch(unit))
          return day..day if unit == "day"

          week_start(day)..(week_start(day) + 6)
        end

        # @param day [Date]
        # @return [Date] the first day of its week
        def week_start(day) = day - ((day.wday - WEEK_START) % 7)

        # @param day [Date]
        # @return [Time] its last second, UTC
        def end_of_day(day) = Time.utc(day.year, day.month, day.day, 23, 59, 59)

        # @param day [Date]
        # @return [Time] its first second, UTC
        def start_of_day(day) = Time.utc(day.year, day.month, day.day)

        # The timeframe recall is given for a question: the phrase's days in
        # :window mode when the question has one, else everything up to the
        # end of the reference date. Nothing after the reference date is
        # ever visible.
        #
        # @param reference [Date] the day the question is asked
        # @param phrase [String, nil] the question's time phrase
        # @param mode [Symbol] :window or :bound (ignore the phrase)
        # @return [Range<Time>]
        def timeframe(reference, phrase: nil, mode: :window)
          window = days(phrase, reference) if mode == :window
          return EPOCH..end_of_day(reference) unless window

          start_of_day(window.begin)..end_of_day(window.end)
        end
      end
    end
  end
end
