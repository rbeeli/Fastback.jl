using Dates
using TestItemRunner

@testsnippet CheckpointSetup begin
    using Test, Fastback, Dates, Serialization, Tables

    day(d) = DateTime(2026, 1, d)
    inst(acc, i) = acc.positions[i].inst

    financing_broker() = FlatFeeBroker(
        ;
        fixed=1.0,
        pct=0.0005,
        borrow_by_cash=Dict(:USD => 0.08, :EUR => 0.06),
        lend_by_cash=Dict(:USD => 0.03, :EUR => 0.02),
    )

    function scenario_account(; track_trades::Bool=true, track_cashflows::Bool=true)
        acc = Account(
            ;
            base_currency=CashSpec(:USD),
            funding=AccountFunding.Margined,
            broker=financing_broker(),
            track_trades=track_trades,
            track_cashflows=track_cashflows,
        )
        register_cash_asset!(acc, CashSpec(:EUR))
        update_rate!(acc, :EUR, :USD, 1.1)
        deposit!(acc, :USD, 200_000.0)
        deposit!(acc, :EUR, 2_000.0)
        register_instrument!(acc, spot_instrument(:ABC, :ABC, :USD;
            margin_init_long=0.5, margin_init_short=0.5, margin_maint_long=0.25, margin_maint_short=0.25))
        register_instrument!(acc, spot_instrument(:XYZ, :XYZ, :USD;
            margin_init_long=0.5, margin_init_short=0.5, margin_maint_long=0.25, margin_maint_short=0.25,
            short_borrow_rate=0.05))
        register_instrument!(acc, perpetual_instrument(:BTCEUR, :BTC, :EUR;
            margin_requirement=MarginRequirement.PercentNotional,
            margin_init_long=0.1, margin_init_short=0.1, margin_maint_long=0.05, margin_maint_short=0.05))
        register_instrument!(acc, future_instrument(:ESF6, :ES, :USD;
            expiry=day(20),
            margin_requirement=MarginRequirement.PercentNotional,
            margin_init_long=0.1, margin_init_short=0.1, margin_maint_long=0.05, margin_maint_short=0.05,
            multiplier=50.0))
        acc
    end

    function fill!(acc, i, dt, qty, price, bid, ask, last)
        order = create_order!(acc, inst(acc, i), dt, price, qty)
        fill_order!(acc, order; dt=dt, fill_price=price, bid=bid, ask=ask, last=last)
        nothing
    end

    function mark_all!(acc, dt, prices, eurusd, funding_rate; future::Bool=true)
        marks = MarkUpdate[]
        for (i, price) in enumerate(prices)
            (i == 4 && !future) && continue
            half_spread = price * 0.001
            push!(marks, MarkUpdate(i, price - half_spread, price + half_spread, price))
        end
        fx = [FXUpdate(cash_asset(acc, :EUR), cash_asset(acc, :USD), eurusd)]
        funding = funding_rate === nothing ? nothing : [FundingUpdate(3, funding_rate)]
        process_step!(acc, dt; marks=marks, fx_updates=fx, funding=funding)
        nothing
    end

    function split_with_dividend!(acc)
        advance_time!(acc, day(3))
        apply_spot_corporate_action!(acc, inst(acc, 1), day(3); split_factor=2.0, cash_dividend_per_unit=0.25)
    end

    const SCENARIO = Function[
        acc -> mark_all!(acc, day(1), [100.0, 40.0, 30_000.0, 5_000.0], 1.1, nothing),
        acc -> fill!(acc, 1, day(1), 100.0, 100.2, 99.9, 100.1, 100.0),
        acc -> fill!(acc, 2, day(1), -50.0, 39.9, 39.96, 40.04, 40.0),
        acc -> fill!(acc, 3, day(1), 0.5, 30_010.0, 29_970.0, 30_030.0, 30_000.0),
        acc -> fill!(acc, 4, day(1), -3.0, 4_999.0, 4_995.0, 5_005.0, 5_000.0),
        acc -> mark_all!(acc, day(2), [102.0, 41.0, 30_500.0, 4_980.0], 1.12, 0.0001),
        split_with_dividend!,
        acc -> mark_all!(acc, day(3), [50.5, 41.5, 30_200.0, 4_990.0], 1.12, -0.0002),
        acc -> fill!(acc, 1, day(4), -60.0, 50.4, 50.45, 50.55, 50.5),
        acc -> mark_all!(acc, day(10), [51.0, 42.0, 31_000.0, 5_010.0], 1.09, 0.0003),
        acc -> fill!(acc, 2, day(11), 50.0, 42.1, 41.96, 42.04, 42.0),
        acc -> mark_all!(acc, day(19), [52.0, 43.0, 31_500.0, 5_020.0], 1.1, nothing),
        acc -> process_step!(acc, day(21)),
        acc -> mark_all!(acc, day(25), [53.0, 43.5, 32_000.0, 5_020.0], 1.11, 0.0001; future=false),
        acc -> fill!(acc, 3, day(25), -0.5, 31_990.0, 31_968.0, 32_032.0, 32_000.0),
        acc -> fill!(acc, 1, day(25), 20.0, 53.1, 52.95, 53.05, 53.0),
        acc -> advance_time!(acc, day(31)),
    ]

    function round_trip(acc, broker)
        io = IOBuffer()
        serialize(io, checkpoint(acc))
        seekstart(io)
        Account(deserialize(io)::AccountCheckpoint{DateTime}, broker)
    end

    trade_record(t::Trade) = (t.order.inst.index, Fastback._trade_checkpoint(t))

    function with(record; changes...)
        T = typeof(record)
        T((haskey(changes, name) ? changes[name] : getfield(record, name) for name in fieldnames(T))...)
    end
end

@testitem "restored accounts continue exactly like the uninterrupted account" setup=[CheckpointSetup] begin
    for (track_trades, track_cashflows) in ((true, true), (false, false))
        acc = scenario_account(; track_trades=track_trades, track_cashflows=track_cashflows)
        restored = round_trip(acc, financing_broker())
        restored_trades = Trade{DateTime}[]
        restored_cashflows = Cashflow{DateTime}[]

        for step! in SCENARIO
            step!(acc)
            step!(restored)
            append!(restored_trades, restored.trades)
            append!(restored_cashflows, restored.cashflows)

            @test checkpoint(restored) == checkpoint(acc)
            @test period_attribution(restored) == period_attribution(acc)
            @test equity_base_ccy(restored) == equity_base_ccy(acc)
            @test init_margin_used_base_ccy(restored) == init_margin_used_base_ccy(acc)
            @test maint_margin_used_base_ccy(restored) == maint_margin_used_base_ccy(acc)
            @test Fastback.check_invariants(restored)
            restored = round_trip(restored, financing_broker())
        end

        @test map(trade_record, restored_trades) == map(trade_record, acc.trades)
        @test restored_cashflows == acc.cashflows
        @test restored.trade_count == acc.trade_count
        @test isequal(Tables.columntable(positions_table(restored)), Tables.columntable(positions_table(acc)))
        if track_trades
            @test any(t -> t.reason == TradeReason.Expiry, acc.trades)
            kinds = Set(cf.kind for cf in acc.cashflows)
            for kind in (CashflowKind.Funding, CashflowKind.CashDividend, CashflowKind.BorrowFee,
                CashflowKind.LendInterest, CashflowKind.VariationMargin)
                @test kind in kinds
            end
        end
        attribution = period_attribution(acc)
        @test attribution.trades == acc.trade_count
        @test attribution.funding != 0.0
        @test attribution.interest != 0.0
        @test attribution.borrow_fees < 0.0
        @test attribution.dividends > 0.0
    end
end

@testitem "checkpoints restore pending split factors and option margin groups" setup=[CheckpointSetup] begin
    function option_account()
        acc = Account(; base_currency=CashSpec(:USD), funding=AccountFunding.Margined,
            broker=FlatFeeBroker(; fixed=0.65))
        deposit!(acc, :USD, 100_000.0)
        for (strike, right) in ((95.0, OptionRight.Put), (100.0, OptionRight.Put), (105.0, OptionRight.Call), (110.0, OptionRight.Call))
            register_instrument!(acc, option_instrument(Symbol("U_", right, "_", Int(strike)), :U, :USD;
                strike=strike, expiry=day(15), right=right))
        end
        register_instrument!(acc, spot_instrument(:U, :U, :USD))
        acc
    end

    function open_condor!(acc)
        prices = [1.0, 2.5, 2.4, 0.9]
        orders = [create_order!(acc, inst(acc, i), day(1), prices[i], q)
            for (i, q) in enumerate((1.0, -1.0, -1.0, 1.0))]
        fill_option_strategy!(acc, orders; dt=day(1), fill_prices=prices,
            bids=prices .- 0.05, asks=prices .+ 0.05, lasts=prices, underlying_price=100.0)
    end

    option_steps = Function[
        open_condor!,
        acc -> fill!(acc, 5, day(1), 10.0, 100.0, 99.95, 100.05, 100.0),
        acc -> process_step!(acc, day(2);
            marks=[MarkUpdate(i, p - 0.05, p + 0.05, p) for (i, p) in enumerate((0.8, 2.2, 2.9, 1.2, 101.0))],
            option_underlyings=[OptionUnderlyingUpdate(:U, :USD, 101.0)]),
        acc -> apply_spot_corporate_action!(acc, inst(acc, 5), day(3); split_factor=4.0),
        acc -> fill!(acc, 3, day(4), 1.0, 3.0, 2.9, 3.1, 3.0),
        acc -> process_step!(acc, day(5); option_underlyings=[OptionUnderlyingUpdate(:U, :USD, 98.0)]),
        acc -> process_step!(acc, day(16); option_underlyings=[OptionUnderlyingUpdate(:U, :USD, 97.0)]),
    ]

    let acc = option_account()
        restored = round_trip(acc, FlatFeeBroker(; fixed=0.65))
        restored_trades = Trade{DateTime}[]
        for (n, step!) in enumerate(option_steps)
            step!(acc)
            step!(restored)
            append!(restored_trades, restored.trades)
            @test checkpoint(restored) == checkpoint(acc)
            @test period_attribution(restored) == period_attribution(acc)
            @test Fastback.check_invariants(restored)
            if n == 4
                cp = checkpoint(restored)
                @test cp.positions[5].pending_split_factor == 4.0
                @test !isempty(cp.option_groups[1].active_positions)
            end
            restored = round_trip(restored, FlatFeeBroker(; fixed=0.65))
        end
        @test map(trade_record, restored_trades) == map(trade_record, acc.trades)
        @test count(t -> t.reason == TradeReason.Expiry, acc.trades) == 3
        @test all(iszero, acc.option_init_by_cash)
    end

    # A fill after the split carries the pending factor of the restored position.
    acc2 = option_account()
    for step! in option_steps[1:4]
        step!(acc2)
    end
    restored2 = round_trip(acc2, FlatFeeBroker(; fixed=0.65))
    fill!(acc2, 5, day(4), -8.0, 25.2, 25.15, 25.25, 25.2)
    fill!(restored2, 5, day(4), -8.0, 25.2, 25.15, 25.25, 25.2)
    @test only(restored2.trades).preceding_split_factor == 4.0
    @test trade_record(only(restored2.trades)) == trade_record(last(acc2.trades))
end

@testitem "restored account has empty history and keeps sequences" setup=[CheckpointSetup] begin
    acc = scenario_account()
    for step! in SCENARIO[1:6]
        step!(acc)
    end
    restored = Account(checkpoint(acc), financing_broker())

    @test isempty(restored.trades)
    @test isempty(restored.cashflows)
    @test restored.order_sequence == acc.order_sequence
    @test restored.trade_sequence == acc.trade_sequence
    @test restored.trade_count == acc.trade_count
    @test restored.cashflow_sequence == acc.cashflow_sequence
    @test restored.last_event_dt == acc.last_event_dt
    @test restored.last_interest_dt == acc.last_interest_dt
    @test checkpoint(acc).version == ACCOUNT_CHECKPOINT_VERSION
    @test get_position(restored, inst(restored, 1)).last_trade.tid == get_position(acc, inst(acc, 1)).last_trade.tid
    @test get_position(restored, inst(restored, 1)).last_order.oid == get_position(acc, inst(acc, 1)).last_order.oid

    fill!(restored, 1, day(2), 1.0, 102.0, 101.9, 102.1, 102.0)
    @test only(restored.trades).tid == acc.trade_sequence + 1
    @test only(restored.trades).order.oid == acc.order_sequence + 1

    acc.poisoned = true
    @test_throws AccountPoisonedError checkpoint(acc)
end

@testitem "unsupported checkpoint version is rejected" setup=[CheckpointSetup] begin
    acc = scenario_account()
    cp = with(checkpoint(acc); version=2)
    err = try
        Account(cp, financing_broker())
        nothing
    catch e
        e
    end
    @test err isa ArgumentError
    @test occursin("version 2", err.msg)
end

@testitem "inconsistent checkpoints are rejected" setup=[CheckpointSetup] begin
    acc = scenario_account()
    for step! in SCENARIO[1:5]
        step!(acc)
    end
    cp = checkpoint(acc)

    rates = deepcopy(cp.exchange_rates)
    rates[2][1] = NaN
    future_mark = copy(cp.positions)
    future_mark[1] = with(future_mark[1]; mark_time=day(30))
    duplicate_cash = copy(cp.cash)
    duplicate_cash[2] = with(duplicate_cash[2]; symbol=:USD)
    nonfinite_cash = copy(cp.cash)
    nonfinite_cash[2] = with(nonfinite_cash[2]; balance=NaN)
    short_attribution = with(cp.attribution; commissions=[0.0])
    bad_spec = copy(cp.instruments)
    bad_spec[3] = cp.instruments[4]

    for (problem, invalid) in (
        ("positions for", with(cp; positions=cp.positions[1:end-1])),
        ("not finite", with(cp; cash=nonfinite_cash)),
        ("exchange rate", with(cp; exchange_rates=rates)),
        ("beyond the stored sequences", with(cp; trade_sequence=0)),
        ("later than the account time", with(cp; positions=future_mark)),
        ("cash asset 'USD'", with(cp; cash=duplicate_cash)),
        ("period attribution", with(cp; attribution=short_attribution)),
        ("open positions", with(cp; open_positions=cp.open_positions[1:end-1])),
        ("registered twice", with(cp; instruments=bad_spec)),
        ("no base currency", with(cp; cash=Fastback.CashCheckpoint[])),
    )
        err = try
            Account(invalid, financing_broker())
            nothing
        catch e
            e
        end
        @test err isa ArgumentError
        @test err !== nothing && occursin(problem, sprint(showerror, err))
    end
end

@testitem "broker instrument validation rejects registrations and restores" setup=[CheckpointSetup] begin
    struct SpotOnlyBroker <: AbstractBroker end
    Fastback.broker_commission(::SpotOnlyBroker, ::Instrument, ::Dates.AbstractTime, ::Quantity, ::Price;
        is_maker::Bool=false) = CommissionQuote()
    Fastback.broker_interest_rates(::SpotOnlyBroker, ::Cash, ::Dates.AbstractTime, ::Price) = (0.0, 0.0)
    Fastback.broker_short_proceeds_rates(::SpotOnlyBroker, ::Cash, ::Dates.AbstractTime) = (1.0, 0.0)
    function Fastback.broker_validate_instrument(::SpotOnlyBroker, spec::InstrumentSpec)
        spec.contract_kind == ContractKind.Spot ||
            throw(ArgumentError("SpotOnlyBroker cannot price $(spec.symbol)."))
        nothing
    end

    acc = Account(; base_currency=CashSpec(:USD), broker=SpotOnlyBroker())
    register_instrument!(acc, spot_instrument(:ABC, :ABC, :USD))
    option = option_instrument(:ABC_C100, :ABC, :USD; strike=100.0, expiry=day(15), right=OptionRight.Call)
    err = try
        register_instrument!(acc, option)
        nothing
    catch e
        e
    end
    @test err isa ArgumentError
    @test occursin("ABC_C100", err.msg)
    @test length(acc.positions) == 1
    @test isempty(acc.option_groups)
    @test isempty(acc.option_position_indices)
    @test length(acc._event_state.open_slots) == 1
    @test Fastback.check_invariants(acc)

    # The default hook accepts every instrument.
    @test broker_validate_instrument(NoOpBroker(), option) === nothing

    scenario = scenario_account()
    err = try
        Account(checkpoint(scenario), SpotOnlyBroker())
        nothing
    catch e
        e
    end
    @test err isa ArgumentError
    @test err.msg == "SpotOnlyBroker cannot price BTCEUR."
end
