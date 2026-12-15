# frozen_string_literal: true

module SQA
  module CB
    # One checked projection: what was projected for a day and what happened.
    #
    #   lead      - trading days ahead of the origin (1 is the next day)
    #   origin    - the real bar the projection started from
    #   predicted - the projected median bar for that day
    #   actual    - the real bar that day
    Check = Data.define(:lead, :origin, :predicted, :actual) do
      # Pairs projected bars with the real bars that followed, day for day.
      #
      # @param origin [SQA::CB::Bar] the bar the projection started from
      # @param projected [Array<SQA::CB::Bar>]
      # @param actuals [Array<SQA::CB::Bar>] may be shorter than the projection
      # @return [Array<SQA::CB::Check>] one per projected day that has an actual
      def self.pairs(origin, projected, actuals)
        projected.zip(actuals).each_with_index.filter_map do |(predicted, actual), position|
          new(lead: position + 1, origin:, predicted:, actual:) if actual
        end
      end

      # @param value [Float]
      # @param actual [Float]
      # @return [Float] how far the value sits from the actual, as a percent of the actual
      def self.pct(value, actual) = actual.zero? ? 0.0 : (value - actual) / actual * 100.0

      # @param name [Symbol] one of {COLUMNS}
      # @return [Float] signed miss of the projection, in percent; positive is too high
      def miss_pct(name = :close) = Check.pct(predicted.public_send(name), actual.public_send(name))

      # @param name [Symbol] one of {COLUMNS}
      # @return [Float] signed miss of assuming no change from the origin, in percent
      def naive_miss_pct(name = :close) = Check.pct(origin.public_send(name), actual.public_send(name))

      # @return [Boolean] whether the close moved the way it was projected to (up, down or flat)
      def direction_right?
        base = origin.close
        (predicted.close <=> base) == (actual.close <=> base)
      end
    end

    # Scores the method against history: re-runs the same forecast as of each
    # of the last `settings.backtest` trading days, using only bars up to
    # that day, and compares each projected median close with the close that
    # followed. A projection never sees the bars it is checked against.
    class Backtest
      # Share of past misses the reach covers.
      LEVEL = 0.8

      # @param forecast [SQA::CB::Forecast] supplies the history and settings
      def initialize(forecast)
        @forecast = forecast
      end

      # @return [Array<SQA::CB::Check>] every projected day that has since happened
      def checks = @checks ||= origins.flat_map { checks_from(it) }

      # @return [Array<Integer>] indexes of the bars the past forecasts start from
      def origins
        last = @forecast.history.bars.size - 1
        ([last - @forecast.settings.backtest, 0].max...last).to_a
      end

      # @param index [Integer] index of the bar a past forecast starts from
      # @return [Array<SQA::CB::Check>] empty when the history before it is too short
      def checks_from(index)
        past = @forecast.from(index)
        Check.pairs(past.start, past.medians, @forecast.history.bars[index + 1, @forecast.settings.days])
      rescue Error
        []
      end

      # @return [Boolean] true when nothing could be checked
      def empty? = checks.empty?

      # @return [Integer] how many past forecasts were checked
      def count = checks.map(&:origin).uniq.size

      # @return [Hash{Integer => Array<Float>}] absolute close misses, in percent, by lead
      def misses = @misses ||= checks.group_by(&:lead).transform_values { |found| found.map { it.miss_pct.abs } }

      # @return [Array<Integer>] the leads that were checked, ascending
      def leads = misses.keys.sort

      # @param lead [Integer]
      # @return [Float, nil] the median absolute close miss at that lead, in percent
      def typical_miss(lead)
        found = misses[lead]
        found && Stats.median(found)
      end

      # @param lead [Integer]
      # @param level [Float] share of past misses to cover (0..1)
      # @return [Float, nil] the absolute close miss, in percent, that `level`
      #   of the past projections at that lead stayed within
      def reach(lead, level = LEVEL)
        found = misses[lead]
        found && Stats.quantile(found, level)
      end

      # @return [Float, nil] percent of checks whose close moved in the projected direction
      def hit_rate = empty? ? nil : checks.count(&:direction_right?) * 100.0 / checks.size

      # How the projections compare with assuming the close does not change.
      #
      # @return [Float, nil] percent by which the average miss is smaller than
      #   the no-change miss; negative when the projections did worse
      def skill
        return nil if empty?

        naive = Stats.mean(checks.map { it.naive_miss_pct.abs })
        naive.zero? ? 0.0 : (1.0 - (Stats.mean(misses.values.flatten) / naive)) * 100.0
      end

      # @return [Hash] the scores, rounded, for JSON
      def to_h
        { forecasts: count, checks: checks.size, level: LEVEL, hit_rate: hit_rate&.round(2), skill: skill&.round(2),
          leads: leads.map { { lead: it, typical_miss: typical_miss(it).round(4), reach: reach(it).round(4) } } }
      end
    end
  end
end
