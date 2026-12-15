# frozen_string_literal: true

module SQA
  module CB
    # Pure percentage-change arithmetic over price lists.
    #
    # A "price list" is one day's prices in {COLUMNS} order; a "change" is the
    # matching list of fractional moves (0.01 is +1%) from the previous day.
    # Every column is handled on its own: the open moves by the open's
    # change, the high by the high's, and so on.
    module Changes
      module_function

      # @param previous [Array<Float>] yesterday's prices
      # @param current [Array<Float>] today's prices
      # @return [Array<Float>] fractional change per column; 0.0 where the
      #   previous price is zero
      def between(previous, current)
        previous.zip(current).map { |before, after| before.zero? ? 0.0 : (after - before) / before }
      end

      # @param prices [Array<Float>]
      # @param change [Array<Float>] fractional change per column
      # @return [Array<Float>] the prices one day later
      def apply(prices, change)
        prices.zip(change).map { |price, move| price * (1.0 + move) }
      end

      # @param from [Array<Float>] prices to start from
      # @param to [Array<Float>] prices to move toward
      # @param weight [Float] 0.0 stays at `from`, 1.0 arrives at `to`
      # @return [Array<Float>] each column that share of the way, on its own
      def blend(from, to, weight)
        from.zip(to).map { |start, finish| start + (weight * (finish - start)) }
      end

      # @param rows [Array<Array<Float>>] price lists, oldest first
      # @return [Array<Array<Float>>] one change per row after the first;
      #   element i is the move from row i to row i + 1
      def series(rows)
        rows.each_cons(2).map { |previous, current| between(previous, current) }
      end

      # Compounds a run of changes forward from a starting price list.
      #
      # @param start [Array<Float>] the prices before the first change
      # @param changes [Array<Array<Float>>]
      # @return [Array<Array<Float>>] one price list per change
      def compound(start, changes)
        changes.each_with_object([]) { |change, path| path << apply(path.last || start, change) }
      end
    end
  end
end
