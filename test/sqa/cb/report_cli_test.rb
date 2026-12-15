# frozen_string_literal: true

require "test_helper"
require "stringio"
require "tmpdir"

class ReportCLITest < Minitest::Test
  CB = SQA::CB

  def setup
    @stdout = StringIO.new
    @stderr = StringIO.new
    @market = FakeMarket.growing("ibm", from: "2025-01-01", to: "2026-06-30")
    @refreshed = []
  end

  def cli = CB::CLI.new(market: @market, stdout: @stdout, stderr: @stderr, refresher: ->(tickers) { @refreshed.concat(tickers) })

  def forecast = CB.forecast("ibm", market: @market, days: 3, trends: 2, backtest: 60)

  def test_table_report
    text = CB::Report.render(forecast)

    lines = text.lines(chomp: true)

    assert_equal "IBM  3 trading days from 2026-06-30  (2 trends, calendar)", lines[0]
    assert_equal ["", "Actual, and the close the replay projected before these 5 days",
                  "Date            Open      High       Low     Close  Proj cls     Miss%"], lines[1..3]
    assert_equal(%w[2026-06-24 2026-06-25 2026-06-26 2026-06-29 2026-06-30], lines[4..8].map { it[0, 10] })
    assert_equal ["", "Projected, shrunk toward no change, and the range of its close",
                  "Date            Open      High       Low     Close   80% low  80% high"], lines[9..11]
    assert_equal(%w[2026-07-01 2026-07-02 2026-07-03], lines[12..14].map { it[0, 10] })
    assert text.end_with?(CB::Report::CAVEAT)
  end

  def test_table_report_scores_the_backtest
    lines = CB::Report.render(forecast).lines(chomp: true)

    assert_equal ["", "Backtest of 60 past projections of the close",
                  "  Typical miss     0.0% on day 1, 0.0% on day 3",
                  "  Direction right  100.0% of the time",
                  "  Against assuming no change: misses were 100.0% smaller (better)",
                  "  The similar picker instead: misses were 100.0% smaller (better)",
                  "  Shrink weight    1.00  (0 is no change, 1 is the replay as it stands)"], lines[15..21]
    assert_match(/\A  Shrunk, against assuming no change: misses were \d+\.\d% smaller \(better\)\z/, lines[22])
    assert_match(/\A  80% range held   \d+\.\d% of \d+ past days\z/, lines[23])
    assert_equal ["", "Outlook for the close on 2026-07-03, from 60 past projections"], lines[24..25]
  end

  def test_calibration_lines_are_empty_when_nothing_was_checked
    bars = FakeMarket.growing("ibm", from: "2025-06-30", to: "2026-06-30")

    assert_empty CB::Report.calibration_lines(CB.forecast("ibm", market: bars, days: 2, trends: 1).backtest)
  end

  def test_coverage_line
    assert_equal "  80% range held   78.4% of 3900 past days", CB::Report.coverage_line({ held: 78.4, trials: 3900 })
    assert_equal "  80% range: too few past projections to test it.", CB::Report.coverage_line(nil)
  end

  def test_rival_line_without_enough_history
    bars  = FakeMarket.growing("ibm", from: "2025-06-30", to: "2026-06-30")
    rival = CB.forecast("ibm", market: bars, days: 2, trends: 1, mode: :similar, lookback: 400).rival

    assert_equal "  The calendar picker instead: too little history to check", CB::Report.rival_line(rival)
  end

  def test_verdict_says_which_way
    assert_equal "misses were 6.6% smaller (better)", CB::Report.verdict(6.6)
    assert_equal "misses were 12.0% larger (worse)", CB::Report.verdict(-12.0)
    assert_equal "misses were the same", CB::Report.verdict(-0.04)
  end

  def test_table_report_without_enough_history_to_check
    # The history reaches back exactly one year from the latest bar and no further.
    bars  = FakeMarket.growing("ibm", from: "2025-06-30", to: "2026-06-30")
    lines = CB::Report.render(CB.forecast("ibm", market: bars, days: 2, trends: 1)).lines(chomp: true)

    assert_match(/\A2026-06-30( +\d+\.\d\d){4} +- +-\z/, lines[8])
    assert_match(/\A2026-07-01( +\d+\.\d\d){4} +- +-\z/, lines[12])
    assert_includes lines, "Backtest: too little history to check past projections."
    assert_includes lines, "Outlook: too little history to judge past projections."
  end

  def test_table_report_prices_are_actual_then_median
    report = forecast
    lines  = CB::Report.render(report).lines(chomp: true)

    close = report.start.close

    assert_equal "2026-06-30 #{CB::Report.money(report.start.prices)} #{CB::Report.money([close])}     +0.00", lines[8]
    assert lines[14].start_with?("2026-07-03 #{CB::Report.money(report.medians.last.prices)}")
    assert_match(/\A\d{4}-\d\d-\d\d( +\d+\.\d\d){6}\z/, lines[14])
  end

  def test_csv_report_has_a_line_per_trend_per_day
    lines = CB::Report.render(forecast, :csv).lines(chomp: true)

    assert_equal "trend,source_from,source_to,date,open,high,low,close", lines.first
    assert_equal 1 + (2 * 3), lines.size
    assert_match(/\A1y\+0d,2025-07-01,2025-07-03,2026-07-01,\d+\.\d+,/, lines[1])
  end

  def test_json_report_round_trips
    data = JSON.parse(CB::Report.render(forecast, :json))

    assert_equal "ibm", data["ticker"]
    assert_equal 2, data["trends"].size
  end

  def test_unknown_format_raises
    assert_raises(ArgumentError) { CB::Report.render(forecast, :xml) }
  end

  def test_parse_defaults
    options, tickers = cli.parse(%w[ibm ko])

    assert_equal %w[ibm ko], tickers
    assert_equal CB::CLI::DEFAULTS, options
  end

  def test_parse_options
    options, = cli.parse(%w[ibm -d 10 -n 3 -s 2 -y 2 -m similar -l 15 -b 30 -a 2026-03-31 -f csv -o x.csv --refresh])

    assert_equal({ days: 10, trends: 3, step: 2, years: 2, mode: :similar, lookback: 15, backtest: 30,
                   as_of: Date.new(2026, 3, 31),
                   format: :csv, output: "x.csv", refresh: true, help: false, version: false }, options)
  end

  def test_no_arguments_prints_usage
    assert_equal 0, cli.run([])
    assert_match(/\AUsage: sqa-cb TICKER\.\.\. \[options\]/, @stdout.string)
    assert_match(/Examples:/, @stdout.string)
    assert_empty @stderr.string
  end

  def test_help_flags_print_usage_without_forecasting
    %w[-h --help].each do |flag|
      @stdout.truncate(0)
      @stdout.rewind

      assert_equal 0, cli.run(["ibm", flag])
      assert_match(/Usage: sqa-cb/, @stdout.string)
      refute_match(/Projected median/, @stdout.string)
    end
  end

  def test_version
    assert_equal 0, cli.run(%w[--version])
    assert_equal "#{CB::VERSION}\n", @stdout.string
  end

  def test_run_prints_a_forecast
    assert_equal 0, cli.run(%w[IBM -d 4])
    assert_match(/IBM  4 trading days from 2026-06-30/, @stdout.string)
    assert_empty @refreshed
  end

  def test_run_refreshes_when_asked
    assert_equal 0, cli.run(%w[ibm -d 2 --refresh])
    assert_equal %w[ibm], @refreshed
  end

  def test_run_writes_output_file
    Dir.mktmpdir do |dir|
      path = File.join(dir, "ibm.csv")

      assert_equal 0, cli.run(["ibm", "-d", "2", "-f", "csv", "-o", path])
      assert_equal "wrote #{path}\n", @stdout.string
      assert_match(/\Atrend,source_from/, File.read(path))
    end
  end

  def test_errors_exit_one_with_a_message
    { %w[zzz] => /no prices stored for ZZZ/, %w[ibm -d 0] => /days must be a positive whole number/,
      %w[ibm --bogus] => /invalid option/, %w[ibm -a nonsense] => /invalid date/,
      %w[ibm ko -o x.txt] => /--output takes a single ticker/ }.each do |argv, message|
      @stderr.truncate(0)
      @stderr.rewind

      assert_equal 1, cli.run(argv)
      assert_match message, @stderr.string
    end
  end
end
