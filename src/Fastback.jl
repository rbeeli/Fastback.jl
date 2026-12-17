module Fastback

const Price = Float64           # quote bid/ask, traded price
const Quantity = Float64        # trade volume / number of shares

include("utils.jl")
include("enums.jl")
include("errors.jl")
include("cash.jl")
include("instrument.jl")
include("order.jl")
include("trade.jl")
include("position.jl")
include("fill_plan.jl")
include("text_tables.jl")
include("exchange_rates.jl")
include("cashflows.jl")
include("attribution.jl")
include("broker/base.jl")
include("broker/no_op.jl")
include("broker/flat_fee.jl")
include("broker/ibkr_pro_fixed.jl")
include("broker/binance.jl")
include("portfolio_state.jl")
include("account.jl")
include("event_state.jl")
include("options.jl")
include("contract_math.jl")
include("interest.jl")
include("borrow_fees.jl")
include("funding.jl")
include("execution.jl")
include("risk.jl")
include("margin.jl")
include("logic.jl")
include("corporate_actions.jl")
include("invariants.jl")
include("portfolio.jl")
include("collectors/periodic.jl")
include("collectors/predicate.jl")
include("collectors/extrema.jl")
include("collectors/drawdown.jl")
include("collectors/portfolio_weights.jl")
include("collectors/turnover.jl")
include("analytics.jl")
include("tables.jl")
include("print.jl")
include("charts.jl")
include("plots.jl")
include("plots_svg.jl")
include("artifacts.jl")
include("backtest_runner.jl")
include("liquidation.jl")
include("events.jl")
include("checkpoint.jl")

# Core types
export Price,
    Quantity,
    TradeDir,
    SettlementStyle,
    MarginRequirement,
    MarginAggregation,
    ContractKind,
    OptionRight,
    OptionExerciseStyle,
    OptionStrategyCommissionMode,
    AccountFunding,
    CashflowKind,
    OrderRejectReason,
    OrderRejectError,
    AccountPoisonedError,
    TradeReason,
    OrphanPositionPolicy,
    QuantityRounding,
    AbstractBroker,
    NoOpBroker,
    FlatFeeBroker,
    IBKRProFixedBroker,
    BinanceBroker,
    StepSchedule,
    value_at,
    CommissionQuote,
    Cash,
    CashSpec,
    Instrument,
    InstrumentSpec,
    Order,
    Trade,
    Cashflow,
    Position,
    Account,
    ExchangeRates,
    PeriodAttribution,
    AccountCheckpoint,
    ACCOUNT_CHECKPOINT_VERSION

# Trade direction helpers
export trade_dir,
    is_long,
    is_short,
    opposite_dir

# Broker hooks
export broker_commission,
    broker_validate_instrument,
    broker_option_strategy_commissions!,
    broker_interest_rates,
    broker_short_proceeds_rates

# Order and trade utilities
export symbol,
    notional_value,
    realized_notional_quote,
    fill_order!,
    fill_option_strategy!,
    roll_position!,
    apply_spot_corporate_action!,
    transfer_spot_positions!,
    is_realizing,
    realized_return_gross,
    realized_return_net

# Cash ledger operations
export cash_asset,
    cash_index,
    has_cash_asset,
    register_cash_asset!

# Account operations
export quote_cash,
    settle_cash,
    margin_cash,
    get_rate_base_ccy,
    to_settle,
    to_quote,
    to_margin,
    to_base,
    cash_balance,
    equity,
    equity_base_ccy,
    balance_base_ccy,
    init_margin_used,
    init_margin_used_base_ccy,
    maint_margin_used,
    maint_margin_used_base_ccy,
    available_funds,
    available_funds_base_ccy,
    excess_liquidity,
    excess_liquidity_base_ccy,
    maint_deficit_base_ccy,
    init_deficit_base_ccy,
    is_under_maintenance,
    deposit!,
    withdraw!,
    accrue_interest!,
    accrue_borrow_fees!,
    apply_funding!,
    register_instrument!,
    get_position,
    is_exposed_to,
    create_order!,
    oid!,
    format_datetime,
    liquidate_all!,
    liquidate_to_maintenance!,
    period_attribution,
    take_period_attribution!,
    checkpoint

# Position analytics
export has_exposure,
    value_quote,
    pnl_quote

# Contract math
export calc_value_quote,
    calc_pnl_quote,
    option_intrinsic_value,
    option_underlying_price,
    update_option_underlying_price!,
    margin_init_margin_ccy,
    margin_maint_margin_ccy

# Exchange rate utilities
export get_rate,
    get_rates_matrix,
    update_rate!

# Portfolio logic
export update_marks!,
    settle_expiry!,
    settle_option_expiry!

# Target-weight portfolio management
export AccountSnapshot,
    PortfolioExposure,
    TargetWeights,
    RebalancePolicy,
    RollTransition,
    FillContext,
    AbstractFillModel,
    TopOfBookFillModel,
    SpreadFillModel,
    ModelFill,
    RebalanceResult,
    Portfolio,
    account_snapshot,
    portfolio_exposure,
    model_fill,
    rebalance!

# Collectors
export PeriodicValues,
    PredicateValues,
    DrawdownValues,
    PortfolioWeightsValues,
    TurnoverValues,
    DrawdownMode,
    TurnoverMode,
    dates,
    periodic_collector,
    predicate_collector,
    drawdown_collector,
    portfolio_weights_collector,
    turnover_collector,
    should_collect,
    MinValue,
    MaxValue,
    min_value_collector,
    max_value_collector

# Event driver
export MarkUpdate,
    OptionUnderlyingUpdate,
    FundingUpdate,
    FXUpdate,
    advance_time!,
    process_step!,
    process_expiries!

# Backtesting
export batch_backtest

# Tables integration
export balances_table,
    equities_table,
    positions_table,
    trades_table,
    cashflows_table

# Analytics
export PerformanceConfig,
    PerformanceSummary,
    AccountPerformanceSummary,
    performance_summary,
    performance_summary_from_equity,
    account_performance_summary,
    account_performance_summary_from_equity,
    performance_summary_table,
    TradeSummary,
    QuoteTradeSummary,
    SettlementTradeSummary,
    RealizedHoldingPeriod,
    HoldingPeriodSummary,
    gross_realized_pnl_quote,
    net_realized_pnl_quote,
    TradeAnalytics,
    TradeSinks,
    on_trade!,
    trade_summary,
    realized_holding_periods,
    holding_period_summary,
    pnl_concentration

# Formatting helpers
export format_cash,
    format_base,
    format_quote,
    calc_base_qty_for_notional,
    has_expiry,
    is_expired,
    is_active,
    ensure_active,
    spot_instrument,
    perpetual_instrument,
    future_instrument,
    option_instrument

# Printing helpers
export print_cash_balances,
    print_equity_balances,
    print_positions,
    print_trades,
    print_cashflows

# Unified plotting interface (built-in SVG and optional Plots.jl backend)
export plot_backend,
    set_plot_backend!,
    svg_output_format,
    set_svg_output_format!,
    plot_title,
    plot_title!,
    plot_balance,
    plot_balance!,
    plot_equity,
    plot_equity!,
    plot_open_orders_count,
    plot_open_orders_count!,
    plot_drawdown,
    plot_drawdown!,
    plot_equity_drawdown,
    plot_equity_drawdown!,
    plot_exposure,
    plot_exposure!,
    plot_portfolio_weights_over_time,
    plot_portfolio_weights_over_time!,
    plot_cashflows,
    plot_cashflows!,
    plot_realized_cum_returns_by_hour,
    plot_realized_cum_returns_by_hour!,
    plot_realized_cum_returns_by_weekday,
    plot_realized_cum_returns_by_weekday!

# Utilities
export params_combinations

# Standalone SVG charts and standard backtest artifacts
export Charts, Artifacts

end # module
