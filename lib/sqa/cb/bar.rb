# frozen_string_literal: true

module SQA
  module CB
    # One day's open, high, low and close, real or projected.
    Bar = Data.define(:date, :open, :high, :low, :close) do
      # @param row [Hash] one SQA::Store::Market#prices row
      # @return [SQA::CB::Bar]
      def self.from_row(row)
        new(Date.parse(row["timestamp"].to_s), *COLUMNS.map { row["#{it}_price"].to_f })
      end

      # @return [Array<Float>] the prices in {COLUMNS} order
      def prices = [open, high, low, close]

      # @param digits [Integer] decimal places kept
      # @return [Hash] the bar with an ISO date and rounded prices, for JSON and CSV
      def to_record(digits = 4)
        { date: date.to_s }.merge(COLUMNS.zip(prices.map { it.round(digits) }).to_h)
      end
    end
  end
end
