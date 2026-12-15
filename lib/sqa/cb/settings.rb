# frozen_string_literal: true

module SQA
  module CB
    # How source windows are picked: by calendar date or by likeness.
    MODES = %i[calendar similar].freeze

    DEFAULTS = { days: 21, trends: 5, step: 5, years: 1, mode: :calendar, lookback: 21,
                 backtest: 250, as_of: nil }.freeze

    # A forecast's options, checked once.
    #
    #   days   - period of performance: trading days to project forward
    #   mode   - :calendar (windows around the same date in past years) or
    #            :similar (the stretches most like the latest `lookback` days)
    #   trends - source windows: per past year (calendar) or in all (similar)
    #   step   - trading days between source windows (similar: at least)
    #   years  - calendar: past years to replay, the same date 1, 2, ... years
    #            ago; similar: how many years back to search
    #   lookback - similar: trading days of recent history to match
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
        raise ArgumentError, "mode must be one of #{MODES.join(', ')} (got #{mode.inspect})" unless MODES.include?(mode)

        to_h.except(:mode, :as_of).each { |name, value| Settings.positive!(name, value) }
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
