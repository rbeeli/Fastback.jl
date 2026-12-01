using Dates
using TestItemRunner

@testitem "trades record reference prices and spread costs in base currency" begin
    using Test, Fastback, Dates

    acc = Account(; base_currency=CashSpec(:USD), funding=AccountFunding.Margined, broker=FlatFeeBroker(; fixed=1.0))
    register_cash_asset!(acc, CashSpec(:EUR))
    update_rate!(acc, :EUR, :USD, 1.5)
    deposit!(acc, :USD, 100_000.0)
    stock = register_instrument!(acc, spot_instrument(:ABC, :ABC, :USD;
        margin_init_long=0.5, margin_init_short=0.5, margin_maint_long=0.25, margin_maint_short=0.25))
    perp = register_instrument!(acc, perpetual_instrument(:BTCEUR, :BTC, :EUR;
        margin_requirement=MarginRequirement.PercentNotional,
        margin_init_long=0.1, margin_init_short=0.1, margin_maint_long=0.05, margin_maint_short=0.05,
        settle_symbol=:USD))
    dt = DateTime(2026, 1, 1)

    bought = fill_order!(acc, create_order!(acc, stock, dt, 101.0, 10.0);
        dt=dt, fill_price=101.0, bid=99.0, ask=101.0, last=100.0)
    @test bought.reference_price == 100.0
    @test bought.spread_cost_base == 10.0

    improved = fill_order!(acc, create_order!(acc, stock, dt, 99.5, -4.0);
        dt=dt, fill_price=100.5, bid=99.0, ask=101.0, last=100.0)
    @test improved.reference_price == 100.0
    @test improved.spread_cost_base == -2.0

    sold = fill_order!(acc, create_order!(acc, perp, dt, 199.0, -2.0);
        dt=dt, fill_price=199.0, bid=199.0, ask=201.0, last=200.0)
    @test sold.reference_price == 200.0
    @test sold.spread_cost_base ≈ (199.0 - 200.0) * -2.0 * 1.5
    @test sold.notional_base ≈ 199.0 * 2.0 * 1.5

    process_step!(acc, dt + Day(1); marks=[MarkUpdate(stock.index, 99.0, 101.0, 100.0)])
    liquidated = liquidate_all!(acc, dt + Day(2))
    closed = only(filter(t -> t.order.inst === stock, liquidated))
    @test closed.reason == TradeReason.Liquidation
    @test closed.reference_price == 100.0
    @test closed.spread_cost_base == (99.0 - 100.0) * -6.0

    attribution = period_attribution(acc)
    @test attribution.spread_costs ≈ sum(t.spread_cost_base for t in acc.trades)
    @test attribution.turnover ≈ sum(t.notional_base for t in acc.trades)
    @test attribution.commissions ≈ sum(t.commission_settle for t in acc.trades)
    @test attribution.trades == length(acc.trades)
end

@testitem "option strategy and expiry trades carry reference prices" begin
    using Test, Fastback, Dates

    acc = Account(; base_currency=CashSpec(:USD), funding=AccountFunding.Margined, broker=NoOpBroker())
    deposit!(acc, :USD, 100_000.0)
    dt = DateTime(2026, 1, 1)
    expiry = DateTime(2026, 1, 15)
    long = register_instrument!(acc, option_instrument(:U_C100, :U, :USD; strike=100.0, expiry=expiry, right=OptionRight.Call))
    short = register_instrument!(acc, option_instrument(:U_C110, :U, :USD; strike=110.0, expiry=expiry, right=OptionRight.Call))
    orders = [create_order!(acc, long, dt, 6.1, 1.0), create_order!(acc, short, dt, 1.9, -1.0)]
    trades = fill_option_strategy!(acc, orders; dt=dt,
        fill_prices=[6.1, 1.9], bids=[5.9, 1.9], asks=[6.1, 2.1], lasts=[6.0, 2.0], underlying_price=105.0)
    @test [t.reference_price for t in trades] == [6.0, 2.0]
    @test trades[1].spread_cost_base ≈ 0.1 * 1.0 * 100.0
    @test trades[2].spread_cost_base ≈ -0.1 * -1.0 * 100.0

    process_step!(acc, expiry + Day(1); option_underlyings=[OptionUnderlyingUpdate(:U, :USD, 108.0)])
    expiries = filter(t -> t.reason == TradeReason.Expiry, acc.trades)
    @test length(expiries) == 2
    @test all(t -> t.reference_price == t.fill_price && t.spread_cost_base == 0.0, expiries)
    attribution = period_attribution(acc)
    @test attribution.trades == 4
    @test attribution.spread_costs ≈ 20.0
    @test attribution.turnover ≈ sum(t.notional_base for t in acc.trades)
end

@testitem "period attribution accumulates without retained history and resets" begin
    using Test, Fastback, Dates

    broker = FlatFeeBroker(; fixed=2.0,
        lend_by_cash=Dict(:USD => 0.05, :EUR => 0.04),
        borrow_by_cash=Dict(:USD => 0.10, :EUR => 0.10))
    acc = Account(; base_currency=CashSpec(:USD), funding=AccountFunding.Margined, broker=broker,
        track_trades=false, track_cashflows=false)
    register_cash_asset!(acc, CashSpec(:EUR))
    update_rate!(acc, :EUR, :USD, 1.5)
    deposit!(acc, :USD, 10_000.0)
    deposit!(acc, :EUR, 1_000.0)
    stock = register_instrument!(acc, spot_instrument(:ABC, :ABC, :USD;
        margin_init_long=0.5, margin_init_short=0.5, margin_maint_long=0.25, margin_maint_short=0.25))
    short_stock = register_instrument!(acc, spot_instrument(:XYZ, :XYZ, :USD;
        margin_init_long=0.5, margin_init_short=0.5, margin_maint_long=0.25, margin_maint_short=0.25,
        short_borrow_rate=0.1))
    perp = register_instrument!(acc, perpetual_instrument(:BTCEUR, :BTC, :EUR;
        margin_requirement=MarginRequirement.PercentNotional,
        margin_init_long=0.1, margin_init_short=0.1, margin_maint_long=0.05, margin_maint_short=0.05))
    dt = DateTime(2030, 1, 1)
    accrue_interest!(acc, dt)

    @test fill_order!(acc, create_order!(acc, stock, dt, 101.0, 10.0);
        dt=dt, fill_price=101.0, bid=99.0, ask=101.0, last=100.0) === nothing
    fill_order!(acc, create_order!(acc, short_stock, dt, 50.0, -4.0);
        dt=dt, fill_price=50.0, bid=50.0, ask=50.0, last=50.0)
    fill_order!(acc, create_order!(acc, perp, dt, 199.0, -2.0);
        dt=dt, fill_price=199.0, bid=199.0, ask=201.0, last=200.0)
    perp_mark = get_position(acc, perp).mark_price
    apply_funding!(acc, perp, dt; funding_rate=0.001)
    apply_spot_corporate_action!(acc, stock, dt; cash_dividend_per_unit=0.5)

    # A rejected fill is not attributed.
    before_rejection = period_attribution(acc)
    @test_throws OrderRejectError fill_order!(acc, create_order!(acc, stock, dt, 101.0, 1.0e9);
        dt=dt, fill_price=101.0, bid=99.0, ask=101.0, last=100.0)
    @test period_attribution(acc) == before_rejection

    usd_before = cash_balance(acc, cash_asset(acc, :USD))
    eur_before = cash_balance(acc, cash_asset(acc, :EUR))
    later = dt + Day(365)
    accrue_borrow_fees!(acc, later)
    usd_after_fees = cash_balance(acc, cash_asset(acc, :USD))
    accrue_interest!(acc, later)
    usd_interest = cash_balance(acc, cash_asset(acc, :USD)) - usd_after_fees
    eur_interest = cash_balance(acc, cash_asset(acc, :EUR)) - eur_before

    attribution = take_period_attribution!(acc)
    @test isempty(acc.trades)
    @test isempty(acc.cashflows)
    @test attribution.trades == 3 == acc.trade_count
    @test attribution.commissions ≈ 2.0 + 2.0 + 2.0 * 1.5
    @test attribution.spread_costs ≈ 10.0 * 1.0 + (-2.0) * (199.0 - 200.0) * 1.5
    @test attribution.turnover ≈ 10.0 * 101.0 + 4.0 * 50.0 + 2.0 * 199.0 * 1.5
    @test attribution.funding ≈ 2.0 * perp_mark * 0.001 * 1.5
    @test attribution.dividends ≈ 5.0
    @test attribution.borrow_fees ≈ usd_after_fees - usd_before
    @test attribution.borrow_fees ≈ -4.0 * 50.0 * 0.1
    @test usd_interest > 0.0 && eur_interest > 0.0
    @test attribution.interest ≈ usd_interest + 1.5 * eur_interest
    @test attribution.other == 0.0
    @test period_attribution(acc) == PeriodAttribution()

    # Cash amounts convert at the rates current when read.
    apply_funding!(acc, perp, later; funding_rate=0.001)
    funding_eur = 2.0 * get_position(acc, perp).mark_price * 0.001
    process_step!(acc, later; fx_updates=[FXUpdate(cash_asset(acc, :EUR), cash_asset(acc, :USD), 2.0)],
        accrue_interest=false, accrue_borrow_fees=false)
    @test period_attribution(acc).funding ≈ funding_eur * 2.0
end

@testitem "variation margin is not attributed" begin
    using Test, Fastback, Dates

    acc = Account(; base_currency=CashSpec(:USD), funding=AccountFunding.Margined, broker=NoOpBroker())
    deposit!(acc, :USD, 10_000.0)
    perp = register_instrument!(acc, perpetual_instrument(:BTCUSD, :BTC, :USD;
        margin_requirement=MarginRequirement.PercentNotional,
        margin_init_long=0.1, margin_init_short=0.1, margin_maint_long=0.05, margin_maint_short=0.05))
    dt = DateTime(2030, 1, 1)
    fill_order!(acc, create_order!(acc, perp, dt, 100.0, 1.0); dt=dt, fill_price=100.0, bid=100.0, ask=100.0, last=100.0)
    update_marks!(acc, perp, dt + Day(1), 120.0, 120.0, 120.0)

    @test any(cf -> cf.kind == CashflowKind.VariationMargin, acc.cashflows)
    @test period_attribution(acc) == PeriodAttribution(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 100.0, 1)
end
