# frozen_string_literal: true

require "test_helper"

class ForecastTest < Minitest::Test
  CB = SQA::CB

  def setup
    # Every column grows 1% a day, so every replayed trend does too.
    @market = FakeMarket.growing("ibm", from: "2025-01-01", to: "2026-06-30")
  end

  def forecast(**) = CB.forecast("IBM", market: @market, **)

  def test_trend_projects_each_column_from_the_start_bar
    start  = CB::Bar.new(Date.new(2026, 6, 30), 10.0, 20.0, 5.0, 8.0)
    window = CB::Window.new(label: "w", from: Date.new(2025, 7, 1), to: Date.new(2025, 7, 2),
                            changes: [[0.10, 0.0, -0.20, 0.50], [0.10, 0.50, 0.0, -0.50]])
    trend  = CB::Trend.project(window, start, [Date.new(2026, 7, 1), Date.new(2026, 7, 2)])

    assert_equal [Date.new(2026, 7, 1), Date.new(2026, 7, 2)], trend.dates
    [[11.0, 12.1], [20.0, 30.0], [4.0, 4.0], [12.0, 6.0]].zip(%i[opens highs lows closes]).each do |expected, reader|
      expected.zip(trend.public_send(reader)).each { |want, got| assert_in_delta want, got }
    end
    assert_in_delta(-25.0, trend.change_pct)
    assert_in_delta 50.0, trend.change_pct(:high)
    assert_equal "2025-07-01", trend.to_record[:source_from]
    assert_raises(ArgumentError) { trend.column(:volume) }
  end

  def test_forecast_starts_from_the_latest_bar_and_projects_weekdays
    result = forecast(days: 5)

    assert_equal "ibm", result.ticker
    assert_equal Date.new(2026, 6, 30), result.start.date
    assert_equal %w[2026-07-01 2026-07-02 2026-07-03 2026-07-06 2026-07-07], result.dates.map(&:to_s)
  end

  def test_replayed_trends_compound_the_historical_daily_change
    result = forecast(days: 5, trends: 3)
    start  = result.start

    assert_equal 3, result.trends.size
    result.trends.each do |trend|
      CB::COLUMNS.each { assert_in_delta start.public_send(it) * (1.01**5), trend.final.public_send(it), 1e-6 }
      assert_in_delta ((1.01**5) - 1) * 100, trend.change_pct, 1e-6
    end
  end

  def test_envelope_gives_the_spread_per_day
    envelope = forecast(days: 3).envelope(:high)

    assert_equal 3, envelope.size
    assert_equal %i[date low median high], envelope.first.keys
    assert_in_delta envelope.last[:low], envelope.last[:high], 1e-6
    assert_in_delta forecast.start.high * (1.01**3), envelope.last[:median], 1e-6
  end

  def test_recent_is_the_latest_real_bars_ending_with_the_start
    result = forecast(days: 2)

    assert_equal(%w[2026-06-24 2026-06-25 2026-06-26 2026-06-29 2026-06-30], result.recent.map { it.date.to_s })
    assert_equal result.start, result.recent.last
    assert_equal 2, result.recent(2).size
  end

  def test_medians_take_each_column_on_its_own
    market = FakeMarket.new("x" => [])
    result = CB.forecast("x", market:, days: 1, trends: 3)
    start  = CB::Bar.new(Date.new(2026, 6, 30), 10.0, 10.0, 10.0, 10.0)
    paths  = [[11.0, 30.0, 5.0, 9.0], [12.0, 20.0, 6.0, 8.0], [13.0, 10.0, 4.0, 7.0]]
    trends = paths.map { CB::Trend.new(label: "t", source_from: start.date, source_to: start.date, start:, bars: [CB::Bar.new(Date.new(2026, 7, 1), *it)]) }
    result.instance_variable_set(:@trends, trends)
    result.instance_variable_set(:@dates, [Date.new(2026, 7, 1)])

    assert_equal [CB::Bar.new(Date.new(2026, 7, 1), 12.0, 20.0, 5.0, 8.0)], result.medians
  end

  def test_medians_have_one_bar_per_projected_day
    result = forecast(days: 4)

    assert_equal result.dates, result.medians.map(&:date)
    assert_in_delta result.start.close * (1.01**4), result.medians.last.close, 1e-6
  end

  # A forecast whose backtest learned exactly the given weight.
  def weighted(weight, **)
    result      = forecast(**)
    calibration = CB::Calibration.new([])
    calibration.instance_variable_set(:@weight, weight)
    result.backtest.instance_variable_set(:@calibration, calibration)
    result
  end

  def test_shrunk_keeps_the_weighted_share_of_each_projected_move
    half  = weighted(0.5, days: 4)
    start = half.start

    half.shrunk.zip(half.medians).each do |shrunk, median|
      CB::COLUMNS.each do |name|
        assert_in_delta (start.public_send(name) + median.public_send(name)) / 2, shrunk.public_send(name), 1e-9
      end
      assert_equal median.date, shrunk.date
    end
  end

  def test_no_weight_means_no_change_and_full_weight_means_the_medians
    flat = weighted(0.0, days: 3)
    full = weighted(1.0, days: 3)

    assert(flat.shrunk.all? { it.prices == flat.start.prices })
    full.shrunk.zip(full.medians).each { |shrunk, median| assert_in_delta median.close, shrunk.close, 1e-9 }
  end

  def test_weight_comes_from_the_backtest
    assert_in_delta 1.0, forecast(days: 3, backtest: 20).weight, 1e-6
  end

  def test_ranges_bracket_each_shrunk_close
    market = FakeMarket.wavy("ibm", from: "2023-01-02", to: "2026-06-30")
    result = CB.forecast("ibm", market:, days: 5, backtest: 80)

    result.ranges.zip(result.shrunk).each do |range, bar|
      assert_equal bar.date, range[:date]
      assert_operator range[:low], :<, range[:high]
      assert_includes (range[:low]..range[:high]), bar.close
    end
  end

  def test_ranges_are_empty_while_the_backtest_knows_too_little
    assert_equal [nil, nil], weighted(0.5, days: 2).ranges.first.values_at(:low, :high)
  end

  def test_as_of_projects_from_an_earlier_bar
    result = forecast(days: 2, as_of: "2026-03-31")

    assert_equal Date.new(2026, 3, 31), result.start.date
    assert_equal Date.new(2026, 4, 1), result.dates.first
  end

  def test_to_h_is_plain_data
    data = forecast(days: 2, trends: 1).to_h

    assert_equal "ibm", data[:ticker]
    assert_equal "2026-06-30", data[:as_of]
    assert_equal 1, data[:years]
    assert_equal 2, data[:trends].first[:bars].size
    assert_equal 5, data[:recent].size
    assert_equal 5, data[:hindcast].size
    assert_equal %i[date low high], data[:ranges].first.keys
    assert_in_delta 1.0, data[:weight]
    assert_equal 2, data[:shrunk].size
    assert_equal 128, data[:backtest][:forecasts]
    assert_equal "Mild up", data[:outlook][:most_likely]
    assert_equal(%w[2026-07-01 2026-07-02], data[:median].map { it[:date] })
    assert_equal CB::COLUMNS, data[:envelope].keys
    assert_equal "2026-07-01", data[:envelope][:close].first[:date]
    assert_kind_of String, JSON.generate(data)
  end

  def test_bad_options_raise
    assert_raises(ArgumentError) { forecast(days: 0) }
    assert_raises(CB::Error) { CB.forecast("zzz", market: @market).trends }
  end

  def test_refresh_reports_failures_and_keeps_going
    stderr = StringIO.new
    stock  = Class.new do
      def initialize(ticker:)
        raise "rate limited" if ticker == "bad"
      end
    end

    assert_equal %w[ibm], CB.refresh(%w[ibm bad], stock_class: stock, stderr: stderr)
    assert_match(/refresh of BAD skipped \(RuntimeError\)/, stderr.string)
  end
end
