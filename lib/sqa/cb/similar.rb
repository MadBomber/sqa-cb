# frozen_string_literal: true

module SQA
  module CB
    # Picks source windows by likeness instead of by calendar: it finds the
    # past stretches whose close moved most like it has over the latest
    # `lookback` days, and replays what followed each of them.
    #
    # Likeness compares shape, not size: each stretch's daily close changes
    # are divided by that stretch's own volatility and accumulated into a
    # path, and paths are compared point by point. The replayed moves are
    # then scaled by how volatile the stock is now against how volatile it
    # was then, so a calm stretch replayed onto a turbulent stock swings as
    # the stock does today.
    #
    # Only bars in the history it is given are searched, and a match must
    # have its whole following period inside that history.
    class Similar
      # How far the volatility scaling may shrink or stretch replayed moves.
      LIMITS = (0.5..2.0)

      # A volatility at or below this is rounding noise: the stretch did not vary.
      QUIET = 1e-12

      # One stretch of daily close changes, reduced to what is compared.
      #   path       - running total of the changes, each divided by the volatility
      #   volatility - standard deviation of the changes, in fractions
      Shape = Data.define(:path, :volatility) do
        # @param moves [Array<Float>] daily fractional close changes
        # @return [SQA::CB::Similar::Shape]
        def self.of(moves)
          volatility = Stats.deviation(moves)
          unit       = volatility > QUIET ? volatility : 1.0
          total      = 0.0
          new(path: moves.map { total += it / unit }, volatility:)
        end

        # @param other [SQA::CB::Similar::Shape] of the same length
        # @return [Float] sum of squared gaps between the paths; 0.0 for identical shapes
        def distance(other) = path.zip(other.path).sum { |mine, theirs| (mine - theirs)**2 }

        # @param other [SQA::CB::Similar::Shape] the stretch being replayed
        # @return [Float] how much to scale its moves to this shape's volatility,
        #   within {LIMITS}; 1.0 when either stretch did not vary
        def factor(other)
          past = other.volatility
          [past, volatility].min > QUIET ? (volatility / past).clamp(LIMITS) : 1.0
        end
      end

      # @param history [SQA::CB::History]
      # @param settings [SQA::CB::Settings]
      def initialize(history, settings)
        @history  = history
        @settings = settings
      end

      # @return [Array<SQA::CB::Window>] closest match first
      # @raise [SQA::CB::Error] when the history holds no stretch to compare
      def windows
        found = pick(ranked)
        return found.each_with_index.map { |ending, rank| window(ending, rank + 1) } unless found.empty?

        raise Error, "#{@history.ticker.upcase} history (from #{@history.bars.first.date}) is too short " \
                     "to find stretches like the last #{@settings.lookback} days"
      end

      # @return [Array<Float>] daily fractional changes of the close, oldest first
      def moves = @history.close_moves

      # @param ending [Integer] index into {#moves} just past the stretch
      # @return [SQA::CB::Similar::Shape] of the `lookback` moves before it
      def shape(ending)
        lookback = @settings.lookback
        @history.shapes(lookback)[ending] ||= Shape.of(moves[ending - lookback, lookback])
      end

      # @return [SQA::CB::Similar::Shape] of the latest `lookback` moves
      def current = shape(moves.size)

      # Where a past stretch may end: late enough to have a full stretch
      # before it and (when the history reaches that far) to sit within the
      # last `years` years, early enough that the period after it has
      # finished and the stretch does not overlap the latest one.
      #
      # @return [Range<Integer>] indexes into {#moves}; empty when none qualify
      def candidates
        lookback = @settings.lookback
        floor    = @history.anchor_index(@settings.years) || 0
        ([floor, lookback].max..(moves.size - [lookback, @settings.days].max))
      end

      # @return [Array<Integer>] candidate endings, most like the latest stretch first
      def ranked
        return [] if moves.size < @settings.lookback

        latest = current
        candidates.sort_by { shape(it).distance(latest) }
      end

      # Takes the best matches that sit at least `step` trading days apart,
      # so near-identical neighbors do not fill the list.
      #
      # @param endings [Array<Integer>] best first
      # @return [Array<Integer>] at most `trends` of them
      def pick(endings)
        gap = @settings.step
        endings.each_with_object([]) do |ending, kept|
          kept << ending if kept.size < @settings.trends && kept.none? { (it - ending).abs < gap }
        end
      end

      # @param ending [Integer] where the matched stretch ends
      # @param rank [Integer] 1 for the closest match
      # @return [SQA::CB::Window] the period that followed, scaled to today's volatility
      def window(ending, rank)
        days   = @settings.days
        span   = @history.bars[ending + 1, days]
        factor = current.factor(shape(ending))
        Window.new(label: "like#{rank}", from: span.first.date, to: span.last.date,
                   changes: Similar.scaled(@history.changes[ending, days], factor))
      end

      # @param changes [Array<Array<Float>>] one fractional change per column per day
      # @param factor [Float]
      # @return [Array<Array<Float>>] every change multiplied by the factor
      def self.scaled(changes, factor) = changes.map { |day| day.map { it * factor } }
    end
  end
end
