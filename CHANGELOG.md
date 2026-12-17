# Changelog

All notable changes to this project will be documented in this file.

## [0.19.0] - 2026-12-17

### Added

- `QuantityRounding` selects how a target quantity is rounded to `base_tick`: `TowardZero`, the default and previous behavior, or `Nearest`, halves away from zero. `RebalancePolicy(quantity_rounding=...)` applies it to every target position of a rebalance, and `calc_base_qty_for_notional` takes it as the `rounding` keyword, so a backtest can size positions as the executing broker does.

## [0.18.0] - 2026-12-01

### Added

- `checkpoint(acc)` captures an `AccountCheckpoint` (`ACCOUNT_CHECKPOINT_VERSION` 1): funding and margin policies, history switches, cash ledgers, the exchange-rate matrix, instrument specifications, positions including pending split factors, borrow-fee clocks and their last trade, open-position and option margin group order with cached group margins, option underlying marks, sequences, the applied trade count, account and interest times, and the running period attribution. `Account(checkpoint, broker; trade_sink, date_format, datetime_format)` rebuilds the account with a caller-supplied broker by registering cash and instruments in order and then restoring the stored state, so every later valuation, fill, cashflow, interest and borrow-fee accrual, funding payment, corporate action and margin result equals the uninterrupted account's. Retained trades and cashflows are not captured. An unsupported version or an inconsistent checkpoint throws an `ArgumentError`. Checkpoints hold only primitives, symbols, times, enums, vectors and plain structs, so any serializer that preserves `Float64` values can store them.
- `Trade.reference_price` is the pre-fill last price a fill was made against, and `Trade.spread_cost_base` is `(fill_price - reference_price) * fill_qty * multiplier` converted into base currency at fill time like `notional_base`. Fills, option strategies, rolls and liquidations record both; expiry settlements use the settlement price as their reference and have no spread cost.
- `PeriodAttribution` sums commissions, spread costs, dividends, funding, interest, borrow fees, other cashflows, turnover and fills in base currency. The account accumulates it on every fill and engine cashflow regardless of `track_trades` and `track_cashflows`; `period_attribution(acc)` reads it and `take_period_attribution!(acc)` reads and resets it. Variation margin is excluded and rejected fills are not attributed. Cash amounts convert at the rates current when read, spread costs and turnover at fill time.
- `broker_validate_instrument(broker, spec)` lets a broker reject an instrument before `register_instrument!` changes any state, including while restoring a checkpoint; the default accepts every instrument.

### Changed

- **Breaking:** `Trade` has two new fields after `notional_base`, so its positional constructor takes `reference_price` and `spread_cost_base` there. The previous positional forms remain and record the fill price as its own reference with zero spread cost.
- Fills require a quote-to-base exchange rate even when trade history is disabled, because turnover and spread costs are attributed in base currency.

## [0.17.1] - 2026-11-10

### Fixed

- The calendar-year stability table of the standard backtest report assigns each period return to the year of the instant before its period-ending timestamp, so a January 1 midnight close belongs to the year just completed. Intraday closes keep their calendar year; observation timestamps and total returns are unchanged.

## [0.17.0] - 2026-10-27

### Added

- `transfer_spot_positions!(acc, transfers, dt)` moves open principal-exchange spot positions to other instruments in the same currencies and multiplier without a fill, as on a ticker change. A batch of `from => to` pairs applies at once, so instruments may swap. The successor takes the quantity, price bases, commission carry, pending split factor, valuation, quotes and borrow-fee clock and is margined under its own instrument; cash and equity are unchanged and no trade or cashflow is recorded. Invalid transfers leave the account unchanged.

## [0.16.0] - 2026-10-24

### Added

- `Account(...; trade_sink)`: every recorded trade (fills, expiry settlements, liquidations) is passed to `on_trade!(sink, trade)` in application order, whether or not `track_trades` retains it. `TradeSinks(sinks...)` fans a trade out to several sinks.
- `TradeAnalytics`: online trade summary, FIFO holding periods, realized-PnL concentration by instrument and closing-fill counts, equal to the functions of a retained trade vector, which now fold over it.
- `Fastback.Artifacts`: `StandardReportInputs` and `report_inputs`, built from an account's retained trades or from a `ReportRecorder` and a `TradeAnalytics` used as trade sinks; `standard_backtest_report(inputs, spec)` writes the same report without the account. `TradeParquetSink` streams the standard trades export in row groups, and `open_parquet_stream`, `write_parquet_batch!` and `close_parquet_stream!` write any Parquet table batch by batch.

### Changed

- `ReportRecorder` records the gross notional traded in each period when it is a trade sink. `StandardBacktestReport` carries `retained_trade_count`; its `trades` are `nothing` for a report built from inputs, whose trades export is written by the sink that streamed them.

## [0.15.0] - 2026-10-18

### Added

- Target-weight rebalancing trades options. An option's weight is its premium value over equity; open options absent from a complete target are orphans like other positions. The option legs of each underlying and quote chain fill as one atomic `fill_option_strategy!` package, chain by chain, after the reductions of other instruments and before their increases, so spreads are margined as a whole. Fully funded accounts scale option purchases with other increases.

### Fixed

- `SpreadFillModel` no longer models a negative option bid: a contract without a bid sells at zero instead of failing validation.

## [0.14.0] - 2026-10-02

### Changed

- **Breaking:** one performance summary. `PerformanceConfig`, `PerformanceSummary`, `performance_summary(returns, config)`, `performance_summary_from_equity`, `AccountPerformanceSummary`, `account_performance_summary`, and `account_performance_summary_from_equity` replace the keyword API and the abbreviated fields (`tot_ret`, `max_dd`, `n_trades`, ...). Undefined metrics are `nothing`, non-finite returns are counted in `ignored_observations`, and `PerformanceConfig` adds the expected-shortfall probability and drawdown method. `performance_summary_table(summary)` takes a computed summary. `Fastback.Artifacts` no longer defines its own copy.
- **Breaking:** the built-in SVG backend of `Fastback.plot_*` renders through `Fastback.Charts`, replacing the separate SVG renderer. SVG calls accept `title`, `width`, `height`, `legend`, `ylims`, and `xaxis_mode`; plots without finite samples throw an `ArgumentError`; cashflows render as one marker series per kind; `plot_title` is Plots-only.

## [0.13.0] - 2026-10-02

### Added

- `Fastback.Charts`: standalone SVG line, scatter, categorical bar, and stacked interval bar charts with two independent vertical axes, and reference lines.
- `Fastback.Artifacts`: the standard backtest report (Markdown, observation and trade Parquet exports, equity, normalized, exposure, and turnover charts), diagnostic tables and charts, normalized performance comparisons, and `CausalBuyAndHoldBenchmark`. Parquet output loads with `using Parquet2` through the new `FastbackParquet2Ext` extension.

### Fixed

- Fully funded rebalancing scales whole tick counts of planned purchases: a unit scale keeps the planned quantities and smaller scales round every leg toward zero. Near-unit scales no longer keep some legs whole through tick snapping, so marginally unaffordable rebalances are reduced consistently.
- FIFO holding periods treat lots that disagree with a trade's pre-fill position as one unknown-entry lot, and close a lot that matches the remaining realized quantity within rounding noise. Floating-point residue no longer appears as extra realized lots.

### Changed

- Accept RiskPerf 0.5.

## [0.12.0] - 2026-09-05

- Limit FX refreshes and rebalancing to active/target positions; reuse rebalance scratch storage.
- Reuse option-fill margin totals and update long-only option margins by delta; skip unchanged margin inputs.
- Speed up position churn and bulk expiry with indexed scheduling and batched cleanup. Public APIs are unchanged.
- Speed up financing, expiry, and FX processing with event indices; reuse validated option-margin projections.
- Eliminate temporary allocations in ordinary fills without trade history; add allocation tests and runtime/scaling benchmarks.
- **Breaking API change:** `Account` gains a third type parameter for trade recording. Constructors and partial annotations such as `Account{DateTime,NoOpBroker}` remain supported; code assuming exactly two parameters must be updated.

## [0.11.0] - 2026-09-05

This release reduces package loading time with fewer dependencies, built-in text
and SVG rendering, and the lighter RiskPerf 0.4 dependency graph.

### Breaking changes ⚠️

- Removed esoteric `plot_violin_realized_returns_by_day` and `plot_violin_realized_returns_by_hour`, their exports and examples, and the optional StatsPlots dependency.
- `Fastback.plot_*` now uses built-in SVG by default. To retain Plots.jl output, run `using Plots` and `set_plot_backend!(:plots)`, or pass `backend=:plots` to individual calls.

### Added

- A unified `Fastback.plot_*` interface with built-in SVG rendering and optional Plots.jl output, selected globally through `set_plot_backend!` or per call with `backend`.
- SVG strings and IO-first `!` methods for balance, equity, open orders, drawdown, exposure, portfolio weights, cashflows, and cumulative realized returns, without additional dependencies.
- SVG plots return inline `Base.HTML` results by default. Use `set_svg_output_format!(:string)` for raw SVG strings or `:html` to restore inline display; individual calls accept an `output_format` override.
- Dark SVG presentation theme, separate equity/drawdown axes, maximum-drawdown markers, and stacked portfolio weights.

### Changed

- Replaced PrettyTables and Crayons with built-in colored text tables for account and exchange-rate displays. Numeric precision, row limits, and terminal-width cropping are preserved; colors follow the IO context.
- Removed the Query dependency; the Plots extension groups realized returns with plain Julia, while documentation examples retain their own Query dependency.
- Require RiskPerf 0.4, which replaces Distributions with StatsFuns and reduces package loading overhead.
- SVG is the primary plotting approach in the README, quickstarts, API guide, and plotting showcases; Plots.jl remains an optional extension.
- Both plotting backends select maximum-drawdown markers by the collector's mode and use non-negative default limits with a bounded number of integer ticks for open-order counts.

## [0.10.0] - 2026-09-01

### Breaking changes ⚠️

- Fastback now requires Julia 1.12 or later; older Julia releases are no longer supported.
- Variation-margin `Trade.fill_pnl_settle` now attributes previously settled mark-to-market P&L to reductions and final expiry. Opening execution-to-mark cash still settles immediately, but remains attached to the open position until exposure is realized. As a result, gross trade P&L and same-fill cash movement can differ.
- Account operations now enforce non-decreasing time consistently. Backdated fills, marks, financing calls, lifecycle operations, and event steps are rejected.
- Direct `update_rate!(acc, ...)` calls are rejected while exposure is open; use `process_step!(...; fx_updates=...)` so dependent values and margins are revalued together.
- `process_step!` and multi-stage lifecycle operations are fail-stop rather than transactional. If one fails, completed changes remain and the account is marked `poisoned`; discard it rather than continuing the backtest.
- `Trade` has a new `preceding_split_factor` field for split-aware analytics. The previous positional constructor remains available and defaults the factor to `1.0`.
- `performance_summary` now interprets `risk_free` and `mar` as annualized simple rates and converts them to per-period thresholds using `periods_per_year`.

### Added

- Optional target-weight portfolio management with `Portfolio`, `TargetWeights`, `RebalancePolicy`, deterministic fill models, explicit futures/perpetual rolls, fully funded cash scaling, exposure snapshots, and reduction-first execution.
- `apply_spot_corporate_action!` for spot splits, reverse splits, and signed cash dividends, including `CashflowKind.CashDividend` and split-aware holding-period reconstruction.
- `AccountPoisonedError` identifies attempts to advance a failed account.
- Boundary validation for fill quantities and ownership, crossed quotes, cash amounts, instrument metadata, exchange rates, and conversion overflows.

### Changed

- `process_step!` coalesces repeated FX, mark, and option-underlying observations with last-observation-wins semantics without copying account-wide state.
- Duplicate market observations are indexed by route, option chain, or instrument, making coalescing linear in the event count.
- `process_expiries!` settles short options first, futures second, and long options last, preserving registration order within each priority group.
- `create_order!` validates account-owned strategy orders, assigns their IDs, and advances account time at order creation; direct `Order(...)` construction remains available as a low-level compatibility path.
- Ordinary fills now plan mark settlement, borrow fees, execution effects, margin, and trade notional before committing; a failed fill leaves marks, cash, positions, financing clocks, and history unchanged.
- Futures/option expiry batches, rolls, liquidation, and corporate actions retain completed changes and poison the account when any later stage fails.
- Exchange-rate updates reject Float64 values whose reciprocal is not finite before resizing or changing the rate matrix.
- `StepSchedule` sorts breakpoints and rejects empty schedules and duplicate timestamps.
- `check_invariants` independently recomputes position values and portfolio margins and now audits registry layout, flat-position state, ledger numerics, and history ordering.
- `calc_base_qty_for_notional` uses tolerance-aware tick arithmetic and clamps to inward tick-aligned quantity bounds.
- Hot fill and mark paths no longer rescan every derived field for finiteness; critical input, route, conversion, and ledger boundaries remain validated.

## [0.9.0] - 2026-05-04

### Added

- Basic listed option support via `ContractKind.Option`, `OptionRight`, `OptionExerciseStyle`, and `option_instrument`.
- Quote-driven option premium accounting, underlying mark updates through `OptionUnderlyingUpdate`, and cash-settled option expiry via `settle_option_expiry!`.
- Conservative short-option margin with instrument-level `option_short_margin_rate` and `option_short_margin_min_rate` parameters, plus bounded multi-leg option margin relief for spreads, butterflies, and condors.
- `fill_option_strategy!` for atomic multi-leg option fills checked against final package buying power.
- IBKR Pro Fixed option commissions with premium tiers and per-order minimums.

## [0.8.0] - 2026-05-03

### Added

- `PerformanceSummary` now includes additional equity-curve diagnostics, changing positional construction and the exact `performance_summary_table` schema.
- `performance_summary` now reports `n_periods`, `best_ret`, `worst_ret`, `positive_period_rate`, `expected_shortfall_95`, `skewness`, `kurtosis`, `downside_vol`, `max_dd_duration`, `pct_time_in_drawdown`, and `omega`.
- `performance_summary_table` exposes the new `PerformanceSummary` fields as Tables.jl columns.

## [0.7.0] - 2026-04-12

### Added

- `PerformanceSummary`, `TradeSummary`, `QuoteTradeSummary`, `SettlementTradeSummary`, `RealizedHoldingPeriod`, and `HoldingPeriodSummary` result types with explicit fields and compact REPL display.
- `performance_summary`, `trade_summary`, `realized_holding_periods`, `holding_period_summary`, and `pnl_concentration` analytics helpers.
- `gross_realized_pnl_quote` and `net_realized_pnl_quote` helpers for quote-currency realized P&L diagnostics.
- `performance_summary_table` as a one-row Tables.jl source exposing the fields of `PerformanceSummary`, including trade diagnostics such as `n_trades`, `n_closing_trades`, `winners`, and `losers`.
- `performance_summary` returns unrounded numeric values with compact display, `trade_summary` groups quote- and settlement-currency diagnostics by currency, and `pnl_concentration` reports realized P&L concentration by bucket and quote currency.

## [0.6.0] - 2026-04-11

### Breaking changes ⚠️

- `Trade` now stores fill-time base-currency traded notional in the new `notional_base` field. Positional `Trade` construction must include this field.

### Added

- `turnover_collector`, `TurnoverValues`, and `TurnoverMode` for account-level turnover series. The collector tracks gross traded notional by period using fill-time base-currency notionals, reports round-trip turnover by default, supports one-way notional turnover via `TurnoverMode.OneWay`, returns `NaN` for nonpositive base-currency equity, and includes the turnover mode in Tables.jl rows.

## [0.5.1] - 2026-03-23

### Changed

- `Cashflow` struct immutable now.
- `Account` constructor parameters `track_trades` and `track_cashflows` to optionally switch off tracking of trades and cashflows. New `trade_count` field that's always populated, even if `track_trades=false`.

## [0.5.0] - 2026-02-15

### Breaking changes ⚠️

- Complete rework of the API with lots of renamings, restructuring and new features.
- Introduction of margin- and futures trading support as first-class concepts.
- Introduction of broker concept.

## [0.4.0] - 2025-09-26

### Breaking changes ⚠️

- `Account` now only uses keyword arguments in constructor
- Renamings for clarity (update any usages accordingly!):

    `cash` -> `cash_balance`

    `cash_object` -> `cash_asset`

    `hash_cash_symbol` -> `has_cash_asset`

    `format_date` -> `format_datetime`

    `register_cash!` -> `register_cash_asset!`

- Split `add_cash!` function into `deposit!` and `withdraw!`  (update any usages accordingly!)
- `should_collect` function must be called for all collectors to determine if a value should be collected
- `predicate` parameter removed from `drawdown_collector` function, only `Period` remains supported

### Added

- Add [Tables.jl](https://github.com/JuliaData/Tables.jl) integration for account artefacts and collectors
- New Glossary page in docs
- Generalized support for arbitrary `Dates.AbstractTime` types across the package for date/time handling instead of just `DateTime`
- Example integrations for `NanoDates.jl` and `Timestamps64.jl` time provider packages

### Changed

- Consistently use of `qty` instead of `quantity` for display outputs
- Explicitly export all public API functions in `Fastback.jl`

## [0.3.0] - 2025-09-25

- Introduce optional take_profit and stop_loss fields for Order
- Switch to [TestItemRunner.jl](https://github.com/julia-vscode/TestItemRunner.jl) for unit tests

## [0.2.0] - 2025-09-23

- Update code to integrate PrettyTables v3 due to breaking changes
- Set PrettyTables v3 compatibility constraint in Project.toml

## [0.1.0] - 2025-07-23

- First release
