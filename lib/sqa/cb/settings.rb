# frozen_string_literal: true

module SQA
  module CB
    DEFAULTS = { days: 21, trends: 5, step: 5, years: 1, backtest: 250, as_of: nil }.freeze

    # A forecast's options, checked once.
    #
    #   days   - period of performance: trading days to project forward
    #   trends - source windows per past year (one trend each)
    #   step   - trading days between neighboring source windows
    #   years  - past years to replay: the same date 1, 2, ... years ago
    #   backtest - past trading days to re-run the forecast from, to score it
    #              and to train the outlook
    #   as_of  - project from this date's bar instead of the latest
    Settings = Data.define(*DEFAULTS.keys) do
      # @param options [Hash] any of {DEFAULTS}' keys
      # @return [SQA::CB::Settings]
      # @raise [ArgumentError] on an unknown option or a bad value
      def self.build(**options)
        merged = DEFAULTS.merge(options)
        date   = merged[:as_of]
        new(**merged, as_of: date && Date.parse(date.to_s)).validate
      end

      # @return [self]
      # @raise [ArgumentError]
      def validate
        to_h.slice(:days, :trends, :step, :years, :backtest).each { |name, value| Settings.positive!(name, value) }
        self
      end

      # @param name [Symbol]
      # @param value [Object]
      # @raise [ArgumentError] unless value is a positive Integer
      def self.positive!(name, value)
        return if value.is_a?(Integer) && value.positive?

        raise ArgumentError, "#{name} must be a positive whole number (got #{value.inspect})"
      end
    end
  end
end
