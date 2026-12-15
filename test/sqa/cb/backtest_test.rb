# frozen_string_literal: true

require "test_helper"

class BacktestTest < Minitest::Test
  CB = SQA::CB

  def setup
    # Every column grows 1% a day, so a replay of last year is always right.
    @steady = CB.forecast("ibm", market: FakeMarket.growing("ibm", from: "2025-01-01", to: "2026-06-30"), days: 3, backtest: 10)
  end

  def bar(close, date = Date.new(2026, 6, 30)) = CB::Bar.new(date, close, close, close, close)

  def check(origin, predicted, actual, lead: 1, index: 0, volatility: 0.02)
    CB::Check.new(lead:, index:, origin: bar(origin), predicted: bar(predicted), actual: bar(actual), volatility:)
  end

  # A backtest that holds exactly the given checks.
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

  def test_check_returns_and_when_it_became_known
    made = check(100.0, 110.0, 95.0, lead: 3, index: 40)

    assert_in_delta 0.10, made.projected_return
    assert_in_delta(-0.05, made.actual_return)
    assert_equal 43, made.known_at
  end

  def test_check_pairs_stop_where_the_actuals_do
    past  = @steady.from(@steady.history.bars.size - 3)
    pairs = CB::Check.pairs(past, @steady.history.bars.last(2))

    assert_equal [1, 2], pairs.map(&:lead)
    assert_equal [past.history.bars.size - 1], pairs.map(&:index).uniq
    assert_equal past.start, pairs.first.origin
    assert_equal past.medians.first(2), pairs.map(&:predicted)
    assert_in_delta past.history.volatility, pairs.first.volatility
    assert_empty CB::Check.pairs(past, [])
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
    backtest.leads.each { assert_in_delta 0.0, backtest.typical_miss(it), 1e-6 }
    assert_in_delta 100.0, backtest.hit_rate
    assert_in_delta 100.0, backtest.skill, 1e-6
    assert_in_delta 1.0, backtest.calibration.weight, 1e-6
  end

  def test_typical_miss_is_by_lead
    backtest = scored([check(100.0, 101.0, 100.0), check(100.0, 97.0, 100.0), check(100.0, 105.0, 100.0),
                       check(100.0, 110.0, 100.0, lead: 2)])

    assert_equal [1, 2], backtest.leads
    assert_in_delta 3.0, backtest.typical_miss(1)
    assert_in_delta 10.0, backtest.typical_miss(2)
    assert_nil backtest.typical_miss(3)
  end

  def test_hit_rate_and_skill
    # Projected +5 each time; the close went +10, +10, -10, +2.
    backtest = scored([check(100.0, 105.0, 110.0), check(100.0, 105.0, 110.0), check(100.0, 105.0, 90.0),
                       check(100.0, 105.0, 102.0)])
    model    = [5.0 / 110, 5.0 / 110, 15.0 / 90, 3.0 / 102].sum
    naive    = [10.0 / 110, 10.0 / 110, 10.0 / 90, 2.0 / 102].sum

    assert_in_delta 75.0, backtest.hit_rate
    assert_in_delta naive / 4 * 100, backtest.naive_miss, 1e-9
    assert_in_delta (1 - (model / naive)) * 100, backtest.skill, 1e-9
  end

  def test_skill_is_negative_when_no_change_would_have_done_better
    assert_operator scored([check(100.0, 110.0, 101.0)]).skill, :<, 0
    assert_in_delta 0.0, scored([check(100.0, 100.0, 100.0)]).skill
  end

  def test_gain
    assert_in_delta 25.0, CB::Backtest.gain(3.0, 4.0)
    assert_in_delta(-50.0, CB::Backtest.gain(6.0, 4.0))
    assert_in_delta 0.0, CB::Backtest.gain(6.0, 0.0)
  end

  def test_trials_are_shrunk_only_by_what_was_known_at_the_time
    # The first forecast (bar 10) was exactly right, and that was known at
    # bar 11, when the second was made.
    first  = check(100.0, 110.0, 110.0, index: 10)
    second = check(200.0, 220.0, 210.0, index: 11)
    blind, informed = scored([first, second]).trials

    assert_equal first, blind.check
    assert_in_delta 100.0, blind.center
    assert_in_delta 220.0, informed.center
    assert_nil blind.low
  end

  def test_a_trial_does_not_learn_from_checks_that_were_still_open
    slow  = check(100.0, 110.0, 110.0, lead: 5, index: 10)
    later = check(200.0, 220.0, 210.0, index: 12)
    trial = scored([slow, later]).trials.last

    assert_in_delta 200.0, trial.center
  end

  def test_trial_miss_width_and_whether_it_held
    made   = check(100.0, 110.0, 104.0)
    inside = CB::Trial.new(check: made, center: 102.0, low: 100.0, high: 105.0)
    missed = CB::Trial.new(check: made, center: 102.0, low: 90.0, high: 103.0)
    blind  = CB::Trial.new(check: made, center: 102.0, low: nil, high: nil)

    assert_in_delta 2.0 / 104 * 100, inside.miss
    assert_predicate inside, :held?
    refute_predicate missed, :held?
    refute_predicate blind, :held?
    assert_in_delta 5.0 / 102 * 100, inside.width
    assert_nil blind.width
  end

  def test_shrunk_skill_and_coverage_come_from_the_trials
    made     = check(100.0, 110.0, 104.0)
    backtest = scored([made, made, made])
    backtest.instance_variable_set(:@trials, [CB::Trial.new(check: made, center: 102.0, low: 100.0, high: 105.0),
                                              CB::Trial.new(check: made, center: 102.0, low: 90.0, high: 103.0),
                                              CB::Trial.new(check: made, center: 102.0, low: nil, high: nil)])

    assert_in_delta 50.0, backtest.shrunk_skill
    assert_equal({ held: 50.0, trials: 2 }, backtest.coverage)
  end

  def test_coverage_is_nil_until_some_trial_has_a_range
    assert_nil scored([check(100.0, 110.0, 104.0)]).coverage
  end

  def test_nothing_to_check
    backtest = scored([])

    assert_empty backtest
    assert_nil backtest.hit_rate
    assert_nil backtest.skill
    assert_nil backtest.shrunk_skill
    assert_nil backtest.coverage
    assert_equal({ forecasts: 0, checks: 0, hit_rate: nil, skill: nil, weight: 0.0, shrunk_skill: nil,
                   level: 0.8, coverage: nil, leads: [] }, backtest.to_h)
  end

  def test_to_h
    data = scored([check(100.0, 110.0, 100.0)]).to_h

    assert_equal 1, data[:forecasts]
    assert_in_delta 0.0, data[:weight]
    assert_equal [{ lead: 1, typical_miss: 10.0 }], data[:leads]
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
end
