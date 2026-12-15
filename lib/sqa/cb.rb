# frozen_string_literal: true

require "date"
require "sqa"
require "sqa/bi"

require_relative "cb/version"
require_relative "cb/launch_bundle"

module SQA
  # Crystal Ball: forward-looking OHLC projections built from a stock's own
  # past moves.
  #
  # The day-over-day percentage changes a stock made around the same time one
  # year ago are compounded forward from its latest bar, each price array
  # (open, high, low, close) on its own. Several source windows (around the
  # same date in each of the past `years` years) give several trends, and
  # the trends together give a low/median/high range per day.
  #
  # Price history comes from sqa's market store ({SQA::Store.market}); this
  # gem never opens sqa.db itself and downloads nothing unless asked to.
  #
  # These are replays of history, not predictions. Educational use only.
  #
  # @example Five windows around the same date one year ago
  #   forecast = SQA::CB.forecast("nvda", days: 21, trends: 5)
  #
  # @example The same date in each of the past five years, one trend per year
  #   forecast = SQA::CB.forecast("nvda", days: 21, years: 5, trends: 1)
  #   forecast.trends.first.closes     # => [181.9, 183.4, ...]
  #   forecast.envelope(:close).last   # => { date:, low:, median:, high: }
  #
  module CB
    class Error < StandardError; end

    # The price arrays that are projected, in the order every price list uses.
    COLUMNS = %i[open high low close].freeze

    # @param ticker [String]
    # @param options [Hash] see {Forecast#initialize}
    # @return [SQA::CB::Forecast]
    def self.forecast(ticker, **) = Forecast.new(ticker, **)

    # Updates the store's daily bars for each ticker through SQA::Stock.
    # A provider refusal (rate limit, unknown symbol) is reported and the
    # stored history is kept.
    #
    # @param tickers [Array<String>]
    # @param stock_class [Class] SQA::Stock or a stand-in taking ticker:
    # @param stderr [IO] where skipped refreshes are reported
    # @return [Array<String>] the tickers that refreshed
    def self.refresh(tickers, stock_class: SQA::Stock, stderr: $stderr)
      tickers.filter_map do |ticker|
        stock_class.new(ticker: ticker)
        ticker
      rescue StandardError => e
        stderr.puts "sqa-cb: refresh of #{ticker.upcase} skipped (#{e.class}); using stored prices"
        nil
      end
    end
  end
end

require_relative "cb/changes"
require_relative "cb/stats"
require_relative "cb/calendar"
require_relative "cb/bar"
require_relative "cb/history"
require_relative "cb/settings"
require_relative "cb/sources"
require_relative "cb/similar"
require_relative "cb/trend"
require_relative "cb/calibration"
require_relative "cb/backtest"
require_relative "cb/outlook"
require_relative "cb/forecast"
require_relative "cb/report"
require_relative "cb/cli"
