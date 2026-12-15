# frozen_string_literal: true

module SQA
  module CB
    # The few statistics the trend envelope and the backtest need.
    module Stats
      module_function

      # @param values [Array<Numeric>] not empty
      # @return [Numeric]
      def median(values)
        sorted = values.sort
        middle = sorted.size / 2
        sorted.size.odd? ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2.0
      end

      # @param values [Array<Numeric>] not empty
      # @return [Float]
      def mean(values) = values.sum.to_f / values.size

      # @param from [Numeric]
      # @param to [Numeric]
      # @return [Float] percent change; 0.0 from zero
      def change_pct(from, to) = from.zero? ? 0.0 : (to - from) / from.to_f * 100.0

      # @param values [Array<Numeric>] not empty
      # @return [Array(Float, Float)] mean and standard deviation; the
      #   deviation is 1.0 when the values do not vary, so it can divide
      def scale(values)
        center   = mean(values)
        variance = mean(values.map { (it - center)**2 })
        [center, variance.positive? ? Math.sqrt(variance) : 1.0]
      end

      # @param values [Array<Numeric>] not empty
      # @param level [Float] 0..1
      # @return [Float] the value `level` of the way through the sorted
      #   values, interpolated between neighbors
      def quantile(values, level)
        sorted   = values.sort
        position = level * (sorted.size - 1)
        lower    = sorted[position.floor]
        lower + ((sorted[position.ceil] - lower) * (position - position.floor))
      end

      # @param value [Numeric]
      # @param pct [Numeric, nil] percent either side
      # @return [Hash{Symbol => Float, nil}] :low and :high; both nil without a percent
      def around(value, pct)
        return { low: nil, high: nil } unless pct

        { low: value * (1.0 - (pct / 100.0)), high: value * (1.0 + (pct / 100.0)) }
      end

      # @param values [Array<Numeric>] not empty
      # @return [Hash{Symbol => Numeric}] :low, :median and :high
      def band(values)
        { low: values.min, median: median(values), high: values.max }
      end

      # @param day [Hash] an envelope entry: a :date plus a {band}
      # @param digits [Integer] decimal places kept
      # @return [Hash] the entry with rounded numbers and an ISO date, for JSON
      def record(day, digits = 4)
        day.transform_values { it.is_a?(Numeric) ? it.round(digits) : it.to_s }
      end
    end
  end
end
