# frozen_string_literal: true

require "test_helper"

class SimilarTest < Minitest::Test
  CB = SQA::CB
  Similar = SQA::CB::Similar
  Shape = SQA::CB::Similar::Shape

  # Closes built from daily percentage moves, so the moves are known exactly.
  def history(moves, start: 100.0)
    closes = moves.each_with_object([start]) { |move, built| built << (built.last * (1 + (move / 100.0))) }
    CB::History.new("x", Bars.from_closes(closes, first: Date.new(2020, 1, 1)))
  end

  def picker(history, **) = Similar.new(history, CB::Settings.build(mode: :similar, years: 50, **))

  # Quiet noise, a marked stretch followed by a marked aftermath, more
  # noise, then the marked stretch again as the latest days.
  def repeating
    noise  = Array.new(40) { |index| ((index * 7) % 5) - 2.0 }
    marked = [3.0, -4.0, 5.0, -1.0, 2.0]
    after  = [6.0, -6.0, 1.5]
    @after = after
    history(noise + marked + after + noise.reverse + marked)
  end

  def test_shape_divides_by_volatility_and_accumulates
    shape = Shape.of([0.01, -0.01, 0.01, -0.01])

    assert_in_delta 0.01, shape.volatility
    [1.0, 0.0, 1.0, 0.0].zip(shape.path).each { |want, got| assert_in_delta want, got }
  end

  def test_shape_of_a_flat_stretch_keeps_its_moves
    shape = Shape.of([0.02, 0.02])

    assert_in_delta 0.0, shape.volatility
    assert_in_delta 0.04, shape.path.last
  end

  def test_shapes_that_differ_only_in_size_are_the_same
    small = Shape.of([0.01, -0.02, 0.03])
    large = Shape.of([0.03, -0.06, 0.09])

    assert_in_delta 0.0, small.distance(large), 1e-9
    assert_operator small.distance(Shape.of([-0.01, 0.02, -0.03])), :>, 1.0
  end

  def test_factor_is_the_volatility_ratio_within_limits
    calm  = Shape.of([0.01, -0.01])
    wild  = Shape.of([0.015, -0.015])
    still = Shape.of([0.02, 0.02])

    assert_in_delta 1.5, wild.factor(calm)
    assert_in_delta 2.0, Shape.of([0.09, -0.09]).factor(calm)
    assert_in_delta 0.5, calm.factor(Shape.of([0.09, -0.09]))
    assert_in_delta 1.0, calm.factor(still)
    assert_in_delta 1.0, still.factor(calm)
    assert_in_delta 1.0, Shape.of([0.01, 0.01 + 1e-17]).factor(Shape.of([0.02, 0.02 + 3e-17]))
  end

  def test_scaled_multiplies_every_change
    assert_equal [[0.02, -0.04], [0.0, 0.06]], Similar.scaled([[0.01, -0.02], [0.0, 0.03]], 2.0)
  end

  def test_the_closest_match_replays_what_followed_the_same_stretch
    found  = picker(repeating, lookback: 5, days: 3, trends: 1).windows.first
    replay = found.changes.map { it.last * 100 }

    assert_equal "like1", found.label
    @after.zip(replay).each { |want, got| assert_in_delta want, got, 1e-9 }
  end

  def test_the_window_dates_are_the_days_that_followed_the_match
    past   = repeating
    found  = picker(past, lookback: 5, days: 3, trends: 1).windows.first

    assert_equal past.bars[46].date, found.from
    assert_equal past.bars[48].date, found.to
  end

  def test_replayed_moves_are_scaled_to_todays_volatility
    doubled = history(Array.new(40) { |index| ((index * 7) % 5) - 2.0 } + [1.5, -2.0, 2.5, -0.5, 1.0] + [6.0, -6.0, 1.5] +
                      Array.new(40) { |index| ((index * 3) % 5) - 2.0 } + [3.0, -4.0, 5.0, -1.0, 2.0])
    found   = picker(doubled, lookback: 5, days: 3, trends: 1).windows.first

    [12.0, -12.0, 3.0].zip(found.changes.map { it.last * 100 }).each { |want, got| assert_in_delta want, got, 0.2 }
  end

  def test_candidates_leave_room_for_a_stretch_before_and_a_period_after
    past = history(Array.new(60) { |index| (index % 3) - 1.0 })

    assert_equal 5..55, picker(past, lookback: 5, days: 3).candidates
    assert_equal 5..50, picker(past, lookback: 5, days: 10).candidates
  end

  def test_candidates_stay_within_the_years_searched
    market = FakeMarket.wavy("ibm", from: "2022-01-03", to: "2026-06-30")
    past   = CB::History.load("ibm", market:)
    floor  = past.anchor_index(1)

    assert_equal floor, Similar.new(past, CB::Settings.build(mode: :similar, years: 1)).candidates.first
    assert_equal 21, Similar.new(past, CB::Settings.build(mode: :similar, years: 20)).candidates.first
  end

  def test_pick_keeps_matches_apart
    chooser = picker(history([1.0] * 30), trends: 3, step: 5)

    assert_equal [50, 44, 56], chooser.pick([50, 52, 48, 44, 54, 56, 70])
    assert_empty chooser.pick([])
  end

  def test_windows_never_reach_past_the_history_given
    past    = CB::History.load("ibm", market: FakeMarket.wavy("ibm", from: "2022-01-03", to: "2026-06-30"))
    earlier = past.upto(past.bars.size - 100)
    windows = picker(earlier, trends: 8).windows

    assert_equal 8, windows.size
    assert(windows.all? { it.to <= earlier.last.date })
    assert_equal windows.map(&:from), picker(past.upto(past.bars.size - 100), trends: 8).windows.map(&:from)
  end

  def test_shapes_are_shared_with_earlier_views_of_the_history
    past = history(Array.new(60) { |index| (index % 4) - 1.5 })
    picker(past.upto(40), lookback: 5, days: 3).windows

    assert_same past.shapes(5), past.upto(40).shapes(5)
    refute_empty past.shapes(5).compact
  end

  def test_too_little_history_raises
    error = assert_raises(CB::Error) { picker(history([1.0, 2.0, 1.0]), lookback: 5, days: 3).windows }

    assert_match(/X history \(from 2020-01-01\) is too short to find stretches like the last 5 days/, error.message)
  end

  def test_forecast_in_similar_mode
    market = FakeMarket.wavy("ibm", from: "2022-01-03", to: "2026-06-30")
    result = CB.forecast("ibm", market:, mode: :similar, years: 5, days: 5, backtest: 40)

    assert_equal %w[like1 like2 like3 like4 like5], result.trends.map(&:label)
    assert_equal 5, result.medians.size
    assert_equal :calendar, result.rival.settings.mode
    assert_equal result.history, result.rival.history
    assert_equal 40, result.backtest.count
  end
end
