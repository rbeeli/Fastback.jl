"""
Version of the `AccountCheckpoint` layout written by `checkpoint`.
"""
const ACCOUNT_CHECKPOINT_VERSION = 1

"""
Registered cash asset of an `AccountCheckpoint` with its ledger values, in registration order.
"""
struct CashCheckpoint
    symbol::Symbol
    digits::Int
    balance::Price
    equity::Price
    init_margin_used::Price
    maint_margin_used::Price
    option_init_margin_used::Price
    option_maint_margin_used::Price
end

"""
Order of a position's last trade in an `AccountCheckpoint`; its instrument is the position's.
"""
struct OrderCheckpoint{TTime<:Dates.AbstractTime}
    oid::Int
    date::TTime
    price::Price
    quantity::Quantity
    take_profit::Price
    stop_loss::Price
end

"""
Last trade of a position in an `AccountCheckpoint`, with the fields of `Trade`.
"""
struct TradeCheckpoint{TTime<:Dates.AbstractTime}
    order::OrderCheckpoint{TTime}
    tid::Int
    date::TTime
    fill_price::Price
    fill_qty::Quantity
    remaining_qty::Quantity
    notional_base::Price
    reference_price::Price
    spread_cost_base::Price
    fill_pnl_settle::Price
    realized_qty::Quantity
    commission_quote::Price
    realized_commission_quote::Price
    commission_settle::Price
    cash_delta_settle::Price
    pos_qty::Quantity
    pos_price::Price
    preceding_split_factor::Float64
    reason::TradeReason.T
end

"""
Position state of one instrument in an `AccountCheckpoint`, with the fields of `Position`.
Unset prices are `NaN` and unset times `TTime(0)`, as on the position.
"""
struct PositionCheckpoint{TTime<:Dates.AbstractTime}
    avg_entry_price::Price
    avg_entry_price_settle::Price
    avg_settle_price::Price
    quantity::Quantity
    entry_commission_quote_carry::Price
    variation_margin_pnl_settle_carry::Price
    pending_split_factor::Float64
    pnl_quote::Price
    pnl_settle::Price
    value_quote::Price
    value_settle::Price
    init_margin_settle::Price
    maint_margin_settle::Price
    mark_price::Price
    last_bid::Price
    last_ask::Price
    last_price::Price
    mark_time::TTime
    borrow_fee_dt::TTime
    last_trade::Union{Nothing,TradeCheckpoint{TTime}}
end

"""
Option margin group of an `AccountCheckpoint`: its open positions in activation order and its
cached margin totals and underlying mark. Groups follow instrument registration order.
"""
struct OptionGroupCheckpoint
    active_positions::Vector{Int}
    init_total::Price
    maint_total::Price
    underlying_price::Price
    dirty::Bool
end

"""
Stored option underlying mark of an `AccountCheckpoint`.
"""
struct OptionUnderlyingCheckpoint
    underlying_symbol::Symbol
    quote_symbol::Symbol
    price::Price
end

"""
Running period attribution of an `AccountCheckpoint`: cash-currency amounts per cash asset in
registration order, and fill-time base-currency amounts.
"""
struct AttributionCheckpoint
    commissions::Vector{Price}
    dividends::Vector{Price}
    funding::Vector{Price}
    interest::Vector{Price}
    borrow_fees::Vector{Price}
    other::Vector{Price}
    spread_costs_base::Price
    turnover_base::Price
    trades::Int
end

"""
    AccountCheckpoint{TTime}

Complete restorable state of an `Account`, excluding its broker and its retained history.

A checkpoint holds the funding and margin policies, history switches, registered cash assets and
their ledgers, the exchange-rate matrix (`NaN` where no rate is set), instrument specifications,
positions (including pending split factors, borrow-fee clocks and each position's last trade),
open-position and option margin
group order, option underlying marks, order, trade and cashflow sequences, the applied trade
count, account and interest times, and the running period attribution. An account restored with
`Account(checkpoint, broker)` and the same broker produces the same valuations, fills, cashflows,
financing accruals, funding, corporate actions and margin results as the account it was taken
from.

Retained trades and cashflows are not part of a checkpoint; a restored account starts with empty
history. Every field is a primitive, a `Symbol`, a time value, an enum, a vector, or a plain
struct of these, so callers can serialize a checkpoint with any format that preserves `Float64`
values (including `NaN`). Checkpoints compare field by field with `isequal`, so two checkpoints of
identical accounts are `==` even where unset prices are `NaN`.
"""
struct AccountCheckpoint{TTime<:Dates.AbstractTime}
    version::Int
    funding::AccountFunding.T
    margin_aggregation::MarginAggregation.T
    track_trades::Bool
    track_cashflows::Bool
    cash::Vector{CashCheckpoint}
    exchange_rates::Vector{Vector{Float64}}
    instruments::Vector{InstrumentSpec{TTime}}
    positions::Vector{PositionCheckpoint{TTime}}
    open_positions::Vector{Int}
    option_groups::Vector{OptionGroupCheckpoint}
    option_underlying_prices::Vector{OptionUnderlyingCheckpoint}
    order_sequence::Int
    trade_sequence::Int
    trade_count::Int
    cashflow_sequence::Int
    last_event_dt::TTime
    last_interest_dt::TTime
    attribution::AttributionCheckpoint
end

const _CheckpointRecord = Union{
    CashCheckpoint,
    OrderCheckpoint,
    TradeCheckpoint,
    PositionCheckpoint,
    OptionGroupCheckpoint,
    OptionUnderlyingCheckpoint,
    AttributionCheckpoint,
    AccountCheckpoint,
}

function _checkpoint_fields_equal(a, b)::Bool
    typeof(a) == typeof(b) || return false
    all(name -> isequal(getfield(a, name), getfield(b, name)), fieldnames(typeof(a)))
end

Base.:(==)(a::_CheckpointRecord, b::_CheckpointRecord) = _checkpoint_fields_equal(a, b)
Base.isequal(a::_CheckpointRecord, b::_CheckpointRecord) = _checkpoint_fields_equal(a, b)

function Base.hash(record::_CheckpointRecord, h::UInt)
    h = hash(typeof(record), h)
    for name in fieldnames(typeof(record))
        h = hash(getfield(record, name), h)
    end
    h
end

@inline _order_checkpoint(order::Order{TTime}) where {TTime<:Dates.AbstractTime} = OrderCheckpoint{TTime}(
    order.oid,
    order.date,
    order.price,
    order.quantity,
    order.take_profit,
    order.stop_loss,
)

function _trade_checkpoint(trade::Trade{TTime})::TradeCheckpoint{TTime} where {TTime<:Dates.AbstractTime}
    TradeCheckpoint{TTime}(
        _order_checkpoint(trade.order),
        trade.tid,
        trade.date,
        trade.fill_price,
        trade.fill_qty,
        trade.remaining_qty,
        trade.notional_base,
        trade.reference_price,
        trade.spread_cost_base,
        trade.fill_pnl_settle,
        trade.realized_qty,
        trade.commission_quote,
        trade.realized_commission_quote,
        trade.commission_settle,
        trade.cash_delta_settle,
        trade.pos_qty,
        trade.pos_price,
        trade.preceding_split_factor,
        trade.reason,
    )
end

function _position_checkpoint(pos::Position{TTime})::PositionCheckpoint{TTime} where {TTime<:Dates.AbstractTime}
    PositionCheckpoint{TTime}(
        pos.avg_entry_price,
        pos.avg_entry_price_settle,
        pos.avg_settle_price,
        pos.quantity,
        pos.entry_commission_quote_carry,
        pos.variation_margin_pnl_settle_carry,
        pos.pending_split_factor,
        pos.pnl_quote,
        pos.pnl_settle,
        pos.value_quote,
        pos.value_settle,
        pos.init_margin_settle,
        pos.maint_margin_settle,
        pos.mark_price,
        pos.last_bid,
        pos.last_ask,
        pos.last_price,
        pos.mark_time,
        pos.borrow_fee_dt,
        pos.last_trade === nothing ? nothing : _trade_checkpoint(pos.last_trade),
    )
end

"""
    checkpoint(acc) -> AccountCheckpoint

Capture the account state needed to continue it later with `Account(checkpoint, broker)`.
The account is not changed. Retained trade and cashflow history is not captured.

Throws `AccountPoisonedError` for a poisoned account and an `ArgumentError` when the account holds
a non-finite ledger or position value.
"""
function checkpoint(acc::Account{TTime})::AccountCheckpoint{TTime} where {TTime<:Dates.AbstractTime}
    acc.poisoned && throw(AccountPoisonedError())
    ledger = acc.ledger
    cash = CashCheckpoint[
        CashCheckpoint(
            c.symbol,
            c.digits,
            ledger.balances[i],
            ledger.equities[i],
            ledger.init_margin_used[i],
            ledger.maint_margin_used[i],
            acc.option_init_by_cash[i],
            acc.option_maint_by_cash[i],
        )
        for (i, c) in enumerate(ledger.cash)
    ]
    option_groups = OptionGroupCheckpoint[
        OptionGroupCheckpoint(
            copy(group.active_positions),
            group.init_total,
            group.maint_total,
            group.underlying_price,
            group.dirty,
        )
        for group in acc.option_groups
    ]
    option_underlying_prices = sort!(
        OptionUnderlyingCheckpoint[
            OptionUnderlyingCheckpoint(key[1], key[2], price)
            for (key, price) in acc.option_underlying_prices
        ];
        by=record -> (String(record.underlying_symbol), String(record.quote_symbol)),
    )
    attribution = acc.attribution
    result = AccountCheckpoint{TTime}(
        ACCOUNT_CHECKPOINT_VERSION,
        acc.funding,
        acc.margin_aggregation,
        acc.track_trades,
        acc.track_cashflows,
        cash,
        [copy(row) for row in acc.exchange_rates.rates],
        InstrumentSpec{TTime}[pos.inst.spec for pos in acc.positions],
        PositionCheckpoint{TTime}[_position_checkpoint(pos) for pos in acc.positions],
        copy(acc._event_state.open_positions),
        option_groups,
        option_underlying_prices,
        acc.order_sequence,
        acc.trade_sequence,
        acc.trade_count,
        acc.cashflow_sequence,
        acc.last_event_dt,
        acc.last_interest_dt,
        AttributionCheckpoint(
            copy(attribution.commissions),
            copy(attribution.dividends),
            copy(attribution.funding),
            copy(attribution.interest),
            copy(attribution.borrow_fees),
            copy(attribution.other),
            attribution.spread_costs_base,
            attribution.turnover_base,
            attribution.trades,
        ),
    )
    _validate_checkpoint_cash(result)
    _validate_checkpoint_positions(result)
    result
end

"""
    Account(checkpoint::AccountCheckpoint, broker; trade_sink=nothing, date_format, datetime_format)

Rebuild an account from a checkpoint with the supplied broker.

Brokers are configuration rather than state, so the caller supplies the broker the account
continues with, along with its optional trade sink and display formats. Cash assets are registered
in checkpoint order, then instruments through `register_instrument!`, so the broker validates each
instrument (`broker_validate_instrument`) and position indices and option margin groups are
rebuilt. The stored ledgers, rates, positions, sequences, times, and period attribution then
replace the fresh state. The restored account has empty trade and cashflow history, and its
`Instrument` handles are new: look them up from `acc.positions`.

Throws an `ArgumentError` for an unsupported checkpoint version or an inconsistent checkpoint,
such as duplicate or unknown currencies or instruments, a malformed exchange-rate matrix, positions
that do not match the instruments, sequences behind recorded identifiers, times later than the
account time, or non-finite values. Rethrows the broker's error when it rejects an instrument.
"""
function Account(
    checkpoint::AccountCheckpoint{TTime},
    broker::TBroker
    ;
    trade_sink=nothing,
    date_format=dateformat"yyyy-mm-dd",
    datetime_format=dateformat"yyyy-mm-dd HH:MM:SS",
) where {TTime<:Dates.AbstractTime,TBroker<:AbstractBroker}
    checkpoint.version == ACCOUNT_CHECKPOINT_VERSION || throw(ArgumentError(
        "Account checkpoint version $(checkpoint.version) is not supported; expected $(ACCOUNT_CHECKPOINT_VERSION)."
    ))
    _validate_checkpoint_cash(checkpoint)
    _validate_checkpoint_positions(checkpoint)
    _validate_checkpoint_times(checkpoint)
    _validate_checkpoint_attribution(checkpoint)

    base = first(checkpoint.cash)
    acc = _checkpoint_context("base currency '$(base.symbol)'") do
        Account(
            ;
            base_currency=CashSpec(base.symbol; digits=base.digits),
            time_type=TTime,
            funding=checkpoint.funding,
            margin_aggregation=checkpoint.margin_aggregation,
            broker=broker,
            track_trades=checkpoint.track_trades,
            trade_sink=trade_sink,
            track_cashflows=checkpoint.track_cashflows,
            date_format=date_format,
            datetime_format=datetime_format,
            order_sequence=checkpoint.order_sequence,
            trade_sequence=checkpoint.trade_sequence,
        )
    end
    for record in Iterators.drop(checkpoint.cash, 1)
        _checkpoint_context("cash asset '$(record.symbol)'") do
            register_cash_asset!(acc, CashSpec(record.symbol; digits=record.digits))
        end
    end
    _restore_exchange_rates!(acc, checkpoint.exchange_rates)

    symbols = Set{Symbol}()
    for spec in checkpoint.instruments
        _checkpoint_context("instrument '$(spec.symbol)'") do
            spec.symbol in symbols && throw(ArgumentError("Instrument $(spec.symbol) is registered twice."))
            push!(symbols, spec.symbol)
            validate_instrument_spec(spec)
            for currency in (spec.quote_symbol, spec.settle_symbol, spec.margin_symbol)
                has_cash_asset(acc.ledger, currency) ||
                    throw(ArgumentError("Cash asset '$(currency)' is not registered."))
            end
        end
        register_instrument!(acc, spec)
    end

    ledger = acc.ledger
    @inbounds for (i, record) in enumerate(checkpoint.cash)
        ledger.balances[i] = record.balance
        ledger.equities[i] = record.equity
        ledger.init_margin_used[i] = record.init_margin_used
        ledger.maint_margin_used[i] = record.maint_margin_used
        acc.option_init_by_cash[i] = record.option_init_margin_used
        acc.option_maint_by_cash[i] = record.option_maint_margin_used
    end
    @inbounds for (pos, record) in zip(acc.positions, checkpoint.positions)
        _restore_position!(pos, record)
    end
    _restore_position_indices!(acc, checkpoint)

    for record in checkpoint.option_underlying_prices
        key = (record.underlying_symbol, record.quote_symbol)
        haskey(acc.option_underlying_prices, key) && throw(ArgumentError(
            "Account checkpoint stores option underlying $(record.underlying_symbol)/$(record.quote_symbol) twice."
        ))
        acc.option_underlying_prices[key] = record.price
    end

    acc.trade_count = checkpoint.trade_count
    acc.cashflow_sequence = checkpoint.cashflow_sequence
    acc.last_event_dt = checkpoint.last_event_dt
    acc.last_interest_dt = checkpoint.last_interest_dt
    stored = checkpoint.attribution
    attribution = acc.attribution
    for (dest, src) in zip(_attribution_cash_vectors(attribution), (
        stored.commissions,
        stored.dividends,
        stored.funding,
        stored.interest,
        stored.borrow_fees,
        stored.other,
    ))
        copyto!(dest, src)
    end
    attribution.spread_costs_base = stored.spread_costs_base
    attribution.turnover_base = stored.turnover_base
    attribution.trades = stored.trades
    acc
end

function _checkpoint_context(f, subject::AbstractString)
    try
        f()
    catch err
        err isa ArgumentError || rethrow()
        throw(ArgumentError("Account checkpoint $(subject) is invalid: $(err.msg)"))
    end
end

function _restore_exchange_rates!(acc::Account, rates::Vector{Vector{Float64}})
    symbols = [cash.symbol for cash in acc.ledger.cash]
    n = length(symbols)
    length(rates) == n && all(row -> length(row) == n, rates) ||
        throw(ArgumentError("Account checkpoint exchange-rate matrix must be $(n) by $(n)."))
    @inbounds for from in 1:n, to in 1:n
        rate = rates[from][to]
        valid = if from == to
            rate === 1.0
        else
            (isnan(rate) || (isfinite(rate) && rate > 0.0)) && isnan(rate) == isnan(rates[to][from])
        end
        valid || throw(ArgumentError(
            "Account checkpoint exchange rate from '$(symbols[from])' to '$(symbols[to])' is invalid: $(rate)."
        ))
    end
    @inbounds for from in 1:n
        copyto!(acc.exchange_rates.rates[from], rates[from])
    end
    nothing
end

function _restore_position!(pos::Position{TTime}, record::PositionCheckpoint{TTime}) where {TTime<:Dates.AbstractTime}
    pos.avg_entry_price = record.avg_entry_price
    pos.avg_entry_price_settle = record.avg_entry_price_settle
    pos.avg_settle_price = record.avg_settle_price
    pos.quantity = record.quantity
    pos.entry_commission_quote_carry = record.entry_commission_quote_carry
    pos.variation_margin_pnl_settle_carry = record.variation_margin_pnl_settle_carry
    pos.pending_split_factor = record.pending_split_factor
    pos.pnl_quote = record.pnl_quote
    pos.pnl_settle = record.pnl_settle
    pos.value_quote = record.value_quote
    pos.value_settle = record.value_settle
    pos.init_margin_settle = record.init_margin_settle
    pos.maint_margin_settle = record.maint_margin_settle
    pos.mark_price = record.mark_price
    pos.last_bid = record.last_bid
    pos.last_ask = record.last_ask
    pos.last_price = record.last_price
    pos.mark_time = record.mark_time
    pos.borrow_fee_dt = record.borrow_fee_dt
    stored = record.last_trade
    if stored !== nothing
        o = stored.order
        order = Order(o.oid, pos.inst, o.date, o.price, o.quantity; take_profit=o.take_profit, stop_loss=o.stop_loss)
        pos.last_order = order
        pos.last_trade = Trade(
            order,
            stored.tid,
            stored.date,
            stored.fill_price,
            stored.fill_qty,
            stored.remaining_qty,
            stored.notional_base,
            stored.reference_price,
            stored.spread_cost_base,
            stored.fill_pnl_settle,
            stored.realized_qty,
            stored.commission_quote,
            stored.realized_commission_quote,
            stored.commission_settle,
            stored.cash_delta_settle,
            stored.pos_qty,
            stored.pos_price,
            stored.preceding_split_factor,
            stored.reason,
        )
    end
    nothing
end

# Rebuild open-position, short, borrow-fee, expiry and FX indices in the stored open order, then the
# option margin groups in their stored activation order and with their cached totals.
function _restore_position_indices!(acc::Account, checkpoint::AccountCheckpoint)
    @inbounds for idx in checkpoint.open_positions
        _update_position_events!(acc, acc.positions[idx], 0.0)
    end
    acc._event_state.short_proceeds_dirty = true

    length(checkpoint.option_groups) == length(acc.option_groups) || throw(ArgumentError(
        "Account checkpoint has $(length(checkpoint.option_groups)) option margin groups; its instruments form $(length(acc.option_groups))."
    ))
    @inbounds for (group_id, record) in enumerate(checkpoint.option_groups)
        group = acc.option_groups[group_id]
        expected = sort!([idx for idx in group.positions if acc.positions[idx].quantity != 0.0])
        sort(record.active_positions) == expected || throw(ArgumentError(
            "Account checkpoint option margin group $(group_id) does not list its open positions."
        ))
        for value in (record.init_total, record.maint_total)
            isfinite(value) || throw(ArgumentError(
                "Account checkpoint option margin group $(group_id) has a non-finite margin total."
            ))
        end
        isinf(record.underlying_price) && throw(ArgumentError(
            "Account checkpoint option margin group $(group_id) has a non-finite underlying price."
        ))
        for idx in record.active_positions
            _set_option_position_active!(acc, idx, true)
        end
        group.init_total = record.init_total
        group.maint_total = record.maint_total
        group.underlying_price = record.underlying_price
        record.dirty && mark_option_group_dirty!(acc, group_id)
    end
    nothing
end

function _validate_checkpoint_cash(checkpoint::AccountCheckpoint)
    isempty(checkpoint.cash) && throw(ArgumentError("Account checkpoint has no base currency."))
    for record in checkpoint.cash
        record.digits >= 0 || throw(ArgumentError(
            "Account checkpoint cash asset '$(record.symbol)' has negative digits $(record.digits)."
        ))
        for (field, value) in (
            ("balance", record.balance),
            ("equity", record.equity),
            ("initial margin", record.init_margin_used),
            ("maintenance margin", record.maint_margin_used),
            ("option initial margin", record.option_init_margin_used),
            ("option maintenance margin", record.option_maint_margin_used),
        )
            isfinite(value) || throw(ArgumentError(
                "Account checkpoint $(record.symbol) $(field) is not finite: $(value)."
            ))
        end
    end
    nothing
end

function _validate_checkpoint_positions(checkpoint::AccountCheckpoint{TTime}) where {TTime<:Dates.AbstractTime}
    positions = checkpoint.positions
    instruments = checkpoint.instruments
    length(positions) == length(instruments) || throw(ArgumentError(
        "Account checkpoint has $(length(positions)) positions for $(length(instruments)) instruments."
    ))
    for (record, spec) in zip(positions, instruments)
        symbol = spec.symbol
        for (field, value) in (
            ("average entry price", record.avg_entry_price),
            ("settlement entry price", record.avg_entry_price_settle),
            ("settlement price", record.avg_settle_price),
            ("quantity", record.quantity),
            ("entry commission carry", record.entry_commission_quote_carry),
            ("variation margin carry", record.variation_margin_pnl_settle_carry),
            ("quote P&L", record.pnl_quote),
            ("settlement P&L", record.pnl_settle),
            ("quote value", record.value_quote),
            ("settlement value", record.value_settle),
            ("initial margin", record.init_margin_settle),
            ("maintenance margin", record.maint_margin_settle),
        )
            isfinite(value) || throw(ArgumentError(
                "Account checkpoint position for '$(symbol)' has a non-finite $(field): $(value)."
            ))
        end
        isfinite(record.pending_split_factor) && record.pending_split_factor > 0.0 || throw(ArgumentError(
            "Account checkpoint position for '$(symbol)' has an invalid pending split factor $(record.pending_split_factor)."
        ))
        for (field, value) in (
            ("mark price", record.mark_price),
            ("bid", record.last_bid),
            ("ask", record.last_ask),
            ("last price", record.last_price),
        )
            isinf(value) && throw(ArgumentError(
                "Account checkpoint position for '$(symbol)' has a non-finite $(field)."
            ))
        end
        stored = record.last_trade
        if stored !== nothing && (stored.order.oid > checkpoint.order_sequence || stored.tid > checkpoint.trade_sequence)
            throw(ArgumentError(
                "Account checkpoint position for '$(symbol)' refers to an order or trade beyond the stored sequences."
            ))
        end
    end

    expected_open = [i for (i, record) in enumerate(positions) if record.quantity != 0.0]
    sort(checkpoint.open_positions) == expected_open || throw(ArgumentError(
        "Account checkpoint open positions do not match the position quantities."
    ))
    for (field, value) in (
        ("order sequence", checkpoint.order_sequence),
        ("trade sequence", checkpoint.trade_sequence),
        ("trade count", checkpoint.trade_count),
        ("cashflow sequence", checkpoint.cashflow_sequence),
    )
        value >= 0 || throw(ArgumentError("Account checkpoint $(field) is negative: $(value)."))
    end
    for record in checkpoint.option_underlying_prices
        isfinite(record.price) && record.price >= 0.0 || throw(ArgumentError(
            "Account checkpoint option underlying '$(record.underlying_symbol)' in $(record.quote_symbol) has invalid price $(record.price)."
        ))
    end
    nothing
end

function _validate_checkpoint_times(checkpoint::AccountCheckpoint{TTime}) where {TTime<:Dates.AbstractTime}
    unset = TTime(0)
    latest = checkpoint.last_event_dt
    times = Iterators.flatten((
        (record.mark_time for record in checkpoint.positions),
        (record.borrow_fee_dt for record in checkpoint.positions),
        (checkpoint.last_interest_dt,),
    ))
    for time in times
        time == unset && continue
        (latest == unset || time > latest) && throw(ArgumentError(
            "Account checkpoint time $(time) is later than the account time $(latest == unset ? "(unset)" : latest)."
        ))
    end
    nothing
end

function _validate_checkpoint_attribution(checkpoint::AccountCheckpoint)
    stored = checkpoint.attribution
    n = length(checkpoint.cash)
    for (field, values) in (
        ("commissions", stored.commissions),
        ("dividends", stored.dividends),
        ("funding", stored.funding),
        ("interest", stored.interest),
        ("borrow_fees", stored.borrow_fees),
        ("other", stored.other),
    )
        length(values) == n || throw(ArgumentError(
            "Account checkpoint period attribution $(field) covers $(length(values)) cash assets but the checkpoint registers $(n)."
        ))
        all(isfinite, values) || throw(ArgumentError(
            "Account checkpoint period attribution $(field) is not finite."
        ))
    end
    for (field, value) in (("spread_costs", stored.spread_costs_base), ("turnover", stored.turnover_base))
        isfinite(value) || throw(ArgumentError(
            "Account checkpoint period attribution $(field) is not finite: $(value)."
        ))
    end
    stored.trades >= 0 || throw(ArgumentError(
        "Account checkpoint period attribution trades is negative: $(stored.trades)."
    ))
    nothing
end
