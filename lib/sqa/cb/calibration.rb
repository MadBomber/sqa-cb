# frozen_string_literal: true

module SQA
  module CB
    # What a set of checked projections teaches about the next one: how much
    # of the projected move to keep, and how wide a range to put around it.
    #
    # Shrinking: the projected change of the close is multiplied by a weight
    # between 0 (assume no change) and 1 (the replay as it stands). The
    # weight is the one that would have made the checked projections miss
    # least, so a replay that has not helped gets no weight.
    #
    # Ranges: each check leaves a residual, how far the actual close landed
    # from the shrunk projection, measured in units of the close's daily
    # volatility at the time. The range for a day that many days ahead is
    # the band the middle `level` of those residuals fell in, scaled by the
    # volatility now. A turbulent stock gets a wider range than a calm one.
    class Calibration
      LEVEL   = 0.8   # share of past residuals a range is built to hold
      MINIMUM = 10    # residuals needed at a lead before it gets a range

      # The range while too little is known.
      UNKNOWN = { low: nil, high: nil }.freeze

      # A low and a high residual, in volatilities.
      Band = Data.define(:low, :high) do
        # @param residuals [Array<Float>] not empty
        # @param level [Float] share of them to hold (0..1)
        # @return [SQA::CB::Calibration::Band] bounding the middle `level` of them
        def self.holding(residuals, level)
          tail = (1.0 - level) / 2.0
          new(low: Stats.quantile(residuals, tail), high: Stats.quantile(residuals, 1.0 - tail))
        end

        # @param close [Float]
        # @param unit [Float] one volatility, as a fraction of the close
        # @return [Hash{Symbol => Float}] :low and :high prices around the close
        def around(close, unit) = { low: close * (1.0 + (low * unit)), high: close * (1.0 + (high * unit)) }
      end

      attr_reader :checks

      # @param checks [Array<SQA::CB::Check>]
      def initialize(checks)
        @checks = checks
      end

      # @param volatility [Float] daily volatility as a fraction
      # @return [Float] what to measure residuals in: the volatility, or 1.0
      #   when the close did not vary
      def self.unit(volatility) = volatility > Similar::QUIET ? volatility : 1.0

      # The least-squares share of the projected change to keep.
      #
      # @return [Float] 0.0 (no change) to 1.0 (the replay as it stands);
      #   0.0 when there is nothing to learn from
      def weight
        @weight ||= begin
          power = checks.sum { it.projected_return**2 }
          power.positive? ? (checks.sum { it.projected_return * it.actual_return } / power).clamp(0.0, 1.0) : 0.0
        end
      end

      # @return [Hash{Integer => Array<Float>}] residuals by lead; see {Check#residual}
      def residuals
        @residuals ||= checks.group_by(&:lead).transform_values { |found| found.map { it.residual(weight) } }
      end

      # @param lead [Integer] trading days ahead
      # @param level [Float] share of residuals to hold (0..1)
      # @return [SQA::CB::Calibration::Band, nil] the residuals bounding the
      #   middle `level`; nil with fewer than {MINIMUM} residuals at that lead
      def bounds(lead, level = LEVEL)
        found = residuals[lead]
        return nil if found.nil? || found.size < MINIMUM

        (@bounds ||= {})[[lead, level]] ||= Band.holding(found, level)
      end

      # @param close [Float] a shrunk projection of the close
      # @param lead [Integer] trading days ahead
      # @param volatility [Float] the close's daily volatility now, as a fraction
      # @param level [Float] share of past residuals the range should hold
      # @return [Hash{Symbol => Float, nil}] :low and :high; both nil while
      #   too little is known at that lead
      def range(close, lead, volatility, level = LEVEL)
        band = bounds(lead, level)
        band ? band.around(close, Calibration.unit(volatility)) : UNKNOWN
      end
    end
  end
end
