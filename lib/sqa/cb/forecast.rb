# frozen_string_literal: true

module SQA
  module CB
    # Projects several forward-looking OHLC trends for one ticker.
    #
    # @example Replay the same season one year ago
    #   forecast = SQA::CB::Forecast.new("nvda", days: 21, trends: 5)
    #   forecast.trends.map { [it.label, it.final.close] }
    #   forecast.medians       # the middle of the trends, one bar per day
    #   forecast.shrunk        # the medians shrunk toward no change
    #   forecast.ranges        # a calibrated range for each shrunk close
    #
    class Forecast
      # Real bars shown ahead of the projection.
      RECENT = 5

      # The class that picks source windows, by mode.
      PICKERS = { calendar: Replay, similar: Similar }.freeze

      attr_reader :ticker, :settings

      # @param ticker [String]
      # @param market [#prices] sqa's market store (SQA::Store.market by default)
      # @param history [SQA::CB::History, nil] bars to use instead of reading the store
      # @param options [Hash] days:, trends:, step:, years:, mode:, lookback:, backtest:, as_of: - see {Settings}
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
        @trends ||= PICKERS.fetch(settings.mode).new(history, settings).windows.map { Trend.project(it, start, dates) }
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

      # The same forecast with the other way of picking source windows, so
      # the two can be scored side by side.
      #
      # @return [SQA::CB::Forecast]
      def rival
        @rival ||= Forecast.new(ticker, history:, **settings.to_h, mode: (MODES - [settings.mode]).first)
      end

      # @return [SQA::CB::Outlook] probabilities of five outcomes at the end of the period
      def outlook = @outlook ||= Outlook.new(self)

      # How much of the projected move the backtest says to keep.
      #
      # @return [Float] 0.0 (assume no change) to 1.0 (the replay as it stands)
      def weight = backtest.calibration.weight

      # The projection shrunk toward no change: every price of every median
      # bar moved back toward the starting bar's, keeping {#weight} of the
      # projected move. Each price array is shrunk on its own.
      #
      # @return [Array<SQA::CB::Bar>] one bar per projected day
      def shrunk
        base = start.prices
        medians.map { Bar.new(it.date, *Changes.blend(base, it.prices, weight)) }
      end

      # A range for each shrunk close, built from how far actual closes have
      # landed from past shrunk projections that many days ahead, scaled to
      # the close's volatility now.
      #
      # @param level [Float] share of past residuals the range should hold (0..1)
      # @return [Array<Hash>] per day: :date, :low and :high; the last two
      #   are nil for a day the backtest knows too little about
      def ranges(level = Calibration::LEVEL)
        calibration = backtest.calibration
        volatility  = history.volatility
        shrunk.each_with_index.map do |bar, index|
          { date: bar.date }.merge(calibration.range(bar.close, index + 1, volatility, level))
        end
      end

      # @return [Hash] everything, with ISO dates and rounded prices, for JSON
      def to_h
        { ticker:, as_of: start.date.to_s, **settings.to_h.slice(:days, :mode, :step, :years, :lookback),
          recent: recent.map(&:to_record), hindcast: hindcast.map(&:to_record),
          median: medians.map(&:to_record), weight: weight.round(4), shrunk: shrunk.map(&:to_record),
          ranges: ranges.map { Stats.record(it) }, backtest: backtest.to_h, outlook: outlook.to_h,
          trends: trends.map(&:to_record), envelope: COLUMNS.to_h { [it, rounded_envelope(it)] } }
      end

      private

      def market = @market ||= SQA::Store.market

      def rounded_envelope(name) = envelope(name).map { Stats.record(it) }
    end
  end
end
