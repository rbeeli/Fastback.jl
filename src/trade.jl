using Dates

"""
Executed fill of an order, or a synthetic expiry settlement.

`reference_price` is the pre-fill last price the fill was made against (the `last` passed to the
fill, or the settlement price of an expiry). `spread_cost_base` is
`(fill_price - reference_price) * fill_qty * multiplier` converted into base currency at fill
time like `notional_base`: positive when buying above or selling below the reference, negative
for price improvement. Commission is reported separately.
"""
mutable struct Trade{TTime<:Dates.AbstractTime}
    const order::Order{TTime}
    const tid::Int
    const date::TTime
    const fill_price::Price          # price at which the order was filled
    const fill_qty::Quantity         # negative = short selling
    const remaining_qty::Quantity    # remaining (unfilled) quantity after the order was (partially) filled
    const notional_base::Price       # absolute traded notional in account base currency at fill time
    const reference_price::Price     # pre-fill last price the fill was made against
    const spread_cost_base::Price    # signed cost of fill_price versus reference_price in base currency at fill time
    const fill_pnl_settle::Price     # gross additive fill P&L in settlement currency; excludes commissions
    const realized_qty::Quantity     # quantity of the existing position that was covered by the order
    const commission_quote::Price    # paid commission in quote currency
    const realized_commission_quote::Price # quote-ccy commission attributed to realized leg (entry allocated + exit-side share)
    const commission_settle::Price   # paid commission in settlement currency
    const cash_delta_settle::Price   # actual cash movement for this fill in settlement currency
    const pos_qty::Quantity          # quantity of the existing position
    const pos_price::Price           # average entry price of the existing position
    const preceding_split_factor::Float64 # net split factor applied since the preceding fill
    const reason::TradeReason.T
end

# Compatibility constructor for positional construction without a reference price: the fill price
# is its own reference, so the spread cost is zero.
Trade(
    order::Order{TTime},
    tid::Int,
    date::TTime,
    fill_price::Price,
    fill_qty::Quantity,
    remaining_qty::Quantity,
    notional_base::Price,
    fill_pnl_settle::Price,
    realized_qty::Quantity,
    commission_quote::Price,
    realized_commission_quote::Price,
    commission_settle::Price,
    cash_delta_settle::Price,
    pos_qty::Quantity,
    pos_price::Price,
    preceding_split_factor::Float64,
    reason::TradeReason.T,
) where {TTime<:Dates.AbstractTime} = Trade(
    order,
    tid,
    date,
    fill_price,
    fill_qty,
    remaining_qty,
    notional_base,
    fill_price,
    0.0,
    fill_pnl_settle,
    realized_qty,
    commission_quote,
    realized_commission_quote,
    commission_settle,
    cash_delta_settle,
    pos_qty,
    pos_price,
    preceding_split_factor,
    reason,
)

# Compatibility constructor for pre-0.10 positional construction.
Trade(
    order::Order{TTime},
    tid::Int,
    date::TTime,
    fill_price::Price,
    fill_qty::Quantity,
    remaining_qty::Quantity,
    notional_base::Price,
    fill_pnl_settle::Price,
    realized_qty::Quantity,
    commission_quote::Price,
    realized_commission_quote::Price,
    commission_settle::Price,
    cash_delta_settle::Price,
    pos_qty::Quantity,
    pos_price::Price,
    reason::TradeReason.T,
) where {TTime<:Dates.AbstractTime} = Trade(
    order,
    tid,
    date,
    fill_price,
    fill_qty,
    remaining_qty,
    notional_base,
    fill_pnl_settle,
    realized_qty,
    commission_quote,
    realized_commission_quote,
    commission_settle,
    cash_delta_settle,
    pos_qty,
    pos_price,
    1.0,
    reason,
)

"""
Notional trade value in quote currency (`abs(qty) * abs(price) * multiplier`).
"""
@inline notional_value(t::Trade) = abs(t.fill_price) * abs(t.fill_qty) * t.order.inst.spec.multiplier

"""
Realized notional of the closed portion in quote currency.

Computed on the pre-fill position basis as:
`abs(pos_price) * abs(realized_qty) * abs(multiplier)`.
Returns `0.0` for non-realizing fills.
"""
@inline realized_notional_quote(t::Trade) = abs(t.pos_price) * abs(t.realized_qty) * abs(t.order.inst.spec.multiplier)

"""
Return `true` if the trade realizes any P&L.
"""
@inline is_realizing(t::Trade) = t.realized_qty != 0

"""
Per-unit gross realized return for the closed portion of a position.

This is a price-only return (before costs): it uses `fill_price` and
`pos_price`, signed by the pre-fill position direction (`pos_qty`), and
normalized by `abs(pos_price)`.

Equivalent formula:
`sign(pos_qty) * (fill_price - pos_price) / abs(pos_price)`

Returns `NaN` for non-realizing fills (`realized_qty == 0`) or when
`pos_price == 0` (undefined return base).
"""
@inline function realized_return_gross(t::Trade)
    return if is_realizing(t) && t.pos_price != 0
        sign(t.pos_qty) * ((t.fill_price - t.pos_price) / abs(t.pos_price))
    else
        NaN
    end
end

"""
Per-unit net realized return for the closed portion of a position.

Uses the same price-only return basis as `realized_return_gross`, then subtracts
the round-trip commission attribution for the realized leg:
`realized_commission_quote / (abs(pos_price) * abs(realized_qty) * multiplier)`.

`realized_commission_quote` includes:
- allocated entry-side commission carry from previously opened exposure
- the realized share of the current fill commission

Returns `NaN` when the return base is undefined (e.g. non-realizing trades,
`pos_price == 0`).
"""
@inline function realized_return_net(t::Trade)
    if !is_realizing(t) || t.pos_price == 0
        return NaN
    end

    gross_ret = sign(t.pos_qty) * ((t.fill_price - t.pos_price) / abs(t.pos_price))
    realized_notional = realized_notional_quote(t)
    if realized_notional == 0
        return NaN
    end

    gross_ret - (t.realized_commission_quote / realized_notional)
end

function Base.show(io::IO, t::Trade)
    date_formatter = x -> Dates.format(x, "yyyy-mm-dd HH:MM:SS")
    ccy_formatter = x -> @sprintf("%.2f", x)
    inst = t.order.inst
    print(io, "[Trade] " *
              "order=(oid=$(t.order.oid), symbol=$(inst.spec.symbol)) " *
              "tid=$(t.tid) " *
              "date=$(date_formatter(t.date)) " *
              "fill_px=$(format_quote(inst, t.fill_price)) $(inst.spec.quote_symbol) " *
              "fill_qty=$(format_base(inst, t.fill_qty)) $(inst.spec.base_symbol) " *
              "remaining_qty=$(format_base(inst, t.remaining_qty)) $(inst.spec.base_symbol) " *
              "fill_pnl_settle=$(ccy_formatter(t.fill_pnl_settle)) $(inst.spec.settle_symbol) " *
              "realized_qty=$(format_base(inst, t.realized_qty)) $(inst.spec.base_symbol) " *
              "commission_quote=$(format_quote(inst, t.commission_quote)) $(inst.spec.quote_symbol) " *
              "realized_commission_quote=$(format_quote(inst, t.realized_commission_quote)) $(inst.spec.quote_symbol) " *
              "commission_settle=$(ccy_formatter(t.commission_settle)) $(inst.spec.settle_symbol) " *
              "cash_delta_settle=$(ccy_formatter(t.cash_delta_settle)) $(inst.spec.settle_symbol) " *
              "pos_qty=$(format_base(inst, t.pos_qty)) $(inst.spec.base_symbol) " *
              "pos_price=$(format_quote(inst, t.pos_price)) $(inst.spec.quote_symbol) " *
              "preceding_split_factor=$(t.preceding_split_factor) " *
              "reason=$(t.reason)")
end

Base.show(obj::Trade) = Base.show(stdout, obj)
