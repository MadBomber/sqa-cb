# frozen_string_literal: true

require "json"

module SQA
  module CB
    # Renders a forecast as text: a terminal table, CSV or JSON.
    module Report
      FORMATS = %i[table csv json].freeze

      BAR_HEADER       = "Date            Open      High       Low     Close"
      ACTUAL_HEADER    = "#{BAR_HEADER}  Proj cls     Miss%".freeze
      PROJECTED_HEADER = "#{BAR_HEADER}   80% low  80% high".freeze

      CAVEAT = "Replays of past percentage moves, not predictions. Educational use only."

      module_function

      # @param forecast [SQA::CB::Forecast]
      # @param format [Symbol] one of {FORMATS}
      # @return [String]
      # @raise [ArgumentError] for an unknown format
      def render(forecast, format = :table)
        raise ArgumentError, "format must be one of #{FORMATS.join(', ')} (got #{format.inspect})" unless FORMATS.include?(format)

        public_send(format, forecast)
      end

      # @param forecast [SQA::CB::Forecast]
      # @return [String]
      def json(forecast) = JSON.pretty_generate(forecast.to_h)

      # One line per trend per projected day.
      #
      # @param forecast [SQA::CB::Forecast]
      # @return [String]
      def csv(forecast)
        lines = forecast.trends.flat_map do |trend|
          source = [trend.label, trend.source_from, trend.source_to]
          trend.bars.map { (source + it.to_record.values).join(",") }
        end
        ["trend,source_from,source_to,date,#{COLUMNS.join(',')}", *lines].join("\n")
      end

      # The latest real bars beside what was projected for them, the median
      # of the trends for each projected day with its backtested range, and
      # the backtest's scores.
      #
      # @param forecast [SQA::CB::Forecast]
      # @return [String]
      def table(forecast)
        [heading(forecast), "", *actual_lines(forecast.recent, forecast.hindcast), "",
         *projected_lines(forecast.shrunk, forecast.ranges), "", *backtest_lines(forecast.backtest),
         rival_line(forecast.rival), *calibration_lines(forecast.backtest), "",
         *outlook_lines(forecast.outlook, forecast.dates.last), "", CAVEAT].join("\n")
      end

      # @param forecast [SQA::CB::Forecast]
      # @return [String] ticker, period, the bar the trends start from and how many there are
      def heading(forecast)
        "#{forecast.ticker.upcase}  #{forecast.settings.days} trading days from #{forecast.start.date}  " \
          "(#{forecast.trends.size} trends, #{forecast.settings.mode})"
      end

      # @param recent [Array<SQA::CB::Bar>] the latest real bars
      # @param hindcast [Array<SQA::CB::Bar>] what was projected for them; may be empty
      # @return [Array<String>] each real bar, the close projected for it and the miss
      def actual_lines(recent, hindcast)
        rows = recent.zip(hindcast).map do |actual, projected|
          close = projected&.close
          "#{bar_line(actual)} #{money([close])} #{signed(close && Check.pct(close, actual.close))}"
        end
        ["Actual, and the close the replay projected before these #{recent.size} days", ACTUAL_HEADER, *rows]
      end

      # @param shrunk [Array<SQA::CB::Bar>] see {Forecast#shrunk}
      # @param ranges [Array<Hash>] see {Forecast#ranges}
      # @return [Array<String>] each projected bar and the range for its close
      def projected_lines(shrunk, ranges)
        rows = shrunk.zip(ranges).map { |bar, range| "#{bar_line(bar)} #{money(range.values_at(:low, :high))}" }
        ["Projected, shrunk toward no change, and the range of its close", PROJECTED_HEADER, *rows]
      end

      # @param backtest [SQA::CB::Backtest]
      # @return [Array<String>] the shrink weight and how shrinking and the
      #   range did when re-done walking forward; empty when nothing was checked
      def calibration_lines(backtest)
        return [] if backtest.empty?

        ["  Shrink weight    #{format('%.2f', backtest.calibration.weight)}  (0 is no change, 1 is the replay as it stands)",
         "  Shrunk, against assuming no change: #{verdict(backtest.shrunk_skill)}",
         coverage_line(backtest.coverage)]
      end

      # @param coverage [Hash, nil] see {Backtest#coverage}
      # @return [String] how often the range held on days it had not seen
      def coverage_line(coverage)
        return "  80% range: too few past projections to test it." unless coverage

        "  80% range held   #{percent(coverage[:held])} of #{coverage[:trials]} past days"
      end

      # @param backtest [SQA::CB::Backtest]
      # @return [Array<String>] how the method has done on this ticker lately
      def backtest_lines(backtest)
        return ["Backtest: too little history to check past projections."] if backtest.empty?

        near, far = backtest.leads.minmax
        ["Backtest of #{backtest.count} past projections of the close",
         "  Typical miss     #{percent(backtest.typical_miss(near))} on day #{near}, " \
         "#{percent(backtest.typical_miss(far))} on day #{far}",
         "  Direction right  #{percent(backtest.hit_rate)} of the time",
         "  Against assuming no change: #{verdict(backtest.skill)}"]
      end

      # @param rival [SQA::CB::Forecast] the same forecast with the other picker
      # @return [String] how the other picker scored on the same days
      def rival_line(rival)
        skill = rival.backtest.skill
        "  The #{rival.settings.mode} picker instead: #{skill ? verdict(skill) : 'too little history to check'}"
      end

      # @param outlook [SQA::CB::Outlook]
      # @param date [Date] the last projected day
      # @return [Array<String>] the chance of each outcome and how far to trust it
      def outlook_lines(outlook, date)
        return ["Outlook: too little history to judge past projections."] unless outlook.available?

        posterior = outlook.posterior
        top       = posterior.max_outcome
        ["Outlook for the close on #{date}, from #{outlook.samples.size} past projections",
         *chance_lines(posterior.to_a, outlook.cuts),
         "  Most likely   #{Outlook::LABELS[top]} (#{whole(posterior.probability(top))})",
         "  Confidence    #{whole(posterior.confidence)}  (0% is an even guess, 100% is certain)",
         "  Projection's weight  #{format('%.2f', posterior.kl_divergence_from_prior)} bits  (0 means it changed nothing)",
         validation_line(outlook.validation)]
      end

      # @param chances [Array<Array(Integer, Float)>] outcome and probability, strong down first
      # @param cuts [Array<Float>] the percent changes separating the outcomes
      # @return [Array<String>] one line per outcome: name, range of change, chance
      def chance_lines(chances, cuts)
        chances.zip(bounds(cuts)).map do |(result, chance), range|
          "  #{Outlook::LABELS[result].ljust(13)} #{range.ljust(18)} #{whole(chance).rjust(4)}"
        end
      end

      # @param cuts [Array<Float>] ascending percent changes
      # @return [Array<String>] the range each outcome covers, lowest first
      def bounds(cuts)
        edges = cuts.map { format("%+.1f%%", it) }
        ["below #{edges.first}", *edges.each_cons(2).map { |low, high| "#{low} to #{high}" }, "above #{edges.last}"]
      end

      # @param validation [Hash, nil] see {Outlook#validation}
      # @return [String] how the outlook did on days it had not seen
      def validation_line(validation)
        return "  Held-out check: too few past projections to test it." unless validation

        "  Held-out check: top call right #{percent(validation[:right])} of #{validation[:calls]} times; " \
          "naming the commonest outcome, #{percent(validation[:baseline])}"
      end

      # @param share [Float] 0..1
      # @return [String] e.g. "31%"
      def whole(share) = "#{(share * 100).round}%"

      # @param skill [Float] see {Backtest#skill}
      # @return [String]
      def verdict(skill)
        return "misses were the same" if skill.abs < 0.05

        "misses were #{percent(skill.abs)} #{skill.negative? ? 'larger (worse)' : 'smaller (better)'}"
      end

      # @param bar [SQA::CB::Bar]
      # @return [String] date, open, high, low, close
      def bar_line(bar) = "#{bar.date} #{money(bar.prices)}"

      # @param values [Array<Float, nil>]
      # @return [String] the values to the cent, right-aligned in 9-character
      #   columns; a dash for a missing value
      def money(values) = values.map { (it ? format("%.2f", it) : "-").rjust(9) }.join(" ")

      # @param value [Float, nil]
      # @return [String] a signed percent in a 9-character column; a dash when missing
      def signed(value) = (value ? format("%+.2f", value) : "-").rjust(9)

      # @param value [Float]
      # @return [String] e.g. "2.4%"
      def percent(value) = "#{format('%.1f', value)}%"
    end
  end
end
