# frozen_string_literal: true

class SearchController < ApplicationController
  def index
    @query = params[:query]
    @strategies = %i[vector fulltext hybrid]
    @selected_strategy = (params[:strategy] || 'hybrid').to_sym
    @limit = (params[:limit] || 10).to_i
    @timeframe = params[:timeframe].presence || 'all time'
    # :event (when it happened, the default) or :recorded (when it was stored)
    @time_axis = params[:time_axis] == 'recorded' ? :recorded : :event
    # Only memories that were true at this moment ("2025-01-01", "1 year ago")
    @as_of = params[:as_of].presence

    @results = {}
    @errors = {}

    return unless @query.present?

    # Convert "all time" to nil for HTM (no timeframe filter)
    timeframe_param = @timeframe == 'all time' ? nil : @timeframe
    time_options = { timeframe: timeframe_param, time_axis: @time_axis, as_of: @as_of }

    if params[:compare] == 'true'
      # Compare all strategies
      @strategies.each do |strategy|
        start_time = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        begin
          @results[strategy] = htm.recall(@query, limit: @limit, strategy: strategy, raw: true, **time_options)
        rescue StandardError => e
          @results[strategy] = []
          @errors[strategy] = e.message
        end
        end_time = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        @results["#{strategy}_time".to_sym] = ((end_time - start_time) * 1000).round(2)
      end
    else
      # Single strategy search
      start_time = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      begin
        @results[@selected_strategy] = htm.recall(@query, limit: @limit, strategy: @selected_strategy, raw: true, **time_options)
      rescue StandardError => e
        @results[@selected_strategy] = []
        @errors[@selected_strategy] = e.message
        flash.now[:alert] = "Search error: #{e.message}"
      end
      end_time = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      @results["#{@selected_strategy}_time".to_sym] = ((end_time - start_time) * 1000).round(2)
    end
  end
end
