# frozen_string_literal: true

module SQA
  module CB
    # A probability for each of five outcomes at the end of the period, from
    # sqa-bi's Bayesian predictor.
    #
    # The predictor is trained on this ticker's own past projections: for each
    # of the last `settings.backtest` days whose period has since finished,
    # what the crystal ball projected that day (the features) and how the
    # close actually moved over the period (the outcome). Today's projection
    # is then the query.
    #
    # Outcomes are sized to the ticker: the "typical move" is the median
    # absolute change of the close over a period, and the buckets are cut at
    # {EDGES} times that.
    class Outlook
      LABELS  = { -2 => "Strong down", -1 => "Mild down", 0 => "Flat", 1 => "Mild up", 2 => "Strong up" }.freeze
      EDGES   = [-1.5, -0.5, 0.5, 1.5].freeze
      MINIMUM = 30      # samples needed before anything is predicted
      TINY    = 1e-9    # keeps the buckets apart when the close never moved

      # One past projection and what followed.
      #   features - see {Outlook.features}
      #   change   - percent change of the close over the period that followed
      Sample = Data.define(:features, :change)

      # What a forecast says, as numbers the predictor can compare.
      #
      # @param forecast [SQA::CB::Forecast]
      # @return [Array<Float>] in percent of the starting close: the projected
      #   change of the median close over the period, the gap between the
      #   highest and lowest trend at its end, and the change of the close
      #   over the same number of days just past
      def self.features(forecast)
        base   = forecast.start.close
        spread = forecast.envelope(:close).last
        [Stats.change_pct(base, forecast.medians.last.close),
         Stats.change_pct(base, base + spread[:high] - spread[:low]),
         forecast.history.trailing_change(forecast.settings.days)]
      end

      # @param forecast [SQA::CB::Forecast] supplies the history and settings
      def initialize(forecast)
        @forecast = forecast
      end

      # @return [Array<SQA::CB::Outlook::Sample>] oldest first
      def samples = @samples ||= origins.filter_map { sample(it) }

      # @return [Array<Integer>] indexes of the bars whose period has finished
      def origins
        settings = @forecast.settings
        final    = @forecast.history.bars.size - 1 - settings.days
        ([final - settings.backtest + 1, 0].max..final).to_a
      end

      # @param index [Integer] index of the bar a past forecast starts from
      # @return [SQA::CB::Outlook::Sample, nil] nil when the history before it is too short
      def sample(index)
        bars = @forecast.history.bars
        Sample.new(features: Outlook.features(@forecast.from(index)),
                   change: Stats.change_pct(bars[index].close, bars[index + @forecast.settings.days].close))
      rescue Error
        nil
      end

      # @return [Boolean] whether there are enough samples to predict from
      def available? = samples.size >= MINIMUM

      # @return [Float] the typical move: median absolute change of the close over a period, in percent
      def unit = @unit ||= [Stats.median(samples.map { it.change.abs }), TINY].max

      # @return [Array<Float>] the four percent changes that separate the five outcomes
      def cuts = EDGES.map { it * unit }

      # @param change [Float] percent change of the close
      # @return [Integer] its outcome, -2 (strong down) to 2 (strong up)
      def outcome(change) = cuts.count { change > it } - 2

      # @return [Array<Array(Float, Float)>] mean and deviation of each feature over the samples
      def scales = @scales ||= samples.map(&:features).transpose.map { Stats.scale(it) }

      # @param features [Array<Float>]
      # @return [Array<Float>] each feature in deviations from its mean, so no one feature dominates
      def standardize(features)
        features.zip(scales).map { |value, (mean, deviation)| (value - mean) / deviation }
      end

      # @return [Array<Array(Array<Float>, Integer)>] standardized features and outcome per sample
      def rows = @rows ||= samples.map { [standardize(it.features), outcome(it.change)] }

      # @return [Float] kernel bandwidth by Scott's rule for the sample count and feature count
      def bandwidth = rows.size**(-1.0 / (scales.size + 4))

      # @return [SQA::BI::TimeSeriesPredictor] untrained
      def predictor = SQA::BI.predictor(outcomes: LABELS.keys, bandwidth:)

      # @return [SQA::BI::Posterior] the outcome probabilities given today's projection
      # @raise [SQA::CB::Error] when there are too few samples
      def posterior
        raise Error, "too few finished past projections for an outlook (#{samples.size} of #{MINIMUM})" unless available?

        @posterior ||= rows.each_with_object(predictor) { |row, model| Outlook.teach(model, row) }
                           .predict(standardize(Outlook.features(@forecast)))
      end

      # @param model [SQA::BI::TimeSeriesPredictor]
      # @param row [Array(Array<Float>, Integer)] features and outcome
      # @return [SQA::BI::TimeSeriesPredictor]
      def self.teach(model, row) = model.train(row.first, outcome: row.last)

      # Checks the predictor on days it was not trained on: walking forward,
      # each sample is predicted from only the samples whose periods had
      # already finished by then.
      #
      # @return [Hash, nil] :calls made, :right (percent of top calls that
      #   matched) and :baseline (percent right from always naming the
      #   commonest outcome so far); nil when there were too few samples
      def validation
        model = predictor
        calls = rows.each_index.filter_map { held_out(model, it) }
        return nil if calls.empty?

        right, baseline = calls.transpose.map { it.count(true) * 100.0 / calls.size }
        { calls: calls.size, right:, baseline: }
      end

      # Teaches the model the sample whose period has just finished, then has
      # it call this one.
      #
      # @param model [SQA::BI::TimeSeriesPredictor] trained on earlier samples; added to
      # @param index [Integer] index into {#rows}
      # @return [Array(Boolean, Boolean), nil] whether the model's call and
      #   the commonest outcome were right; nil while the model knows too little
      def held_out(model, index)
        finished = index - @forecast.settings.days
        Outlook.teach(model, rows[finished]) unless finished.negative?
        return nil if model.training_size < MINIMUM

        features, actual = rows[index]
        [model.predict_outcome(features) == actual, model.training_distribution.max_by(&:last).first == actual]
      end

      # @return [Hash] the outlook, rounded, for JSON; only :samples when there are too few
      def to_h
        return { samples: samples.size } unless available?

        { date: @forecast.dates.last.to_s, samples: samples.size, cuts: cuts.map { it.round(4) },
          probabilities: posterior.to_a.to_h { |result, chance| [LABELS[result], chance.round(4)] },
          most_likely: LABELS[posterior.max_outcome], confidence: posterior.confidence.round(4),
          information_bits: posterior.kl_divergence_from_prior.round(4),
          validation: validation&.transform_values { it.round(2) } }
      end
    end
  end
end
