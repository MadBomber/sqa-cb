# frozen_string_literal: true

require "test_helper"

class SettingsTest < Minitest::Test
  Settings = SQA::CB::Settings

  def test_defaults
    assert_equal({ days: 21, trends: 5, step: 5, years: 1, mode: :calendar, lookback: 21, backtest: 250, as_of: nil },
                 Settings.build.to_h)
  end

  def test_overrides_and_date_coercion
    settings = Settings.build(days: 10, as_of: "2026-06-30")

    assert_equal 10, settings.days
    assert_equal Date.new(2026, 6, 30), settings.as_of
  end

  def test_unknown_option_raises
    assert_raises(ArgumentError) { Settings.build(horizon: 3) }
  end

  def test_mode
    assert_equal :similar, Settings.build(mode: :similar).mode

    error = assert_raises(ArgumentError) { Settings.build(mode: :tarot) }

    assert_match(/mode must be one of calendar, similar \(got :tarot\)/, error.message)
  end

  def test_counts_must_be_positive_whole_numbers
    %i[days trends step years lookback backtest].each do |name|
      [0, -1, 2.5, "3"].each do |value|
        error = assert_raises(ArgumentError) { Settings.build(name => value) }

        assert_match(/#{name} must be a positive whole number/, error.message)
      end
    end
  end
end
