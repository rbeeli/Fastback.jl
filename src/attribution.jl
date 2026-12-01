"""
    PeriodAttribution

Trading costs, financing, and income accumulated by an account over one period, in base currency.

Cash amounts are signed as received by the account: a paid dividend, funding payment, interest
charge, or borrow fee is negative. Commissions and spread costs are signed as costs, so a positive
value was paid. Variation-margin settlements are excluded because they are price profit and loss
settled to cash, not a cost or income.

Fields:
- `commissions`: commissions charged on fills; positive when paid, negative for net rebates.
- `spread_costs`: sum of `Trade.spread_cost_base` over the period's fills.
- `dividends`: cash dividends received on long and paid on short spot exposure.
- `funding`: perpetual funding received or paid.
- `interest`: interest credited on positive and charged on negative cash balances.
- `borrow_fees`: short-sale borrow fees.
- `other`: other non-principal cash movements.
- `turnover`: sum of `Trade.notional_base` over the period's fills.
- `trades`: number of applied fills, including expiry settlements and liquidations.

See `period_attribution` for the currency-conversion rule.
"""
struct PeriodAttribution
    commissions::Price
    spread_costs::Price
    dividends::Price
    funding::Price
    interest::Price
    borrow_fees::Price
    other::Price
    turnover::Price
    trades::Int
end

"""
    PeriodAttribution()

Empty attribution: every amount zero and no fills.
"""
PeriodAttribution() = PeriodAttribution(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0)

# Running period attribution of an account: cash-currency amounts per registered cash asset (by cash
# index) and fill-time base-currency amounts.
mutable struct _AttributionLedger
    const commissions::Vector{Price}
    const dividends::Vector{Price}
    const funding::Vector{Price}
    const interest::Vector{Price}
    const borrow_fees::Vector{Price}
    const other::Vector{Price}
    spread_costs_base::Price
    turnover_base::Price
    trades::Int
end

_AttributionLedger() = _AttributionLedger(Price[], Price[], Price[], Price[], Price[], Price[], 0.0, 0.0, 0)

@inline _attribution_cash_vectors(ledger::_AttributionLedger) = (
    ledger.commissions,
    ledger.dividends,
    ledger.funding,
    ledger.interest,
    ledger.borrow_fees,
    ledger.other,
)

function _register_attribution_cash!(ledger::_AttributionLedger)
    foreach(values -> push!(values, 0.0), _attribution_cash_vectors(ledger))
    nothing
end

@inline function _record_fill_attribution!(
    ledger::_AttributionLedger,
    settle_cash_index::Int,
    commission_settle::Price,
    spread_cost_base::Price,
    notional_base::Price,
)
    @inbounds ledger.commissions[settle_cash_index] += commission_settle
    ledger.spread_costs_base += spread_cost_base
    ledger.turnover_base += notional_base
    ledger.trades += 1
    nothing
end

@inline function _record_cashflow_attribution!(
    ledger::_AttributionLedger,
    kind::CashflowKind.T,
    cash_index::Int,
    amount::Price,
)
    @inbounds if kind == CashflowKind.BorrowInterest || kind == CashflowKind.LendInterest
        ledger.interest[cash_index] += amount
    elseif kind == CashflowKind.BorrowFee
        ledger.borrow_fees[cash_index] += amount
    elseif kind == CashflowKind.Funding
        ledger.funding[cash_index] += amount
    elseif kind == CashflowKind.CashDividend
        ledger.dividends[cash_index] += amount
    elseif kind == CashflowKind.Other
        ledger.other[cash_index] += amount
    end
    nothing
end

function _reset_attribution!(ledger::_AttributionLedger)
    foreach(values -> fill!(values, 0.0), _attribution_cash_vectors(ledger))
    ledger.spread_costs_base = 0.0
    ledger.turnover_base = 0.0
    ledger.trades = 0
    nothing
end
