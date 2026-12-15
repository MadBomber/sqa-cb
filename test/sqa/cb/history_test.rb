# frozen_string_literal: true

require "test_helper"

class HistoryTest < Minitest::Test
  History = SQA::CB::History

  def setup
    @market = FakeMarket.growing("ibm", from: "2025-01-01", to: "2026-06-30")
  end

  def test_load_reads_bars_oldest_first
    history = History.load("IBM", market: @market)

    assert_equal "ibm", history.ticker
    assert_equal Date.new(2025, 1, 1), history.bars.first.date
    assert_equal Date.new(2026, 6, 30), history.last.date
  end

  def test_load_as_of_drops_later_bars
    history = History.load("ibm", market: @market, as_of: Date.new(2026, 3, 31))

    assert_equal Date.new(2026, 3, 31), history.last.date
    assert_equal "2026-03-31", @market.requests.last[:to]
  end

  def test_load_without_prices_raises
    error = assert_raises(SQA::CB::Error) { History.load("zzz", market: @market) }

    assert_match(/no prices stored for ZZZ/, error.message)
  end

  def test_changes_sit_between_bars
    history = History.new("x", Bars.from_closes([100, 110, 99]))

    assert_equal 2, history.changes.size
    history.changes.first.each { assert_in_delta 0.10, it }
    history.changes.last.each { assert_in_delta(-0.10, it) }
  end

  def test_upto_is_the_history_as_it_stood_at_a_bar
    history = History.new("x", Bars.from_closes([1, 2, 3, 4]))
    earlier = history.upto(1)

    assert_equal "x", earlier.ticker
    assert_equal history.bars.first(2), earlier.bars
    assert_equal history.changes.first(1), earlier.changes
    assert_empty history.upto(0).changes
  end

  def test_close_moves_are_the_fractional_changes_of_the_close
    history = History.new("x", Bars.from_closes([100, 110, 99]))

    assert_in_delta 0.10, history.close_moves[0]
    assert_in_delta(-0.10, history.close_moves[1])
  end

  def test_volatility_is_the_deviation_of_the_latest_close_moves
    history = History.new("x", Bars.from_closes([100, 110, 99, 108.9, 98.01]))

    assert_in_delta 0.10, history.volatility
    assert_in_delta 0.0, history.volatility(1)
    assert_in_delta 0.0, History.new("x", Bars.from_closes([100])).volatility
  end

  def test_trailing_change_is_the_move_of_the_close_over_the_latest_days
    history = History.new("x", Bars.from_closes([100, 50, 110, 121]))

    assert_in_delta 10.0, history.trailing_change(1)
    assert_in_delta 21.0, history.trailing_change(3)
    assert_in_delta 0.0, history.trailing_change(4)
  end

  def test_index_on_or_after
    history = History.new("x", Bars.from_closes([1, 2, 3], first: Date.new(2026, 1, 9))) # Fri, Mon, Tue

    assert_equal 0, history.index_on_or_after(Date.new(2026, 1, 1))
    assert_equal 1, history.index_on_or_after(Date.new(2026, 1, 10)) # Saturday -> Monday
    assert_nil history.index_on_or_after(Date.new(2026, 2, 1))
  end

  def test_anchor_index_is_the_first_bar_a_year_before_the_last
    history = History.load("ibm", market: @market)
    anchor  = history.bars[history.anchor_index(1)]

    assert_equal Date.new(2025, 6, 30), anchor.date
  end

  def test_anchor_index_is_nil_when_history_does_not_reach_back
    assert_nil History.load("ibm", market: @market).anchor_index(2)
  end
end
