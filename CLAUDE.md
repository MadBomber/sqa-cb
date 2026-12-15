# CLAUDE.md

Guidance for Claude Code (claude.ai/code) working in this repository.
The workspace-level `sqa_project/CLAUDE.md` covers cross-repo structure,
bundle mode, and the shared quality gates; this file covers what is
specific to `sqa-cb`.

## What this gem is

`SQA::CB` ("crystal ball") projects a ticker's daily open, high, low and
close forward by replaying day-over-day percentage changes taken from the
same stock around the same date in each of the past `years` years (default
one). Each year contributes `trends` source windows, `step` trading days
apart and centered on that date; every window is one trend, and the trends
give a low/median/high range per projected day. `years: N, trends: 1` is
the user's original idea (the same date in each of several past years); the
shifted windows were added on top of it.

It is a replay of history, **not a prediction**. Keep the risk warning in
`README.md` and the caveat line in `Report::CAVEAT` and the CLI description.

## The rule the design follows

**Each price array is projected on its own**, from its own previous-day
percentage change (open against the previous open, and so on). This is the
user's stated requirement. Do not "repair" projected bars by clamping the
high/low around the open/close, and do not derive one array from another.

A random-resampling (bootstrap) mode was tried and removed on 2026-12-14:
shuffling days makes the four independently compounded arrays drift apart
and produces impossible bars (high below low). Consecutive-day replay does
not, because the per-array products telescope. Any new source of windows
must hold up under that check before it ships.

## Layout

```
lib/sqa/cb.rb            SQA::CB.forecast, SQA::CB.refresh, COLUMNS
lib/sqa/cb/changes.rb    pure percentage-change arithmetic (between, apply, series, compound)
lib/sqa/cb/history.rb    stored bars, changes between them, the one-year anchor
lib/sqa/cb/sources.rb    Window, Replay (picks source windows by calendar)
lib/sqa/cb/similar.rb    Similar (picks them by likeness to the latest days; volatility-scaled)
lib/sqa/cb/trend.rb      one projected path
lib/sqa/cb/calibration.rb Calibration (shrink weight and volatility-scaled ranges from checks)
lib/sqa/cb/backtest.rb   Check, Trial, Backtest (scores past forecasts against what followed)
lib/sqa/cb/outlook.rb    Outlook (sqa-bi posterior over five outcomes, trained on past projections)
lib/sqa/cb/forecast.rb   ties it together: trends, envelope, medians, shrunk, hindcast, ranges, outlook, to_h
lib/sqa/cb/report.rb     table / csv / json text
lib/sqa/cb/cli.rb        the sqa-cb executable's options
```

Index convention: `history.changes[i]` is the move from `bars[i]` to
`bars[i + 1]`. The window at offset `k` from a year's anchor uses `changes[anchor + k, days]`,
which are the moves landing on `bars[anchor + k + 1 .. anchor + k + days]`.

## Two window pickers (`mode:`)

`Forecast::PICKERS` maps `settings.mode` to the class that returns the
`Window`s: `Replay` (`:calendar`, the default and the user's original idea)
or `Similar` (`:similar`). Both take `(history, settings)` and answer
`#windows`; a new picker only has to do the same.

`Similar` compares the latest `lookback` close moves with every earlier
stretch by shape (moves divided by the stretch's own volatility, accumulated
into a path; sum of squared gaps), keeps the best `trends` matches at least
`step` days apart, and scales each match's following moves by
volatility-now / volatility-then, clamped to `Similar::LIMITS`. Volatility
at or below `Similar::QUIET` is treated as zero: on a perfectly steady
series the deviation is rounding noise, and dividing two such numbers
produced arbitrary factors until that guard went in.

`sqa`'s `SQA::PatternMatcher#find_similar` was looked at and not used: it
takes a whole `SQA::Stock` and searches all of its prices, so the backtest
could not give it a history cut off at an earlier bar.

Speed: `History#shapes` caches each stretch's shape by where it ends, and
`History#upto` shares that cache with earlier views, since a stretch depends
only on bars before its end. Without it the backtest recomputes every shape
for each of its ~270 past forecasts.

**Measured 2026-12-15, 500 past days, NVDA/AAPL/IBM/KO, 10 and 21 days
ahead: no setting of either picker beat assuming no change** (the README has
the table). More windows shrink the loss only because the median drifts
toward no change. Do not describe `similar` as an improvement; it is an
alternative that scores about the same. The user was told this.

## The backtest (the "confidence" measure)

The user asked for a confidence measure built from past projections versus
what actually happened. `Backtest` re-runs the same forecast from each of the
last `settings.backtest` bars through `Forecast#from(index)`, which hands the
past forecast a history cut off at that bar (`History#upto`). **A past
forecast must never see the bars it is checked against**; that is what makes
the scores honest, and `backtest_test.rb` has a test for it.

Misses are grouped by lead (trading days ahead). `Backtest#skill` compares
the raw replay's misses with assuming no change; keep printing it, including
when it is negative. Do not turn these into a single "confidence %": the
overlapping past forecasts are not independent trials, and the README says
so.

## Shrinking and the calibrated range (`Calibration`)

Added 2026-12-15 after the user said the predictions were bad and neither
picker beat no change. The table prints `Forecast#shrunk`, not the raw
medians; `medians`, `hindcast`, typical miss, hit rate and `skill` stay raw.

- `Calibration#weight` is the least-squares share of the projected close
  return to keep, clamped to 0..1. `Forecast#shrunk` applies it to all four
  price arrays with `Changes.blend`, each on its own.
- A residual is how far the actual close landed from the shrunk close, in
  units of `History#volatility` at the origin (63 days; 21 was tried and
  covered slightly worse). `Calibration::Band` keeps the 10th and 90th
  percentile per lead; `Forecast#ranges` converts them at today's
  volatility. Fewer than `MINIMUM` residuals at a lead gives nil bounds.
- **Two calibrations, on purpose.** `Backtest#calibration` learns from every
  check and is what today's forecast uses. `Backtest#trials` re-does each
  past check with a calibration limited to checks whose actuals were known
  by that origin (`Check#known_at <= index`); `shrunk_skill` and `coverage`
  come from the trials. Never score with the all-checks calibration: it
  would be fitted to the days it is scored on.
- Measured 500 days, four tickers, both modes, 10 and 21 days: shrunk skill
  ran -6.0% to +0.4% (the raw replay: -32% to -1%), coverage of the 80%
  range 74% to 84% (NVDA at the default 250 days, 10 ahead: 71.5%). So shrinking makes the projection about as good as no
  change, not better, and the range runs a little narrow. Say exactly that;
  the user was told.

## The outlook (sqa-bi)

`Outlook` trains `SQA::BI::TimeSeriesPredictor` on this ticker's past
projections whose period has finished (`settings.backtest` of them, ending
`settings.days` bars before the latest), then queries it with today's
projection. `sqa-bi` is a runtime dependency for this alone; the core math
stays in `sqa-bi`, the market-facing features stay here.

- Outcomes are five buckets cut at `EDGES` times the "typical move" (median
  absolute period change of the close), so they fit any ticker and horizon.
- Features (`Outlook.features`) are standardized over the samples and the
  bandwidth is Scott's rule, because the kernel density uses Euclidean
  distance. The bucket cuts and the scaling are computed over all samples,
  including in the held-out check; only the training order is walk-forward.
- `Outlook#validation` teaches the model a sample only once its period has
  finished (`index - days`). Keep that gap: without it the check sees the
  future.
- **The odds are overconfident** on real data (NVDA: 83% on one outcome, top
  call right 23% held-out against a 19% baseline), because overlapping
  periods make near-duplicate samples. Always print the held-out line beside
  the odds, and do not present "Confidence" as a chance of being right.
- The default `backtest` went from 60 to 250 when the outlook was added, to
  give the predictor enough samples. `Forecast#from` memoizes past forecasts
  and `History#upto` shares the parent's changes, which is what keeps 270
  past forecasts fast and small.

## Data access

Prices come only through `SQA::Store.market#prices`; never open `sqa.db`
here. Nothing is downloaded unless `--refresh` / `SQA::CB.refresh` is used.
Tests use `FakeMarket` (in `test/test_helper.rb`) and never touch the real
store.

## Commands

```bash
asgard test
asgard quality          # must show no FAIL
ruby -Ilib:test test/sqa/cb/sources_test.rb
bin/sqa-cb NVDA -d 10   # runs straight from the checkout (LaunchBundle)
```

`bin/sqa-cb` must keep printing its usage statement for no arguments, `-h`
and `--help`.
