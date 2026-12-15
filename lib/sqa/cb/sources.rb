# frozen_string_literal: true

module SQA
  module CB
    # A run of daily changes taken from history, ready to be replayed.
    # `from` and `to` are the dates of the historical bars the changes came from.
    Window = Data.define(:label, :from, :to, :changes)

    # Windows of consecutive days around each anchor: the bar standing where
    # the latest bar stood 1, 2, ... `years` years ago. For each anchor, the
    # window at offset 0 replays the moves that followed it; its neighbors
    # start `step` trading days earlier and later. Years the history does not
    # reach, and windows it cannot fill, are left out.
    class Replay
      # @param history [SQA::CB::History]
      # @param settings [SQA::CB::Settings]
      def initialize(history, settings)
        @history  = history
        @settings = settings
      end

      # @return [Array<SQA::CB::Window>] oldest year last: 1y windows, then 2y, ...
      # @raise [SQA::CB::Error] when no window fits in the history
      def windows
        found = (1..@settings.years).flat_map { year_windows(it) }
        return found unless found.empty?

        raise Error, "#{@history.ticker.upcase} history (from #{@history.bars.first.date}) is too short " \
                     "for a #{@settings.days}-day replay"
      end

      # @param back [Integer] years before the latest bar
      # @return [Array<SQA::CB::Window>] empty when the history does not reach that year
      def year_windows(back)
        anchor = @history.anchor_index(back)
        anchor ? offsets.filter_map { window(anchor, back, it) } : []
      end

      # @return [Array<Integer>] trading-day offsets from an anchor, centered on 0
      def offsets
        count = @settings.trends
        Array.new(count) { (it - ((count - 1) / 2)) * @settings.step }
      end

      # @param anchor [Integer] index of the anchor bar
      # @param back [Integer] years before the latest bar, for the label
      # @param offset [Integer] trading days from the anchor
      # @return [SQA::CB::Window, nil] nil when the history cannot fill it
      def window(anchor, back, offset)
        days    = @settings.days
        start   = anchor + offset
        changes = @history.changes
        return nil if start.negative? || start + days > changes.size

        span = @history.bars[start + 1, days]
        Window.new(label: "#{back}y#{format('%+d', offset)}d", from: span.first.date, to: span.last.date,
                   changes: changes[start, days])
      end
    end
  end
end
