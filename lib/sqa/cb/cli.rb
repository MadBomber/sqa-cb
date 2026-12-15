# frozen_string_literal: true

require "optparse"

module SQA
  module CB
    # Command-line entry point: `sqa-cb TICKER... [options]`.
    class CLI
      DEFAULTS = CB::DEFAULTS.merge(format: :table, output: nil, refresh: false, help: false, version: false).freeze

      DESCRIPTION = <<~TEXT
        Crystal Ball: projects a stock's open, high, low and close forward by
        replaying the day-over-day percentage changes it made around the same
        date one year ago. Each price array is projected on its own, from the
        latest bar in sqa's market store. Several source windows, around the
        same date in each of the past --years years, give several trends.

        The table shows the last 5 actual trading days beside the close that
        the replay projected for them, then the projection for each coming
        day with a range for its close. Use -f csv or -f json for every trend.

        A backtest re-runs the same forecast from each of the last --backtest
        trading days, seeing only the bars up to that day, and compares it
        with what followed. It reports how often the direction was right and
        how the misses compare with assuming the price does not change.

        The backtest also shapes what is printed. The projection is the
        median of the trends shrunk toward no change: only the share of the
        projected move that would have served best on the past projections
        is kept (the "shrink weight", 0 to 1). "80% low" and "80% high" hold
        the middle 80% of how far past closes landed from that projection,
        that many days ahead, scaled to the stock's volatility now. "80%
        range held" says how often such a range held on days it had not seen.

        The outlook gives odds for five outcomes of the close at the end of
        the period, from sqa-bi's Bayesian predictor trained on those same
        past projections. Read its held-out check before trusting the odds:
        it shows how often the top call was right on days it had not seen.

        These are replays of history, not predictions. Educational use only.
      TEXT

      EXAMPLES = <<~TEXT
        Examples:
            sqa-cb NVDA                        5 windows around a year ago, next 21 trading days
            sqa-cb NVDA -y 5 -n 1              the same date in each of the past 5 years
            sqa-cb NVDA -y 3 -n 3              3 windows around the date in each of 3 years
            sqa-cb NVDA -d 63 -n 9 -s 3        a quarter ahead, 9 windows 3 days apart
            sqa-cb IBM KO -d 10                several tickers, one after another
            sqa-cb NVDA -m similar -y 10 -n 20 the 20 past stretches most like the last 21 days
            sqa-cb NVDA -b 250                 score the method on the past 250 trading days
            sqa-cb NVDA -a 2026-06-30          project from a past date, to compare with what happened
            sqa-cb NVDA -f csv -o nvda.csv     every projected bar of every trend
            sqa-cb NVDA -f json                trends and per-day ranges for all four arrays

        Modes:
            calendar    windows around the same date in each of the past --years
                        years (described under Trends)
            similar     the --trends past stretches whose close moved most like
                        the latest --lookback days, searched over --years years
                        and at least --step days apart; what followed each is
                        replayed, scaled to the stock's volatility today
            The backtest prints how the other mode scored on the same days.

        Trends:
            The 1y+0d trend replays the moves that followed the same date one
            year ago; 2y+0d two years ago, up to --years. With --trends above 1,
            each year also gets windows starting --step trading days apart on
            either side of that date, labelled by their offset (1y-5d, 1y+5d).
            Years the stored history does not reach are left out.

        Requirements:
            Prices are read from sqa's market store and not downloaded here
            unless --refresh is given. The ticker needs history reaching back
            past the source windows (a little over --years years) for every
            year to count.
      TEXT

      # @param argv [Array<String>]
      # @return [Integer] Process exit status
      def self.start(argv = ARGV) = new.run(argv)

      # @param market [#prices] sqa's market store
      # @param stdout [IO]
      # @param stderr [IO]
      # @param refresher [#call] updates the store for a list of tickers
      def initialize(market: nil, stdout: $stdout, stderr: $stderr,
                     refresher: ->(tickers) { CB.refresh(tickers, stderr: stderr) })
        @market    = market
        @stdout    = stdout
        @stderr    = stderr
        @refresher = refresher
      end

      # @param argv [Array<String>]
      # @return [Integer] Process exit status
      def run(argv)
        options, tickers = parse(argv)
        return say(VERSION) if options[:version]
        return say(help) if options[:help] || tickers.empty?
        raise Error, "--output takes a single ticker" if options[:output] && tickers.size > 1

        @refresher.call(tickers) if options[:refresh]
        tickers.each { forecast(it, options) }
        0
      rescue Error, OptionParser::ParseError, ArgumentError => e
        @stderr.puts "sqa-cb: #{e.message}"
        1
      end

      # @param argv [Array<String>]
      # @return [Array(Hash, Array<String>)] Options and the remaining tickers
      def parse(argv)
        options = DEFAULTS.dup
        tickers = parser(options).parse(argv)
        [options, tickers]
      end

      # @return [String] The full usage statement
      def help = parser({}).help

      private

      def market = @market ||= SQA::Store.market

      def say(text)
        @stdout.puts text
        0
      end

      # Prints one ticker's forecast, or writes it to --output.
      def forecast(ticker, options)
        text   = Report.render(Forecast.new(ticker, market:, **options.slice(*CB::DEFAULTS.keys)), options[:format])
        output = options[:output]
        return @stdout.puts(text, "") unless output

        File.write(output, "#{text}\n")
        @stdout.puts "wrote #{output}"
      end

      def source_options(opts, options)
        opts.on("-d", "--days N", Integer, "Trading days to project (default #{DEFAULTS[:days]})") { options[:days] = it }
        opts.on("-n", "--trends N", Integer, "Source windows per past year (default #{DEFAULTS[:trends]})") { options[:trends] = it }
        opts.on("-s", "--step N", Integer, "Trading days between source windows (default #{DEFAULTS[:step]})") { options[:step] = it }
        opts.on("-m", "--mode MODE", MODES, "calendar or similar (default #{DEFAULTS[:mode]})") { options[:mode] = it }
        opts.on("-l", "--lookback N", Integer, "similar: recent days to match (default #{DEFAULTS[:lookback]})") { options[:lookback] = it }
        opts.on("-y", "--years N", Integer, "Past years to replay (default #{DEFAULTS[:years]})") { options[:years] = it }
        opts.on("-b", "--backtest N", Integer, "Past days to backtest (default #{DEFAULTS[:backtest]})") { options[:backtest] = it }
        opts.on("-a", "--as-of DATE", "Project from this date's bar, not the latest") { options[:as_of] = Date.parse(it) }
      end

      def parser(options)
        OptionParser.new do |opts|
          opts.banner = "Usage: sqa-cb TICKER... [options]\n\n#{DESCRIPTION}\nOptions:"

          source_options(opts, options)
          opts.on("-f", "--format FORMAT", Report::FORMATS, "table, csv or json (default table)") { options[:format] = it }
          opts.on("-o", "--output FILE", "Write to a file instead of the terminal") { options[:output] = it }
          opts.on("--refresh", "Update the store's prices through SQA::Stock first") { options[:refresh] = true }
          opts.on("-v", "--version", "Show version") { options[:version] = true }
          opts.on("-h", "--help", "Show this help") { options[:help] = true }
          opts.separator "\n#{EXAMPLES}"
        end
      end
    end
  end
end
