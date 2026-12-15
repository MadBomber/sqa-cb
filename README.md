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

## Picking windows by likeness instead of by calendar

`--mode similar` chooses the source windows differently. Instead of the same
calendar date in past years, it looks for the past stretches whose close
moved most like it has over the latest `--lookback` trading days (21 by
default), and replays what followed each of them.

- **Likeness compares shape, not size.** Each stretch's daily close changes
  are divided by that stretch's own volatility and accumulated into a path;
  two stretches are alike when their paths stay close together.
- **Replayed moves are scaled to today's volatility.** Each match's moves are
  multiplied by the stock's volatility now over its volatility then (limited
  to between half and double), so a calm stretch replayed onto a turbulent
  stock swings the way the stock does today.
- `--years` is how far back to search, `--trends` how many matches to use,
  and `--step` the least number of trading days between two matches, so
  near-identical neighbors do not fill the list. Search widely: `-y 10`.
- Only bars up to the day the forecast starts from are searched, and a match
  must have its whole following period in the past. The backtest relies on
  this.

Whichever mode you run, the backtest prints how the other one scored on the
same days.

### What the backtest says about both

Neither way of picking windows beats assuming no change. Scored over 500 past
days per ticker (percent by which misses were smaller than the no-change
miss; negative is worse):

| 21 days ahead | NVDA | AAPL | IBM | KO |
|---|---|---|---|---|
| calendar, 1 year, 5 windows | -31.9 | -8.9 | -15.8 | -18.5 |
| calendar, 10 years, 1 window each | -13.9 | -1.4 | -8.2 | -1.0 |
| similar, 10 years, 5 matches | -25.3 | -12.9 | -10.2 | -14.2 |
| similar, 10 years, 20 matches | -13.1 | -2.1 | -3.6 | -3.3 |
| similar, 10 years, 20 matches, 63-day lookback | -6.9 | -2.1 | -1.5 | -5.9 |

Ten days ahead looks the same. Using more windows shrinks the loss in either
mode, but that is the median of many replays settling toward "no change",
not the method finding something. The direction was right between 46% and
61% of the time, with no setting reliably above a coin toss.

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
sqa-cb NVDA -m similar -y 10 -n 20   # the 20 stretches most like the last 21 days
sqa-cb NVDA -d 63 -n 9 -s 3      # a quarter ahead, 9 windows 3 days apart
sqa-cb IBM KO -d 10              # several tickers, one after another
sqa-cb NVDA -a 2026-06-30        # project from a past date, to compare with what happened
sqa-cb NVDA -f csv -o nvda.csv   # every projected bar of every trend
sqa-cb NVDA -f json              # trends and per-day ranges for all four arrays
```

```
NVDA  10 trading days from 2026-12-11  (5 trends, calendar)

Actual, and the close the replay projected before these 5 days
Date            Open      High       Low     Close  Proj cls     Miss%
2026-12-07    129.68    132.46    126.54    130.87    136.30     +4.15
2026-12-08    130.77    132.93    128.75    129.86    138.55     +6.69
2026-12-09    129.96    134.39    128.76    132.82    139.73     +5.21
2026-12-10    130.74    132.89    125.08    125.57    138.29    +10.13
2026-12-11    125.35    128.92    123.88    127.53    136.96     +7.39

Projected, shrunk toward no change, and the range of its close
Date            Open      High       Low     Close   80% low  80% high
2026-12-14    125.45    128.94    123.66    127.25    118.14    134.93
2026-12-15    125.15    128.59    123.75    127.49    114.95    138.71
...
2026-12-25    125.18    128.72    123.68    127.62    105.65    151.95

Backtest of 250 past projections of the close
  Typical miss     1.8% on day 1, 5.7% on day 10
  Direction right  50.8% of the time
  Against assuming no change: misses were 16.7% larger (worse)
  The similar picker instead: misses were 9.5% larger (worse)
  Shrink weight    0.18  (0 is no change, 1 is the replay as it stands)
  Shrunk, against assuming no change: misses were 0.1% larger (worse)
  80% range held   71.5% of 2310 past days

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

Replays of past percentage moves, not predictions. Educational use only.

```

The first block is the last 5 actual trading days. **Proj cls** is the close
that the replay, with these same settings, projected for each of those days,
made from the bar just before them; **Miss%** is how far that was from the
actual close (positive means the projection was too high).

The second block is the projection for each coming day. It starts as the
**median of the trends** (the middle value of each price array across the
trends, each array on its own) and is then **shrunk toward no change**: only
the share of the projected move that the backtest says has been worth
keeping is kept. **80% low** and **80% high** are the range for the close.
Both are described next.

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

- **Typical miss**: the median miss of the replay, before shrinking, on the
  first and last day of the period.
- **Direction right**: how often the close moved the way it was projected to.
  A coin flip is 50%.
- **Against assuming no change**: the average miss compared with the miss you
  would get by projecting that the close stays where it is. "Smaller
  (better)" means the replay beat doing nothing; "larger (worse)" means it
  did not, and the projection is adding noise for this ticker and period.

### Shrinking toward no change

The replay usually does worse than assuming no change, so the projection is
not printed as it stands. The backtest works out the **shrink weight**: the
share of the replay's projected move that, kept, would have made the past
projections miss least. It runs from 0 (assume no change) to 1 (the replay
as it stands). Every price of the projected bars is moved back toward the
starting bar's by that share, each price array on its own.

- A weight near 0 says the replay has told you almost nothing about this
  ticker lately, and the projected bars will sit close to the latest one.
- **Shrunk, against assuming no change** scores the shrunk projections the
  way they would have been made at the time: each past projection is shrunk
  by a weight worked out only from projections whose results were already
  known that day.

### The 80% range

For each past projection, the backtest records how far the actual close
landed from the shrunk projection, counted in units of the stock's daily
volatility at the time (the standard deviation of its last 63 daily close
changes). For a day N trading days ahead, **80% low** and **80% high** span
the middle 80% of those distances N days ahead, converted back to prices at
the volatility now.

- The range widens with distance, and it is wider when the stock has lately
  been more volatile.
- It need not be even either side: if closes have tended to land above the
  projection, more of the range is above.
- **80% range held** is the test: the share of past days on which the actual
  close fell inside a range built only from what was known at the time. Near
  80% means the range has been about right; well below means too narrow.

### What the backtest says about shrinking and the range

Over 500 past days per ticker, 21 days ahead, default settings:

| | NVDA | AAPL | IBM | KO |
|---|---|---|---|---|
| Replay as it stands, against no change | -31.9% | -8.9% | -15.8% | -18.5% |
| Shrunk, against no change | -4.1% | -2.2% | -6.0% | +0.1% |
| Shrink weight | 0.14 | 0.31 | 0.21 | 0.21 |
| 80% range held | 77.0% | 81.8% | 74.2% | 76.8% |
| Typical width of the range | 17% | 15% | 18% | 8% |

Shrinking removes most of the replay's loss but does not turn it into a
gain: the shrunk projection is about as good as assuming no change, a little
worse on most tickers. The range is the more useful result. In these 500-day
runs it held between 74% and 84% of the time across both modes and both
periods tested; with the default 250 days, NVDA ten days ahead held 71.5%.
So it runs narrow on some tickers and should be read as "about three days in
four", not a firm 80%.

This is a measure of how the method has done **lately on this ticker**. It is
not a probability that the next projection is right, and three things limit
it:

- The past forecasts start on consecutive days, so their periods overlap and
  they are not independent. Two hundred and fifty of them is far fewer than
  that many separate trials.
- A stretch of days the method happened to fit says nothing about the next.
- The range is for the close only.
- The shrink weight and the range are fitted to the same past year they
  describe. The "shrunk" and "range held" lines are the honest scores,
  because they use only what was known on each day.

| Option | Meaning | Default |
|---|---|---|
| `-d`, `--days N` | Period of performance, in trading days | 21 |
| `-m`, `--mode MODE` | `calendar` (same date in past years) or `similar` (stretches most like the latest days) | `calendar` |
| `-n`, `--trends N` | Source windows (trends): per past year, or matches in all for `similar` | 5 |
| `-s`, `--step N` | Trading days between source windows (`similar`: at least) | 5 |
| `-y`, `--years N` | `calendar`: the same date 1, 2, ... N years ago; `similar`: years back to search | 1 |
| `-l`, `--lookback N` | `similar`: recent trading days to match | 21 |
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
forecast.weight                 # share of the projected move kept: 0.0 (no change) to 1.0
forecast.shrunk                 # the medians shrunk toward no change by that weight
forecast.ranges                 # per day: { date:, low:, high: } for the shrunk close

backtest = forecast.backtest    # SQA::CB::Backtest
backtest.typical_miss(1)        # median miss of the close one day ahead, in percent
backtest.hit_rate               # percent of the time the direction was right
backtest.skill                  # percent better (or, negative, worse) than assuming no change
backtest.shrunk_skill           # the same for the shrunk projections, scored walking forward
backtest.coverage               # { held:, trials: } how often the 80% range held, walking forward

forecast.rival.backtest.skill   # the same score with the other window picker

outlook = forecast.outlook      # SQA::CB::Outlook
outlook.posterior               # SQA::BI::Posterior over -2 (strong down) .. 2 (strong up)
outlook.posterior.confidence    # 0..1, how concentrated the odds are
outlook.cuts                    # the four percent changes separating the outcomes
outlook.validation              # { calls:, right:, baseline: } on days it had not seen
forecast.envelope(:close)       # per day: { date:, low:, median:, high: }
forecast.to_h                   # plain data, ready for JSON
```

Options are the same as the command line: `days:`, `trends:`, `step:`,
`years:`, `mode:`, `lookback:`, `backtest:` and `as_of:`. Pass `market:` to use a store other than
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
