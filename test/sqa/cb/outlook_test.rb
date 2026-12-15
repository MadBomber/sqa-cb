# frozen_string_literal: true

require "test_helper"

class OutlookTest < Minitest::Test
  CB = SQA::CB
  Outlook = SQA::CB::Outlook

  def setup
    # Every column grows 1% a day: every period ends the same way.
    @steady = CB.forecast("ibm", market: FakeMarket.growing("ibm", from: "2025-01-01", to: "2026-06-30"), days: 3, backtest: 60)
    @wavy   = CB.forecast("ibm", market: FakeMarket.wavy("ibm", from: "2024-01-01", to: "2026-06-30"), days: 5, backtest: 120)
  end

  def sample(change, features = [change, 1.0, 0.0]) = Outlook::Sample.new(features:, change:)

  # An outlook whose samples are exactly the ones given.
  def with_samples(samples)
    outlook = Outlook.new(@steady)
    outlook.instance_variable_set(:@samples, samples)
    outlook
  end

  def test_features_are_the_projected_change_the_spread_and_the_change_just_past
    grown = ((1.01**3) - 1) * 100
    projected, spread, past = Outlook.features(@steady)

    assert_in_delta grown, projected, 1e-6
    assert_in_delta 0.0, spread, 1e-6
    assert_in_delta grown, past, 1e-6
  end

  def test_origins_are_the_bars_whose_period_has_finished
    last = @steady.history.bars.size - 1

    assert_equal ((last - 3 - 59)..(last - 3)).to_a, @steady.outlook.origins
  end

  def test_origins_are_empty_when_no_period_has_finished
    brief = CB.forecast("x", history: CB::History.new("x", Bars.from_closes([1, 2, 3])), days: 5)

    assert_empty brief.outlook.origins
    refute_predicate brief.outlook, :available?
  end

  def test_sample_pairs_a_past_projection_with_what_the_close_did
    bars  = @steady.history.bars
    index = bars.size - 10
    found = @steady.outlook.sample(index)

    assert_equal Outlook.features(@steady.from(index)), found.features
    assert_in_delta ((bars[index + 3].close / bars[index].close) - 1) * 100, found.change, 1e-9
  end

  def test_sample_is_nil_when_the_earlier_history_is_too_short
    assert_nil @steady.outlook.sample(5)
  end

  def test_buckets_are_sized_to_the_typical_move
    outlook = with_samples([sample(-4.0), sample(2.0), sample(6.0)])

    assert_in_delta 4.0, outlook.unit
    assert_equal [-6.0, -2.0, 2.0, 6.0], outlook.cuts
    # A change exactly on a cut belongs to the outcome below it.
    assert_equal([-2, -2, -1, -1, 0, 1, 1, 2], [-7, -6, -3, -2, 2, 2.1, 6, 6.1].map { outlook.outcome(it) })
  end

  def test_a_close_that_never_moved_is_flat
    outlook = with_samples([sample(0.0), sample(0.0)])

    assert_equal 0, outlook.outcome(0.0)
    assert_equal 2, outlook.outcome(1.0)
    assert_equal(-2, outlook.outcome(-1.0))
  end

  def test_features_are_standardized_against_the_samples
    outlook = with_samples([sample(1.0, [1.0, 5.0, 0.0]), sample(1.0, [3.0, 5.0, 0.0])])

    assert_equal [[2.0, 1.0], [5.0, 1.0], [0.0, 1.0]], outlook.scales
    assert_equal [1.0, 0.0, 2.0], outlook.standardize([3.0, 5.0, 2.0])
    assert_equal [[[-1.0, 0.0, 0.0], 1], [[1.0, 0.0, 0.0], 1]], outlook.rows
  end

  def test_bandwidth_narrows_as_samples_grow
    few  = with_samples(Array.new(30) { sample(1.0) })
    many = with_samples(Array.new(300) { sample(1.0) })

    assert_in_delta 30**(-1.0 / 7), few.bandwidth
    assert_operator many.bandwidth, :<, few.bandwidth
  end

  def test_a_steady_series_has_one_certain_outcome
    outlook   = @steady.outlook
    posterior = outlook.posterior

    assert_predicate outlook, :available?
    assert_equal 60, outlook.samples.size
    assert_equal 1, posterior.max_outcome
    assert_in_delta 1.0, posterior.probability(1), 1e-6
    assert_in_delta 1.0, posterior.confidence, 1e-6
  end

  def test_posterior_needs_enough_samples
    error = assert_raises(CB::Error) { with_samples(Array.new(29) { sample(1.0) }).posterior }

    assert_match(/too few finished past projections for an outlook \(29 of 30\)/, error.message)
  end

  def test_a_varied_series_gives_a_distribution
    outlook = @wavy.outlook
    chances = outlook.posterior.to_h

    assert_equal 120, outlook.samples.size
    assert_equal Outlook::LABELS.keys, chances.keys.sort
    assert_in_delta 1.0, chances.values.sum, 1e-9
    assert_operator outlook.rows.map(&:last).uniq.size, :>, 2
  end

  def test_validation_on_a_steady_series_is_always_right
    assert_equal({ calls: 60 - 3 - 29, right: 100.0, baseline: 100.0 }, @steady.outlook.validation)
  end

  def test_validation_scores_calls_on_unseen_samples
    checked = @wavy.outlook.validation

    assert_equal 120 - 5 - 29, checked[:calls]
    assert_includes 0.0..100.0, checked[:right]
    assert_includes 0.0..100.0, checked[:baseline]
  end

  def test_validation_is_nil_with_too_few_samples
    assert_nil with_samples(Array.new(32) { sample(1.0) }).validation
  end

  def test_held_out_only_learns_samples_whose_period_has_finished
    outlook = @steady.outlook
    model   = outlook.predictor

    assert_nil outlook.held_out(model, 2)
    assert_equal 0, model.training_size
    assert_nil outlook.held_out(model, 3)
    assert_equal 1, model.training_size
  end

  def test_held_out_calls_once_the_model_knows_enough
    outlook = @steady.outlook
    model   = outlook.predictor
    outlook.rows.first(29).each { Outlook.teach(model, it) }

    assert_equal [true, true], outlook.held_out(model, 40)
    assert_equal 30, model.training_size
  end

  def test_to_h
    data = @steady.outlook.to_h

    assert_equal "2026-07-03", data[:date]
    assert_equal 60, data[:samples]
    assert_equal 4, data[:cuts].size
    assert_equal Outlook::LABELS.values, data[:probabilities].keys
    assert_equal "Mild up", data[:most_likely]
    assert_in_delta 1.0, data[:confidence]
    assert_equal({ calls: 28, right: 100.0, baseline: 100.0 }, data[:validation])
    assert_equal({ samples: 2 }, with_samples([sample(1.0), sample(2.0)]).to_h)
  end

  def test_report_lines
    lines = CB::Report.outlook_lines(@steady.outlook, @steady.dates.last)

    assert_equal "Outlook for the close on 2026-07-03, from 60 past projections", lines[0]
    assert_match(/\A  Strong down   below -\d+\.\d%  +0%\z/, lines[1])
    assert_match(/\A  Mild up       \+\d+\.\d% to \+\d+\.\d%  +100%\z/, lines[4])
    assert_equal "  Most likely   Mild up (100%)", lines[6]
    assert_equal "  Confidence    100%  (0% is an even guess, 100% is certain)", lines[7]
    assert_match(/\A  Projection's weight  \d+\.\d\d bits  \(0 means it changed nothing\)\z/, lines[8])
    assert_equal "  Held-out check: top call right 100.0% of 28 times; naming the commonest outcome, 100.0%", lines[9]
  end

  def test_report_without_enough_samples
    few = with_samples([sample(1.0)])

    assert_equal ["Outlook: too little history to judge past projections."], CB::Report.outlook_lines(few, Date.new(2026, 7, 3))
    assert_equal "  Held-out check: too few past projections to test it.", CB::Report.validation_line(nil)
  end

  def test_report_bounds_and_shares
    assert_equal ["below -6.0%", "-6.0% to -2.0%", "-2.0% to +2.0%", "+2.0% to +6.0%", "above +6.0%"],
                 CB::Report.bounds([-6.0, -2.0, 2.0, 6.0])
    assert_equal "31%", CB::Report.whole(0.314)
  end
end
