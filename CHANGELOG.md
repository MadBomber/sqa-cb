## [Unreleased]

## [0.1.0]

- Initial version. `SQA::CB.forecast` projects a ticker's open, high, low and
  close forward by replaying the day-over-day percentage changes of source
  windows around the same date one year ago, each price array on its own,
  from the latest bar in sqa's market store.
- Source windows around the same date in each of the past `years:` years
  (`trends:` windows per year, `step:` trading days apart) give several trends, and
  `Forecast#envelope` gives the low, median and high across them for each day.
- `Forecast#recent` and `Forecast#medians`: the latest real bars and the
  per-day median bar of the trends. The `sqa-cb` table prints the last 5
  actual days followed by the projected medians.
- `Forecast#backtest`: re-runs the forecast from each of the last `backtest:`
  trading days, seeing only the bars up to that day, and scores it against
  what followed: typical miss by days ahead, direction hit rate, and a
  comparison with assuming no change. `Forecast#ranges` gives each projected
  close the range 80% of those past projections stayed within, and
  `Forecast#hindcast` gives what was projected for the latest real bars. The
  table prints all three.
- `Forecast#outlook`: probabilities for five outcomes of the close at the end
  of the period (strong down to strong up, sized to the ticker's typical
  move), from the `sqa-bi` gem's Bayesian predictor trained on the ticker's
  own past projections. Reports confidence, how far the projection moved the
  odds, and a walk-forward held-out check against naming the commonest
  outcome. Adds `sqa-bi >= 0.1.1` as a dependency. `backtest:` defaults to 250.
- `sqa-cb` executable with table, CSV and JSON output, `--as-of` for
  projecting from a past date, and opt-in `--refresh`.
