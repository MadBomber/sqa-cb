# frozen_string_literal: true

module SQA
  module CB
    # Projects several forward-looking OHLC trends for one ticker.
    #
    # @example Replay the same season one year ago
    #   forecast = SQA::CB::Forecast.new("nvda", days: 21, trends: 5)
    #   forecast.trends.map { [it.label, it.final.close] }
    #   forecast.medians       # the middle of the trends, one bar per day
    #   forecast.ranges        # how far past projections missed, per day
    #
    class Forecast
      # Real bars shown ahead of the projection.
      RECENT = 5

      attr_reader :ticker, :settings

      # @param ticker [String]
      # @param market [#prices] sqa's market store (SQA::Store.market by default)
      # @param history [SQA::CB::History, nil] bars to use instead of reading the store
      # @param options [Hash] days:, trends:, step:, years:, backtest:, as_of: - see {Settings}
      # @raise [ArgumentError] on an unknown option or a bad value
      def initialize(ticker, market: nil, history: nil, **)
        @ticker   = ticker.to_s.downcase
        @market   = market
        @history  = history
        @past     = {}
        @settings = Settings.build(**)
      end

      # @return [SQA::CB::History]
      # @raise [SQA::CB::Error] when the store holds no prices for the ticker
      def history = @history ||= History.load(ticker, market:, as_of: settings.as_of)

      # @return [SQA::CB::Bar] the last real bar; every trend starts from it
      def start = history.last

      # @return [Array<Date>] the projected trading days
      def dates = @dates ||= Calendar.trading_days(after: start.date, count: settings.days)

      # @return [Array<SQA::CB::Trend>]
      # @raise [SQA::CB::Error] when the history is too short
      def trends
        @trends ||= Replay.new(history, settings).windows.map { Trend.project(it, start, dates) }
      end

      # The spread of the trends on each projected day.
      #
      # @param name [Symbol] one of {COLUMNS}
      # @return [Array<Hash>] per day: :date, :low, :median and :high
      def envelope(name = :close)
        series = trends.map { it.column(name) }
        dates.each_with_index.map { |date, index| { date: }.merge(Stats.band(series.map { it[index] })) }
      end

      # @param count [Integer]
      # @return [Array<SQA::CB::Bar>] the latest real bars, oldest first, ending with {#start}
      def recent(count = RECENT) = history.bars.last(count)

      # The middle of the trends: for each projected day, the median of each
      # price array across the trends (each array on its own).
      #
      # @return [Array<SQA::CB::Bar>] one bar per projected day
      def medians
        @medians ||= begin
          columns = COLUMNS.map { |name| envelope(name).map { it[:median] } }
          dates.zip(*columns).map { |date, *prices| Bar.new(date, *prices) }
        end
      end

      # The same forecast as it would have been made at an earlier bar, using
      # only the bars up to it.
      #
      # @param index [Integer] index into the history of the bar to start from
      # @param overrides [Hash] settings to change, e.g. days:
      # @return [SQA::CB::Forecast]
      def from(index, **overrides)
        return @past[index] ||= from(index, days: settings.days) if overrides.empty?

        Forecast.new(ticker, history: history.upto(index), **settings.to_h, **overrides)
      end

      # What these settings projected for the {#recent} bars, made from the
      # bar just before them.
      #
      # @param count [Integer]
      # @return [Array<SQA::CB::Bar>] projected median bars, one per recent
      #   bar; empty when the history is too short to have made them
      def hindcast(count = RECENT)
        index = history.bars.size - 1 - count
        index.negative? ? [] : from(index, days: count).medians
      rescue Error
        []
      end

      # @return [SQA::CB::Backtest] past forecasts scored against what happened
      def backtest = @backtest ||= Backtest.new(self)

      # @return [SQA::CB::Outlook] probabilities of five outcomes at the end of the period
      def outlook = @outlook ||= Outlook.new(self)

      # A range for each projected close, as wide as the backtest says it
      # needs to be: `level` of the past projections that far ahead landed
      # within :reach percent of the actual close.
      #
      # @param level [Float] share of past misses to cover (0..1)
      # @return [Array<Hash>] per day: :date, :reach (percent), :low and
      #   :high; the last three are nil for a day the backtest could not check
      def ranges(level = Backtest::LEVEL)
        medians.each_with_index.map do |bar, index|
          reach = backtest.reach(index + 1, level)
          { date: bar.date, reach: }.merge(Stats.around(bar.close, reach))
        end
      end

      # @return [Hash] everything, with ISO dates and rounded prices, for JSON
      def to_h
        { ticker:, as_of: start.date.to_s, **settings.to_h.slice(:days, :step, :years),
          recent: recent.map(&:to_record), hindcast: hindcast.map(&:to_record),
          median: medians.map(&:to_record), ranges: ranges.map { Stats.record(it) }, backtest: backtest.to_h, outlook: outlook.to_h,
          trends: trends.map(&:to_record), envelope: COLUMNS.to_h { [it, rounded_envelope(it)] } }
      end

      private

      def market = @market ||= SQA::Store.market

      def rounded_envelope(name) = envelope(name).map { Stats.record(it) }
    end
  end
end
