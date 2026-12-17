import Base: *, sign
using EnumX

@enumx TradeDir::Int8 Null = 0 Buy = 1 Sell = -1
@enumx SettlementStyle::Int8 PrincipalExchange = 1 VariationMargin = 2
@enumx MarginRequirement::Int8 PercentNotional = 1 FixedPerContract = 2
@enumx MarginAggregation::Int8 PerCurrency = 1 BaseCurrency = 2
@enumx ContractKind::Int8 Spot = 1 Perpetual = 2 Future = 3 Option = 4
@enumx OptionRight::Int8 Null = 0 Call = 1 Put = 2
@enumx OptionExerciseStyle::Int8 Null = 0 American = 1 European = 2
@enumx OptionStrategyCommissionMode::Int8 PerLegOrders = 1 ComboOrder = 2
@enumx AccountFunding::Int8 FullyFunded = 1 Margined = 2
@enumx OrderRejectReason::Int8 None = 0 InstrumentNotAllowed = 1 InsufficientCash = 2 ShortNotAllowed = 3 InsufficientInitialMargin = 4
@enumx TradeReason::Int8 Normal = 0 Liquidation = 1 Expiry = 2 Roll = 3
@enumx OrphanPositionPolicy::Int8 Close = 1 Reject = 2
@enumx QuantityRounding::Int8 TowardZero = 1 Nearest = 2

@inline sign(x::TradeDir.T) = Quantity(Int8(x))

"""
Return `true` if the trade direction is long (buy).
"""
@inline is_long(dir::TradeDir.T) = dir == TradeDir.Buy

"""
Return `true` if the trade direction is short (sell).
"""
@inline is_short(dir::TradeDir.T) = dir == TradeDir.Sell

"""
Return the opposite trade direction (buy ↔ sell).
"""
@inline function opposite_dir(dir::TradeDir.T)
    dir == TradeDir.Buy ? TradeDir.Sell : (dir == TradeDir.Sell ? TradeDir.Buy : TradeDir.Null)
end

"""
Infer trade direction from a signed quantity.
"""
@inline function trade_dir(volume::T) where {T<:Number}
    volume > 0 ? TradeDir.Buy : (volume < 0 ? TradeDir.Sell : TradeDir.Null)
end

@inline *(qty::TQuantity, dir::TradeDir.T) where {TQuantity<:Number} = TQuantity(qty * sign(dir))
@inline *(dir::TradeDir.T, qty::TQuantity) where {TQuantity<:Number} = TQuantity(qty * sign(dir))
