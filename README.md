# sqa-cb — Crystal Ball

`SQA::CB` projects a stock's daily **open, high, low and close** forward by
replaying the day-over-day percentage changes the same stock made around the
same date **one year ago**.

> **Not a prediction, and not financial advice.** A projection here is a
> replay of what one stock did in the past, applied to today's prices. Markets
> do not repeat on schedule. SQA is an educational and learning tool, not
> production trading software; never make investment decisions from it, and
> never risk money you cannot afford to lose.

## How it works

1. Read the ticker's daily bars from `sqa`'s market store.
2. Find the **anchor**: the bar standing where the latest bar stood one year ago.
3. Take a **source window**: the consecutive trading days that followed the
   anchor, as many as the period you asked for.
4. For each of the four price arrays, compute each day's percentage change
   from the previous day's value of that same array (open against the previous
   open, high against the previous high, and so on).
5. Compound those changes forward from the latest bar. That is one **trend**.
6. Repeat for neighboring windows that start a few trading days before and
   after the anchor. Several windows give several trends.
7. For each projected day, report the low, median and high across the trends.

With the defaults (21 trading days, 5 trends, 5 days apart, 1 year) the
windows start 10 and 5 trading days before the anchor, at the anchor, and 5
and 10 after it.

`--years N` repeats all of that for the same date in each of the past N
years. Trends are labelled by year and offset: `1y+0d` is the same date one
year ago, `3y-5d` starts five trading days before the same date three years
ago. For one trend per year and nothing else, use `--years N --trends 1`.

## The outlook: a probability for each outcome

The last section of the table uses the
[`sqa-bi`](https://github.com/MadBomber/sqa-bi) gem's Bayesian predictor to
turn the projection into odds for where the close will be at the end of the
period.

- **Outcomes** are five buckets sized to the ticker. The "typical move" is
  the median absolute change of its close over a period of this length; Flat
  is within half a typical move, Mild is up to one and a half, Strong is
  beyond that. The table prints the percent range of each.
- **Training** uses the ticker's own past projections whose period has
  finished: what the crystal ball said that day, and which bucket the close
  actually ended in.
- **Features** compared are the projected change of the median close, how
  far apart the trends ended, and the change of the close over the same
  number of days just past.
- **Confidence** is how concentrated the odds are: 0% when all five outcomes
  are equally likely, 100% when one is certain. It is *not* the chance the
  top call is right.
- **Projection's weight** is how far today's projection moved the odds away
  from the plain frequency of each outcome, in bits. Near zero means the
  projection told the predictor nothing.
- **Held-out check** is the line to read first. Walking forward through the
  past projections, each one is called using only those whose periods had
  already finished, and the call is compared with what happened. Beside it is
  the score from always naming the commonest outcome so far. If the two are
  close, the odds above are not telling you much, however confident they look.

In the NVDA run above the outlook is 83% on one outcome, yet its top call was
right only 23% of the time on days it had not seen, against 19% for the
commonest-outcome rule. **The odds are overconfident**: the past projections
overlap, so near-duplicate samples are counted as separate evidence.

## Installation

```bash
gem install sqa-cb
```

Requires Ruby 4.0 or later, the `sqa-bi` gem (0.1.1 or later) and the `sqa`
gem (0.0.39 or later), which brings
its own requirements (the TA-Lib C library: `brew install ta-lib`).

## Command line

```bash
sqa-cb NVDA                      # 5 windows around a year ago, next 21 trading days
sqa-cb NVDA -y 5 -n 1            # the same date in each of the past 5 years
sqa-cb NVDA -y 3 -n 3            # 3 windows around the date in each of 3 years
sqa-cb NVDA -d 63 -n 9 -s 3      # a quarter ahead, 9 windows 3 days apart
sqa-cb IBM KO -d 10              # several tickers, one after another
sqa-cb NVDA -a 2026-06-30        # project from a past date, to compare with what happened
sqa-cb NVDA -f csv -o nvda.csv   # every projected bar of every trend
sqa-cb NVDA -f json              # trends and per-day ranges for all four arrays
```

```
NVDA  10 trading days from 2026-12-11  (5 trends)

Actual, and the close projected before these 5 days
Date            Open      High       Low     Close  Proj cls     Miss%
2026-12-07    129.68    132.46    126.54    130.87    136.30     +4.15
2026-12-08    130.77    132.93    128.75    129.86    138.55     +6.69
2026-12-09    129.96    134.39    128.76    132.82    139.73     +5.21
2026-12-10    130.74    132.89    125.08    125.57    138.29    +10.13
2026-12-11    125.35    128.92    123.88    127.53    136.96     +7.39

Projected median, and the backtested range of its close
Date            Open      High       Low     Close   80% low  80% high
2026-12-14    125.93    129.02    122.67    125.98    120.48    131.48
2026-12-15    124.24    127.08    123.17    127.29    119.15    135.43
...
2026-12-25    124.43    127.81    122.76    128.01    103.86    152.16

Backtest of 250 past projections of the close
  Typical miss     1.8% on day 1, 5.7% on day 10
  Direction right  50.8% of the time
  Against assuming no change: misses were 16.7% larger (worse)

Outlook for the close on 2026-12-25, from 250 past projections
  Strong down   below -6.4%         83%
  Mild down     -6.4% to -2.1%       5%
  Flat          -2.1% to +2.1%       2%
  Mild up       +2.1% to +6.4%       0%
  Strong up     above +6.4%         10%
  Most likely   Strong down (83%)
  Confidence    61%  (0% is an even guess, 100% is certain)
  Projection's weight  1.72 bits  (0 means it changed nothing)
  Held-out check: top call right 23.2% of 211 times; naming the commonest outcome, 19.4%
```

The first block is the last 5 actual trading days. **Proj cls** is the close
that these same settings projected for each of those days, made from the bar
just before them; **Miss%** is how far that was from the actual close
(positive means the projection was too high).

The second block is the **median of the trends** for each projected day: the
middle value of each price array across the trends, each array on its own.
**80% low** and **80% high** are the range for the close described next.

Use `-f csv` for every projected bar of every trend, or `-f json` for
everything: trends, medians, ranges, the backtest and the low/median/high
spread of all four arrays.

## How much to trust it: the backtest

Every projection uses only bars from before the day it starts. That makes it
possible to re-run the forecast as it would have been made on an earlier day
and compare it with what happened next.

`sqa-cb` does this for each of the last `--backtest` trading days (250 by
default, about a year). Each past forecast is compared, day by day, with the closes that
followed, and the misses are grouped by how many days ahead they were.

- **80% low / 80% high**: for a day N trading days ahead, the miss (in
  percent) that 80% of the past projections N days ahead stayed within,
  applied either side of the projected close. It widens with distance because
  the misses do.
- **Typical miss**: the median miss on the first and last day of the period.
- **Direction right**: how often the close moved the way it was projected to.
  A coin flip is 50%.
- **Against assuming no change**: the average miss compared with the miss you
  would get by projecting that the close stays where it is. "Smaller
  (better)" means the replay beat doing nothing; "larger (worse)" means it
  did not, and the projection is adding noise for this ticker and period.

This is a measure of how the method has done **lately on this ticker**. It is
not a probability that the next projection is right, and three things limit
it:

- The past forecasts start on consecutive days, so their periods overlap and
  they are not independent. Two hundred and fifty of them is far fewer than
  that many separate trials.
- A stretch of days the method happened to fit says nothing about the next.
- The range is for the close only.

| Option | Meaning | Default |
|---|---|---|
| `-d`, `--days N` | Period of performance, in trading days | 21 |
| `-n`, `--trends N` | Source windows (trends) per past year | 5 |
| `-s`, `--step N` | Trading days between source windows | 5 |
| `-y`, `--years N` | Past years to replay: the same date 1, 2, ... N years ago | 1 |
| `-b`, `--backtest N` | Past trading days to re-run the forecast from, to score it and train the outlook | 250 |
| `-a`, `--as-of DATE` | Project from this date's bar, not the latest | latest bar |
| `-f`, `--format FORMAT` | `table`, `csv` or `json` | `table` |
| `-o`, `--output FILE` | Write to a file (one ticker only) | terminal |
| `--refresh` | Update the store's prices through `SQA::Stock` first | off |

Run `sqa-cb` with no arguments, `-h` or `--help` for the full usage statement.

Prices are read from `sqa`'s market store and are **not downloaded** unless
`--refresh` is given. The ticker needs history reaching back a little more
than `--years` years.

## Library

```ruby
require "sqa/cb"

forecast = SQA::CB.forecast("nvda", days: 21, trends: 5)

forecast.start                  # the last real bar every trend starts from
forecast.dates                  # the 21 projected trading days

trend = forecast.trends.first   # SQA::CB::Trend
trend.label                     # "1y-10d": starts 10 trading days before the date one year ago
trend.source_from               # first historical date replayed
trend.opens                     # projected opens, one per day (also highs, lows, closes)
trend.final                     # the last projected bar
trend.change_pct(:close)        # percent change from the starting bar

forecast.recent                 # the last 5 real bars
forecast.medians                # one median bar per projected day
forecast.hindcast               # what was projected for those last 5 real bars
forecast.ranges                 # per day: { date:, reach:, low:, high: } for the close

backtest = forecast.backtest    # SQA::CB::Backtest
backtest.typical_miss(1)        # median miss of the close one day ahead, in percent
backtest.reach(10)              # miss that 80% of projections 10 days ahead stayed within
backtest.hit_rate               # percent of the time the direction was right
backtest.skill                  # percent better (or, negative, worse) than assuming no change

outlook = forecast.outlook      # SQA::CB::Outlook
outlook.posterior               # SQA::BI::Posterior over -2 (strong down) .. 2 (strong up)
outlook.posterior.confidence    # 0..1, how concentrated the odds are
outlook.cuts                    # the four percent changes separating the outcomes
outlook.validation              # { calls:, right:, baseline: } on days it had not seen
forecast.envelope(:close)       # per day: { date:, low:, median:, high: }
forecast.to_h                   # plain data, ready for JSON
```

Options are the same as the command line: `days:`, `trends:`, `step:`,
`years:`, `backtest:` and `as_of:`. Pass `market:` to use a store other than
`SQA::Store.market` (the tests use an in-memory stand-in).

## Limits worth knowing

- **Each price array is projected on its own.** Replaying consecutive days
  keeps the four arrays close to their historical relationship, but nothing
  forces a projected high to stay above a projected open or close. A bar that
  looks impossible is a sign the latest bar and the source window's first bar
  had very different shapes.
- **Weekends are skipped; exchange holidays are not.** A projected date can
  fall on a market holiday.
- **Windows that do not fit are left out.** Years the stored history does
  not reach, and windows reaching past either end of it, are skipped, so you
  can get fewer trends than asked for; the heading says how many were
  projected.
- **Prices are used as stored.** A split or other discontinuity inside a
  source window is replayed as if it were a real move.

## Development

Tasks are [asgard](https://github.com/MadBomber/asgard) tasks; there is no
Rakefile.

```bash
asgard test       # minitest with SimpleCov
asgard quality    # every quality gate
ruby -Ilib:test test/sqa/cb/forecast_test.rb
```

## License

Released under the [MIT License](LICENSE.txt).
