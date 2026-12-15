# frozen_string_literal: true

require "test_helper"

class BacktestTest < Minitest::Test
  CB = SQA::CB

  def setup
    # Every column grows 1% a day, so a replay of last year is always right.
    @steady = CB.forecast("ibm", market: FakeMarket.growing("ibm", from: "2025-01-01", to: "2026-06-30"), days: 3, backtest: 10)
  end

  def bar(close, date = Date.new(2026, 6, 30)) = CB::Bar.new(date, close, close, close, close)

  def check(origin, predicted, actual, lead: 1)
    CB::Check.new(lead:, origin: bar(origin), predicted: bar(predicted), actual: bar(actual))
  end

  # A forecast whose backtest holds exactly the given checks.
  def scored(checks)
    backtest = CB::Backtest.new(@steady)
    backtest.instance_variable_set(:@checks, checks)
    backtest
  end

  def test_check_miss_is_a_signed_percent_of_the_actual
    high = check(100.0, 110.0, 100.0)

    assert_in_delta 10.0, high.miss_pct
    assert_in_delta(-20.0, check(100.0, 80.0, 100.0).miss_pct(:open))
    assert_in_delta 0.0, high.naive_miss_pct
    assert_in_delta 0.0, CB::Check.pct(5.0, 0.0)
  end

  def test_check_pairs_stop_where_the_actuals_do
    pairs = CB::Check.pairs(bar(100.0), [bar(101.0), bar(102.0), bar(103.0)], [bar(100.5), bar(99.0)])

    assert_equal [1, 2], pairs.map(&:lead)
    assert_equal([101.0, 102.0], pairs.map { it.predicted.close })
    assert_empty CB::Check.pairs(bar(100.0), [bar(101.0)], [])
  end

  def test_check_direction
    assert_predicate check(100.0, 105.0, 101.0), :direction_right?
    refute_predicate check(100.0, 105.0, 99.0), :direction_right?
    assert_predicate check(100.0, 100.0, 100.0), :direction_right?
  end

  def test_origins_are_the_last_bars_before_the_latest
    last = @steady.history.bars.size - 1

    assert_equal ((last - 10)...last).to_a, @steady.backtest.origins
  end

  def test_origins_stop_at_the_start_of_the_history
    short = CB.forecast("x", history: CB::History.new("x", Bars.from_closes([1, 2, 3])), backtest: 10)

    assert_equal [0, 1], short.backtest.origins
  end

  def test_checks_pair_each_projected_day_with_the_bar_that_followed
    bars   = @steady.history.bars
    index  = bars.size - 3
    checks = @steady.backtest.checks_from(index)

    assert_equal [1, 2], checks.map(&:lead)
    assert_equal bars[index], checks.first.origin
    assert_equal bars.last(2), checks.map(&:actual)
    checks.each { assert_in_delta it.actual.close, it.predicted.close, 1e-6 }
  end

  def test_a_past_forecast_never_sees_the_bars_it_is_checked_against
    index = @steady.history.bars.size - 3
    past  = @steady.from(index)

    assert_equal @steady.history.bars[index], past.start
    assert_equal index + 1, past.history.bars.size
  end

  def test_checks_from_is_empty_when_the_earlier_history_is_too_short
    assert_empty @steady.backtest.checks_from(5)
  end

  def test_a_steady_series_is_projected_exactly
    backtest = @steady.backtest

    assert_equal 10, backtest.count
    assert_equal [1, 2, 3], backtest.leads
    assert_equal 10 + 9 + 8, backtest.checks.size
    backtest.leads.each { assert_in_delta 0.0, backtest.reach(it), 1e-6 }
    assert_in_delta 100.0, backtest.hit_rate
    assert_in_delta 100.0, backtest.skill, 1e-6
  end

  def test_misses_are_scored_by_lead
    backtest = scored([check(100.0, 101.0, 100.0), check(100.0, 97.0, 100.0), check(100.0, 105.0, 100.0),
                       check(100.0, 110.0, 100.0, lead: 2)])

    assert_equal [1, 2], backtest.leads
    assert_in_delta 3.0, backtest.typical_miss(1)
    assert_in_delta 4.2, backtest.reach(1)
    assert_in_delta 5.0, backtest.reach(1, 1.0)
    assert_in_delta 10.0, backtest.reach(2)
    assert_nil backtest.reach(3)
    assert_nil backtest.typical_miss(3)
  end

  def test_hit_rate_and_skill
    # Projected +5 each time; the close went +10, +10, -10, +2.
    backtest = scored([check(100.0, 105.0, 110.0), check(100.0, 105.0, 110.0), check(100.0, 105.0, 90.0),
                       check(100.0, 105.0, 102.0)])
    model    = [5.0 / 110, 5.0 / 110, 15.0 / 90, 3.0 / 102].sum
    naive    = [10.0 / 110, 10.0 / 110, 10.0 / 90, 2.0 / 102].sum

    assert_in_delta 75.0, backtest.hit_rate
    assert_in_delta (1 - (model / naive)) * 100, backtest.skill, 1e-9
  end

  def test_skill_is_negative_when_no_change_would_have_done_better
    assert_operator scored([check(100.0, 110.0, 101.0)]).skill, :<, 0
    assert_in_delta 0.0, scored([check(100.0, 100.0, 100.0)]).skill
  end

  def test_nothing_to_check
    backtest = scored([])

    assert_empty backtest
    assert_nil backtest.hit_rate
    assert_nil backtest.skill
    assert_equal({ forecasts: 0, checks: 0, level: 0.8, hit_rate: nil, skill: nil, leads: [] }, backtest.to_h)
  end

  def test_to_h
    data = scored([check(100.0, 110.0, 100.0)]).to_h

    assert_equal 1, data[:forecasts]
    assert_equal [{ lead: 1, typical_miss: 10.0, reach: 10.0 }], data[:leads]
  end

  def test_hindcast_is_what_was_projected_for_the_recent_bars
    hindcast = @steady.hindcast

    assert_equal 5, hindcast.size
    hindcast.zip(@steady.recent).each { |projected, actual| assert_in_delta actual.close, projected.close, 1e-6 }
    assert_equal 2, @steady.hindcast(2).size
  end

  def test_hindcast_is_empty_without_enough_history
    brief = CB.forecast("x", history: CB::History.new("x", Bars.from_closes([1, 2, 3])))

    assert_empty brief.hindcast
    assert_empty @steady.from(8).hindcast
  end

  def test_ranges_widen_the_median_close_by_the_backtested_reach
    backtest = scored([check(100.0, 110.0, 100.0), check(100.0, 120.0, 100.0, lead: 2)])
    @steady.instance_variable_set(:@backtest, backtest)
    ranges = @steady.ranges
    closes = @steady.medians.map(&:close)

    assert_equal(@steady.dates, ranges.map { it[:date] })
    assert_in_delta closes[0] * 0.9, ranges[0][:low]
    assert_in_delta closes[0] * 1.1, ranges[0][:high]
    assert_in_delta closes[1] * 1.2, ranges[1][:high]
    assert_equal({ date: @steady.dates[2], reach: nil, low: nil, high: nil }, ranges[2])
  end
end
