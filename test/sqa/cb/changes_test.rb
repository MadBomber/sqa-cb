# frozen_string_literal: true

require "test_helper"

class ChangesTest < Minitest::Test
  Changes = SQA::CB::Changes

  def test_between_is_the_fractional_move_of_each_column
    change = Changes.between([100.0, 200.0, 50.0, 10.0], [110.0, 190.0, 50.0, 12.5])

    [0.10, -0.05, 0.0, 0.25].zip(change).each { |expected, actual| assert_in_delta expected, actual }
  end

  def test_between_treats_a_zero_previous_price_as_no_move
    assert_equal [0.0], Changes.between([0.0], [5.0])
  end

  def test_apply_moves_each_column_by_its_own_change
    prices = Changes.apply([100.0, 200.0], [0.10, -0.50])

    assert_in_delta 110.0, prices[0]
    assert_in_delta 100.0, prices[1]
  end

  def test_blend_moves_each_column_part_of_the_way
    assert_equal [100.0, 50.0], SQA::CB::Changes.blend([100.0, 50.0], [120.0, 40.0], 0.0)
    assert_equal [105.0, 47.5], SQA::CB::Changes.blend([100.0, 50.0], [120.0, 40.0], 0.25)
    assert_equal [120.0, 40.0], SQA::CB::Changes.blend([100.0, 50.0], [120.0, 40.0], 1.0)
  end

  def test_series_has_one_change_per_row_after_the_first
    series = Changes.series([[100.0], [110.0], [99.0]])

    assert_equal 2, series.size
    assert_in_delta 0.10, series[0][0]
    assert_in_delta(-0.10, series[1][0])
  end

  def test_series_of_a_single_row_is_empty
    assert_empty Changes.series([[100.0]])
  end

  def test_compound_chains_changes_from_the_start
    path = Changes.compound([100.0], [[0.10], [0.10], [-0.50]])

    [110.0, 121.0, 60.5].zip(path).each { |expected, actual| assert_in_delta expected, actual[0] }
  end

  def test_compound_replays_a_series_onto_another_start
    rows = [[10.0, 20.0], [11.0, 19.0], [12.1, 20.9]]
    path = Changes.compound([100.0, 100.0], Changes.series(rows))

    assert_in_delta 121.0, path.last[0]
    assert_in_delta 104.5, path.last[1]
  end
end
