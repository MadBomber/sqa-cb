# frozen_string_literal: true

module SQA
  module CB
    # One checked projection: what was projected for a day and what happened.
    #
    #   lead       - trading days ahead of the origin (1 is the next day)
    #   index      - where the origin sits in the history's bars
    #   origin     - the real bar the projection started from
    #   predicted  - the projected median bar for that day
    #   actual     - the real bar that day
    #   volatility - the close's daily volatility at the origin, as a fraction
    Check = Data.define(:lead, :index, :origin, :predicted, :actual, :volatility) do
      # Pairs projected bars with the real bars that followed, day for day.
      #
      # @param past [SQA::CB::Forecast] a forecast made at an earlier bar
      # @param actuals [Array<SQA::CB::Bar>] the bars after it; may be shorter than the projection
      # @return [Array<SQA::CB::Check>] one per projected day that has an actual
      def self.pairs(past, actuals)
        history = past.history
        shared  = { index: history.bars.size - 1, origin: past.start, volatility: history.volatility }
        past.medians.zip(actuals).each_with_index.filter_map do |(predicted, actual), position|
          new(lead: position + 1, predicted:, actual:, **shared) if actual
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

      # @return [Float] the close's projected change from the origin, as a fraction
      def projected_return = (predicted.close / origin.close) - 1.0

      # @return [Float] the close's actual change from the origin, as a fraction
      def actual_return = (actual.close / origin.close) - 1.0

      # @param weight [Float] share of the projected move to keep (0..1)
      # @return [Float] the projected close shrunk toward the origin's by that weight
      def shrunk(weight) = origin.close * (1.0 + (weight * projected_return))

      # @param weight [Float] share of the projected move to keep (0..1)
      # @return [Float] how far the actual close landed from the shrunk
      #   projection, in units of the volatility at the origin
      def residual(weight) = ((actual.close / shrunk(weight)) - 1.0) / Calibration.unit(volatility)

      # @return [Integer] index of the bar on which this check's actual became known
      def known_at = index + lead

      # @return [Boolean] whether the close moved the way it was projected to (up, down or flat)
      def direction_right?
        base = origin.close
        (predicted.close <=> base) == (actual.close <=> base)
      end
    end

    # A check re-done the way it would have been at the time: shrunk and
    # ranged with only what had been learned by the day it started from.
    #
    #   check  - the raw check
    #   center - the shrunk projection of the close
    #   low, high - the range around it; nil while too little was known
    Trial = Data.define(:check, :center, :low, :high) do
      # @param check [SQA::CB::Check]
      # @param known [SQA::CB::Calibration] one that did not learn from the check
      # @return [SQA::CB::Trial] the check shrunk and ranged by what was known
      def self.from(check, known)
        close = check.shrunk(known.weight)
        new(check:, center: close, **known.range(close, check.lead, check.volatility))
      end

      # @return [Float] absolute miss of the shrunk projection, in percent of the actual close
      def miss = Check.pct(center, check.actual.close).abs

      # @return [Boolean] whether the actual close fell in the range; false without a range
      def held? = !low.nil? && check.actual.close.between?(low, high)

      # @return [Float, nil] width of the range as a percent of its center; nil without a range
      def width = low && ((high - low) / center * 100.0)
    end

    # Scores the method against history: re-runs the same forecast as of each
    # of the last `settings.backtest` trading days, using only bars up to
    # that day, and compares each projected median close with the close that
    # followed. A projection never sees the bars it is checked against.
    class Backtest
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
        Check.pairs(@forecast.from(index), @forecast.history.bars[index + 1, @forecast.settings.days])
      rescue Error
        []
      end

      # @return [Boolean] true when nothing could be checked
      def empty? = checks.empty?

      # @return [Integer] how many past forecasts were checked
      def count = checks.map(&:index).uniq.size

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

      # @return [Float, nil] percent of checks whose close moved in the projected direction
      def hit_rate = empty? ? nil : checks.count(&:direction_right?) * 100.0 / checks.size

      # @return [Float, nil] the average miss of assuming no change, in percent
      def naive_miss = empty? ? nil : Stats.mean(checks.map { it.naive_miss_pct.abs })

      # How the raw projections compare with assuming the close does not change.
      #
      # @return [Float, nil] percent by which the average miss is smaller than
      #   the no-change miss; negative when the projections did worse
      def skill = naive_miss&.then { Backtest.gain(Stats.mean(misses.values.flatten), it) }

      # @param miss [Float] an average miss
      # @param naive [Float] the no-change miss it is measured against
      # @return [Float] percent by which the miss is the smaller; 0.0 against a perfect baseline
      def self.gain(miss, naive) = naive.zero? ? 0.0 : (1.0 - (miss / naive)) * 100.0

      # @return [SQA::CB::Calibration] the shrink weight and ranges learned
      #   from every check, for use on today's projection
      def calibration = @calibration ||= Calibration.new(checks)

      # Every check re-done walking forward: each past forecast is shrunk and
      # ranged by a calibration that saw only the checks whose actuals were
      # known by the day that forecast started.
      #
      # @return [Array<SQA::CB::Trial>]
      def trials
        @trials ||= checks.group_by(&:index).flat_map do |index, found|
          known = Calibration.new(checks.select { it.known_at <= index })
          found.map { Trial.from(it, known) }
        end
      end

      # How the shrunk projections compare with assuming no change, scored
      # walking forward so no trial is shrunk by a weight it helped fit.
      #
      # @return [Float, nil] see {#skill}
      def shrunk_skill = naive_miss&.then { Backtest.gain(Stats.mean(trials.map(&:miss)), it) }

      # How often the range held, scored walking forward.
      #
      # @return [Hash, nil] :held (percent of ranged trials whose actual close
      #   fell inside) and :trials (how many had a range); nil when none did
      def coverage = Backtest.tally(trials.reject { it.low.nil? })

      # @param ranged [Array<SQA::CB::Trial>] trials that have a range
      # @return [Hash, nil] see {#coverage}
      def self.tally(ranged)
        size = ranged.size
        size.zero? ? nil : { held: ranged.count(&:held?) * 100.0 / size, trials: size }
      end

      # @return [Hash] the scores, rounded, for JSON
      def to_h
        { forecasts: count, checks: checks.size, hit_rate: hit_rate&.round(2), skill: skill&.round(2),
          weight: calibration.weight.round(4), shrunk_skill: shrunk_skill&.round(2),
          level: Calibration::LEVEL, coverage: coverage&.transform_values { it.round(2) },
          leads: leads.map { { lead: it, typical_miss: typical_miss(it).round(4) } } }
      end
    end
  end
end
