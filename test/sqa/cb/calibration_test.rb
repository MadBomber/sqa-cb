# frozen_string_literal: true

require "test_helper"

class CalibrationTest < Minitest::Test
  CB = SQA::CB
  Calibration = SQA::CB::Calibration

  def bar(close) = CB::Bar.new(Date.new(2026, 6, 30), close, close, close, close)

  # A check from a close of 100: projected and actual changes in percent.
  def check(projected, actual, lead: 1, volatility: 0.02)
    CB::Check.new(lead:, index: 0, origin: bar(100.0), predicted: bar(100.0 + projected),
                  actual: bar(100.0 + actual), volatility:)
  end

  def test_weight_is_the_share_of_the_projected_move_that_came_true
    assert_in_delta 0.5, Calibration.new([check(10, 5), check(-10, -5)]).weight
    assert_in_delta 0.25, Calibration.new([check(10, 5), check(10, 0)]).weight
  end

  def test_weight_stays_between_no_change_and_the_replay_as_it_stands
    assert_in_delta 0.0, Calibration.new([check(10, -5), check(-10, 5)]).weight
    assert_in_delta 1.0, Calibration.new([check(10, 30)]).weight
  end

  def test_weight_is_zero_with_nothing_to_learn_from
    assert_in_delta 0.0, Calibration.new([]).weight
    assert_in_delta 0.0, Calibration.new([check(0, 5)]).weight
  end

  def test_center_keeps_the_weighted_share_of_the_projected_move
    weight = Calibration.new([check(10, 5)]).weight

    assert_in_delta 105.0, check(10, 0).shrunk(weight)
    assert_in_delta 90.0, check(-20, 0).shrunk(weight)
  end

  def test_residual_is_measured_in_volatilities
    weight = Calibration.new([check(10, 5)]).weight

    assert_in_delta 0.0, check(10, 5).residual(weight)
    assert_in_delta 1.0, check(10, 7.1).residual(weight)
    assert_in_delta 0.5, check(10, 7.1, volatility: 0.04).residual(weight)
    assert_equal({ 1 => [0.0] }, Calibration.new([check(10, 5)]).residuals)
  end

  def test_unit_falls_back_when_the_close_did_not_vary
    assert_in_delta 0.02, Calibration.unit(0.02)
    assert_in_delta 1.0, Calibration.unit(0.0)
    assert_in_delta 1.0, Calibration.unit(1e-17)
  end

  # Eleven checks with no projected move whose actual changes run -5% to +5%:
  # the weight is 0 and, at 1% volatility, the residuals are -5 .. 5.
  def spread(lead: 1) = (-5..5).map { check(0, it, lead:, volatility: 0.01) }

  def test_bounds_hold_the_middle_share_of_the_residuals
    band = Calibration.new(spread).bounds(1)
    all  = Calibration.new(spread).bounds(1, 1.0)

    assert_in_delta(-4.0, band.low)
    assert_in_delta 4.0, band.high
    assert_in_delta(-5.0, all.low)
    assert_in_delta 5.0, all.high
  end

  def test_bounds_need_enough_residuals_at_that_lead
    assert_nil Calibration.new(spread.first(9)).bounds(1)
    assert_nil Calibration.new(spread).bounds(2)
    refute_nil Calibration.new(spread(lead: 2)).bounds(2)
  end

  def test_range_scales_with_the_volatility_now
    known = Calibration.new(spread)

    calm = known.range(200.0, 1, 0.01)
    wild = known.range(200.0, 1, 0.02)

    assert_in_delta 192.0, calm[:low]
    assert_in_delta 208.0, calm[:high]
    assert_in_delta 184.0, wild[:low]
    assert_in_delta 216.0, wild[:high]
  end

  def test_range_is_empty_while_too_little_is_known
    assert_equal({ low: nil, high: nil }, Calibration.new(spread).range(200.0, 2, 0.01))
  end

  def test_trial_shrinks_and_ranges_a_check_it_did_not_learn_from
    trial = CB::Trial.from(check(10, 3, volatility: 0.01), Calibration.new(spread))

    assert_in_delta 100.0, trial.center
    assert_in_delta 96.0, trial.low
    assert_in_delta 104.0, trial.high
    assert_predicate trial, :held?
  end
end
