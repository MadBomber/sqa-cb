# frozen_string_literal: true

module SQA
  module CB
    # A ticker's stored daily bars, oldest first, and the day-over-day
    # changes between them.
    class History
      attr_reader :ticker, :bars

      # @param ticker [String]
      # @param market [#prices] sqa's market store
      # @param as_of [Date, nil] ignore bars after this date (nil keeps them all)
      # @return [SQA::CB::History]
      # @raise [SQA::CB::Error] when the store holds no prices for the ticker
      def self.load(ticker, market:, as_of: nil)
        name = ticker.to_s.downcase
        rows = market.prices(name, to: as_of&.to_s)
        raise Error, "no prices stored for #{name.upcase}; load it first or use --refresh" if rows.empty?

        new(name, rows.map { Bar.from_row(it) })
      end

      # @param ticker [String]
      # @param bars [Array<SQA::CB::Bar>] oldest first
      # @param changes [Array<Array<Float>>, nil] the moves between the bars,
      #   when already known (see {#upto}); computed on demand otherwise
      def initialize(ticker, bars, changes = nil)
        @ticker  = ticker
        @bars    = bars
        @changes = changes
      end

      # @param index [Integer]
      # @return [SQA::CB::History] the history as it stood at that bar
      def upto(index) = History.new(ticker, bars[0..index], changes[0...index])

      # @param days [Integer] trading days
      # @return [Float] percent change of the close over the latest `days`
      #   bars; 0.0 when the history is shorter than that
      def trailing_change(days)
        earlier = bars[-(days + 1)]
        earlier ? Stats.change_pct(earlier.close, last.close) : 0.0
      end

      # @return [SQA::CB::Bar] the latest bar, which projections start from
      def last = bars.last

      # @return [Array<Array<Float>>] element i is the move from bar i to bar i + 1
      def changes = @changes ||= Changes.series(bars.map(&:prices))

      # @param date [Date]
      # @return [Integer, nil] index of the first bar on or after the date
      def index_on_or_after(date) = bars.bsearch_index { it.date >= date }

      # The bar standing where the latest bar stood `years` ago: the first
      # bar on or after that calendar date.
      #
      # @param years [Integer]
      # @return [Integer, nil] index into {#bars}; nil when the history does
      #   not reach back that far
      def anchor_index(years)
        target = last.date << (12 * years)
        bars.first.date > target ? nil : index_on_or_after(target)
      end
    end
  end
end
