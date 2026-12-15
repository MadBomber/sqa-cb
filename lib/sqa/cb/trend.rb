# frozen_string_literal: true

module SQA
  module CB
    # One projected path: a source window's changes compounded forward from
    # the starting bar, one projected bar per future trading day.
    Trend = Data.define(:label, :source_from, :source_to, :start, :bars) do
      # @param window [SQA::CB::Window]
      # @param start [SQA::CB::Bar] the last real bar
      # @param dates [Array<Date>] one future date per change in the window
      # @return [SQA::CB::Trend]
      def self.project(window, start, dates)
        paths = Changes.compound(start.prices, window.changes)
        bars  = dates.zip(paths).map { |date, prices| Bar.new(date, *prices) }
        new(label: window.label, source_from: window.from, source_to: window.to, start:, bars:)
      end

      # @param name [Symbol] one of {COLUMNS}
      # @return [Array<Float>] that price array, one value per projected day
      # @raise [ArgumentError] for an unknown column
      def column(name)
        raise ArgumentError, "column must be one of #{COLUMNS.join(', ')} (got #{name.inspect})" unless COLUMNS.include?(name)

        bars.map(&name)
      end

      COLUMNS.each { |name| define_method("#{name}s") { column(name) } }

      # @return [Array<Date>]
      def dates = bars.map(&:date)

      # @return [SQA::CB::Bar] the last projected bar
      def final = bars.last

      # @param name [Symbol] one of {COLUMNS}
      # @return [Float] percent change of that column from the starting bar to the final bar
      def change_pct(name = :close)
        from = start.public_send(name)
        from.zero? ? 0.0 : (column(name).last - from) / from * 100.0
      end

      # @return [Hash] the trend with ISO dates and rounded prices, for JSON
      def to_record
        { label:, source_from: source_from.to_s, source_to: source_to.to_s,
          change_pct: change_pct.round(2), bars: bars.map(&:to_record) }
      end
    end
  end
end
