# frozen_string_literal: true

require "test_helper"

class StatsCalendarBarTest < Minitest::Test
  CB = SQA::CB

  def test_median_of_odd_and_even_counts
    assert_equal 3, CB::Stats.median([5, 1, 3])
    assert_in_delta 2.5, CB::Stats.median([4, 1, 2, 3])
  end

  def test_mean
    assert_in_delta 2.5, CB::Stats.mean([1, 2, 3, 4])
  end

  def test_quantile_interpolates_between_neighbors
    values = [40, 10, 30, 20]

    assert_in_delta 10.0, CB::Stats.quantile(values, 0.0)
    assert_in_delta 25.0, CB::Stats.quantile(values, 0.5)
    assert_in_delta 34.0, CB::Stats.quantile(values, 0.8)
    assert_in_delta 40.0, CB::Stats.quantile(values, 1.0)
    assert_in_delta 7.0, CB::Stats.quantile([7], 0.8)
  end

  def test_change_pct
    assert_in_delta 25.0, CB::Stats.change_pct(80, 100)
    assert_in_delta(-50.0, CB::Stats.change_pct(100.0, 50.0))
    assert_in_delta 0.0, CB::Stats.change_pct(0, 5)
  end

  def test_deviation
    assert_in_delta 2.0, CB::Stats.deviation([1, 5, 1, 5])
    assert_in_delta 0.0, CB::Stats.deviation([4, 4])
  end

  def test_scale_is_mean_and_deviation
    assert_equal [3.0, 2.0], CB::Stats.scale([1, 5, 1, 5])
    assert_equal [4.0, 1.0], CB::Stats.scale([4, 4, 4])
  end

  def test_band
    assert_equal({ low: 1, median: 3, high: 5 }, CB::Stats.band([5, 1, 3]))
  end

  def test_record_rounds_numbers_and_prints_the_date
    day = { date: Date.new(2026, 7, 1), low: 1.23456, median: 2, high: 3.5 }

    assert_equal({ date: "2026-07-01", low: 1.2346, median: 2, high: 3.5 }, CB::Stats.record(day))
    assert_equal({ date: "2026-07-01", low: nil }, CB::Stats.record({ date: Date.new(2026, 7, 1), low: nil }))
  end

  def test_trading_days_skip_weekends
    friday = Date.new(2026, 12, 11)

    assert_equal %w[2026-12-14 2026-12-15 2026-12-16 2026-12-17 2026-12-18 2026-12-21],
                 CB::Calendar.trading_days(after: friday, count: 6).map(&:to_s)
  end

  def test_trading_days_start_after_the_given_date
    assert_equal [Date.new(2026, 12, 15)], CB::Calendar.trading_days(after: Date.new(2026, 12, 14), count: 1)
  end

  def test_bar_from_store_row
    bar = CB::Bar.from_row("timestamp" => "2026-01-05", "open_price" => 1, "high_price" => 2.5,
                           "low_price" => 0.5, "close_price" => 2, "volume" => 9)

    assert_equal Date.new(2026, 1, 5), bar.date
    assert_equal [1.0, 2.5, 0.5, 2.0], bar.prices
  end

  def test_bar_record_rounds_and_uses_iso_date
    bar = CB::Bar.new(Date.new(2026, 1, 5), 1.23456, 2.0, 0.5, 1.5)

    assert_equal({ date: "2026-01-05", open: 1.2346, high: 2.0, low: 0.5, close: 1.5 }, bar.to_record)
    assert_in_delta 1.23, bar.to_record(2)[:open]
  end
end
