defmodule Rujira.Fin.Range.Fixed do
  @moduledoc """
  State of a fixed-bounds concentrated liquidity range.

  The original FIN range: liquidity distributed between `low` and `high` with a
  fixed `skew`, `spread` and `fee`. Carried under `range:` on `Rujira.Fin.Range`.

  ## Exact balances and fees

  The contract keeps a range's `base`, `quote` and `fees` as 18-decimal numbers
  of base units, and answers with them unrounded
  (`"535347072254.49460378865567668"`). Each is carried twice. The integer field
  (`base`, `quote`, `fees_base`, `fees_quote`) is the amount rounded down to a
  whole base unit, exactly as before. The `*_exact` field beside it
  (`base_exact`, `quote_exact`, `fees_base_exact`, `fees_quote_exact`) is the
  `Decimal` the contract sent, so fees below one base unit - which the integer
  shows as `0` - are still there, and a sum over ranges reconciles with the
  contract. For a whole-number answer the two are equal. An exact field is `nil`
  only where its integer is: when the contract's value is empty.

  `totals/1` works on the integer fields and is unchanged.
  """

  alias Rujira.Amount
  alias Rujira.Math

  # --- Struct ---

  defstruct high: Decimal.new(0),
            low: Decimal.new(0),
            skew: nil,
            spread: Decimal.new(0),
            fee: Decimal.new(0),
            base: 0,
            quote: 0,
            price: Decimal.new(0),
            ask: Decimal.new(0),
            bid: Decimal.new(0),
            fees_base: 0,
            fees_quote: 0,
            base_exact: Decimal.new(0),
            quote_exact: Decimal.new(0),
            fees_base_exact: Decimal.new(0),
            fees_quote_exact: Decimal.new(0)

  @type t :: %__MODULE__{
          high: Decimal.t(),
          low: Decimal.t(),
          skew: Decimal.t() | nil,
          spread: Decimal.t(),
          fee: Decimal.t(),
          base: Amount.t(),
          quote: Amount.t(),
          price: Decimal.t(),
          ask: Decimal.t(),
          bid: Decimal.t(),
          fees_base: Amount.t(),
          fees_quote: Amount.t(),
          base_exact: Decimal.t() | nil,
          quote_exact: Decimal.t() | nil,
          fees_base_exact: Decimal.t() | nil,
          fees_quote_exact: Decimal.t() | nil
        }

  # --- Construction ---

  @doc "Parses the fixed arm of a range query response."
  @spec new(map()) :: {:ok, t()} | {:error, term()}
  def new(
        %{
          "high" => high,
          "low" => low,
          "spread" => spread,
          "fee" => fee,
          "base" => base,
          "quote" => quote,
          "price" => price,
          "ask" => ask,
          "bid" => bid,
          "fees" => [fees_base, fees_quote]
        } = attrs
      ) do
    with {:ok, high} <- Math.to_decimal(high),
         {:ok, low} <- Math.to_decimal(low),
         {:ok, skew} <- attrs |> Map.get("skew") |> Math.to_decimal(),
         {:ok, spread} <- Math.to_decimal(spread),
         {:ok, fee} <- Math.to_decimal(fee),
         {:ok, {base, base_exact}} <- amount(base),
         {:ok, {quote_, quote_exact}} <- amount(quote),
         {:ok, price} <- Math.to_decimal(price),
         {:ok, ask} <- Math.to_decimal(ask),
         {:ok, bid} <- Math.to_decimal(bid),
         {:ok, {fees_base, fees_base_exact}} <- amount(fees_base),
         {:ok, {fees_quote, fees_quote_exact}} <- amount(fees_quote) do
      {:ok,
       %__MODULE__{
         high: high,
         low: low,
         skew: skew,
         spread: spread,
         fee: fee,
         base: base,
         quote: quote_,
         price: price,
         ask: ask,
         bid: bid,
         fees_base: fees_base,
         fees_quote: fees_quote,
         base_exact: base_exact,
         quote_exact: quote_exact,
         fees_base_exact: fees_base_exact,
         fees_quote_exact: fees_quote_exact
       }}
    end
  end

  def new(_), do: {:error, :invalid_attrs}

  # --- Calculations ---

  @doc "Total base and quote held by the range, including uncollected fees."
  @spec totals(t()) :: {Amount.t(), Amount.t()}
  def totals(%__MODULE__{} = range),
    do: {Math.add(range.base, range.fees_base), Math.add(range.quote, range.fees_quote)}

  # --- Private ---

  # The integer is `Amount.new/1`'s, as it always was - same value, same error.
  # The exact value is read from the same input, so it is `nil` exactly when
  # the integer is.
  defp amount(value) do
    with {:ok, integer} <- Amount.new(value),
         {:ok, exact} <- Math.to_decimal(value) do
      {:ok, {integer, exact}}
    end
  end
end
