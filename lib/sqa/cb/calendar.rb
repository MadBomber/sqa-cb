# frozen_string_literal: true

module SQA
  module CB
    # Future trading dates. Weekends are skipped; exchange holidays are not
    # known here, so a projected date can fall on one.
    module Calendar
      module_function

      # @param date [Date]
      # @return [Boolean]
      def weekday?(date) = date.wday.between?(1, 5)

      # @param after [Date] the last real bar's date
      # @param count [Integer]
      # @return [Array<Date>] the next `count` weekdays after the date
      def trading_days(after:, count:)
        (after.next_day..).lazy.select { weekday?(it) }.first(count)
      end
    end
  end
end
