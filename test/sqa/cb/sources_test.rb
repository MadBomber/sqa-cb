# frozen_string_literal: true

require "test_helper"

class SourcesTest < Minitest::Test
  CB = SQA::CB

  def setup
    @history = CB::History.load("ibm", market: FakeMarket.growing("ibm", from: "2025-01-01", to: "2026-06-30"))
    @anchor  = @history.anchor_index(1)
  end

  def replay(**) = CB::Replay.new(@history, CB::Settings.build(**))

  def test_replay_offsets_are_centered_on_the_anchor
    assert_equal [-10, -5, 0, 5, 10], replay.offsets
    assert_equal [-3, 0, 3, 6], replay(trends: 4, step: 3).offsets
    assert_equal [0], replay(trends: 1).offsets
  end

  def test_replay_window_holds_the_moves_following_its_start
    window = replay(days: 10).window(@anchor, 1, 0)

    assert_equal "1y+0d", window.label
    assert_equal @history.bars[@anchor + 1].date, window.from
    assert_equal @history.bars[@anchor + 10].date, window.to
    assert_equal @history.changes[@anchor, 10], window.changes
  end

  def test_replay_window_shifts_by_its_offset
    window = replay(days: 10).window(@anchor, 2, -5)

    assert_equal "2y-5d", window.label
    assert_equal @history.bars[@anchor - 4].date, window.from
    assert_equal 10, window.changes.size
  end

  def test_replay_window_is_nil_when_history_cannot_fill_it
    assert_nil replay(days: 10).window(@anchor, 1, -(@anchor + 1))
    assert_nil replay(days: 10).window(@anchor, 1, @history.changes.size)
  end

  def test_replay_windows_leave_out_the_ones_that_do_not_fit
    labels = replay(days: 10, trends: 3, step: @anchor + 1).windows.map(&:label)

    assert_equal ["1y+0d", "1y+#{@anchor + 1}d"], labels
  end

  def test_replay_windows_raise_when_none_fit
    error = assert_raises(CB::Error) { replay(days: 5_000).windows }

    assert_match(/IBM history \(from 2025-01-01\) is too short for a 5000-day replay/, error.message)
  end

  def test_replay_covers_the_same_date_in_each_past_year
    history = CB::History.load("ibm", market: FakeMarket.growing("ibm", from: "2023-01-02", to: "2026-06-30"))
    windows = CB::Replay.new(history, CB::Settings.build(days: 5, trends: 1, years: 3)).windows

    assert_equal %w[1y+0d 2y+0d 3y+0d], windows.map(&:label)
    # 2024-06-30 fell on a Sunday, so that year anchors on Monday the 1st.
    assert_equal(%w[2025-07-01 2024-07-02 2023-07-03], windows.map { it.from.to_s })
  end

  def test_replay_gives_every_year_its_own_windows
    history = CB::History.load("ibm", market: FakeMarket.growing("ibm", from: "2023-01-02", to: "2026-06-30"))
    labels  = CB::Replay.new(history, CB::Settings.build(days: 5, trends: 3, years: 2)).windows.map(&:label)

    assert_equal %w[1y-5d 1y+0d 1y+5d 2y-5d 2y+0d 2y+5d], labels
  end

  def test_replay_leaves_out_years_the_history_does_not_reach
    assert_equal %w[1y+0d], replay(days: 5, trends: 1, years: 4).windows.map(&:label)
    assert_empty replay.year_windows(2)
  end
end
