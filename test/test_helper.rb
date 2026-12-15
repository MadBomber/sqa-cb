# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)

require "simplecov"
SimpleCov.start do
  add_filter "/test/"
  add_group "Core", "lib/sqa/cb"
end

require "sqa/cb"
require "minitest/autorun"
require "minitest/reporters"

Minitest::Reporters.use! [Minitest::Reporters::SpecReporter.new]

# Stands in for SQA::Store::Market: same method name and row shape, backed
# by an in-memory price series. Keeps the suite off the real sqa.db.
class FakeMarket
  attr_reader :requests

  def initialize(rows_by_ticker = {})
    @rows     = rows_by_ticker
    @requests = []
  end

  # Weekday rows, oldest-first. The close of day i is start * growth**i and
  # the other prices sit at fixed ratios to it, so every column moves by
  # (growth - 1) each day.
  def self.growing(ticker, from:, to:, start: 100.0, growth: 1.01)
    days = (Date.parse(from)..Date.parse(to)).select { SQA::CB::Calendar.weekday?(it) }
    rows = days.each_with_index.map do |day, index|
      close = start * (growth**index)
      { "timestamp" => day.to_s, "open_price" => close * 0.99, "high_price" => close * 1.02,
        "low_price" => close * 0.98, "close_price" => close, "adj_close_price" => close, "volume" => 1_000 }
    end
    new({ ticker => rows })
  end

  # Weekday rows whose close wanders: a slow wave plus a repeatable jitter,
  # so periods end up, down and flat. The other prices keep fixed ratios.
  def self.wavy(ticker, from:, to:, start: 100.0)
    days = (Date.parse(from)..Date.parse(to)).select { SQA::CB::Calendar.weekday?(it) }
    rows = days.each_with_index.map do |day, index|
      close = start * (1 + (0.15 * Math.sin(index / 9.0)) + (0.04 * Math.sin(index * 1.7)) + (index / 2000.0))
      { "timestamp" => day.to_s, "open_price" => close * 0.99, "high_price" => close * 1.02,
        "low_price" => close * 0.98, "close_price" => close, "adj_close_price" => close, "volume" => 1_000 }
    end
    new({ ticker => rows })
  end

  def prices(ticker, from: nil, to: nil)
    @requests << { ticker:, from:, to: }
    (@rows[ticker] || []).select { (from.nil? || it["timestamp"] >= from.to_s) && (to.nil? || it["timestamp"] <= to.to_s) }
  end
end

# Builds bars whose four prices are fixed multiples of the given closes.
module Bars
  module_function

  def from_closes(closes, first: Date.new(2026, 1, 5))
    dates = SQA::CB::Calendar.trading_days(after: first.prev_day, count: closes.size)
    dates.zip(closes).map { |date, close| SQA::CB::Bar.new(date, close * 0.99, close * 1.02, close * 0.98, close.to_f) }
  end
end
