defmodule Rujira.Ghost.Credit.Collateral do
  @moduledoc """
  One collateral holding of a credit account, with the two values the contract
  reports for it: its full value and its value after the collateral ratio.

  Both values are the contract's own, in the unit it priced them in - nothing is
  re-derived here. Use `Rujira.Ghost` as the public API.
  """

  alias Rujira.Coin
  alias Rujira.Ghost.Credit.Collateral.Unknown
  alias Rujira.Math

  # --- Struct ---

  defstruct coin: nil, value_full: Decimal.new(0), value_adjusted: Decimal.new(0)

  @type t :: %__MODULE__{
          coin: Coin.t() | nil,
          value_full: Decimal.t(),
          value_adjusted: Decimal.t()
        }

  # --- Construction ---

  @doc """
  Builds a collateral from a `CollateralResponse`.

  The contract's `Collateral` is an enum and `coin` is its only variant today.
  Another variant - a map of one other key - is kept as a
  `Rujira.Ghost.Credit.Collateral.Unknown` with the two values the contract
  reported for it, so that one holding of a new kind does not fail the account
  it is in, and with it the whole `Rujira.Ghost.Credit.Account.list/2`. It is
  never an empty `coin` holding. Anything else is `{:error, :invalid_attrs}`.
  """
  @spec new(map()) :: {:ok, t() | Unknown.t()} | {:error, term()}
  def new(%{
        "collateral" => %{"coin" => %{"denom" => denom, "amount" => amount}},
        "value_full" => value_full,
        "value_adjusted" => value_adjusted
      })
      when is_binary(denom) and is_binary(amount) do
    with {:ok, coin} <- Coin.new(denom, amount),
         {:ok, value_full} <- Math.to_decimal(value_full),
         {:ok, value_adjusted} <- Math.to_decimal(value_adjusted) do
      {:ok, %__MODULE__{coin: coin, value_full: value_full, value_adjusted: value_adjusted}}
    end
  end

  def new(%{
        "collateral" => kind,
        "value_full" => value_full,
        "value_adjusted" => value_adjusted
      })
      when is_map(kind) and map_size(kind) == 1 and not is_map_key(kind, "coin") do
    [{name, raw}] = Map.to_list(kind)

    with {:ok, value_full} <- value(value_full),
         {:ok, value_adjusted} <- value(value_adjusted) do
      {:ok,
       %Unknown{kind: name, raw: raw, value_full: value_full, value_adjusted: value_adjusted}}
    end
  end

  def new(_), do: {:error, :invalid_attrs}

  # --- Private ---

  # `Math.to_decimal/1` passes `nil` and `""` through; a holding's value is
  # never absent, so neither stands in for one here.
  defp value(value) do
    case Math.to_decimal(value) do
      {:ok, %Decimal{} = decimal} -> {:ok, decimal}
      {:ok, nil} -> {:error, :invalid_decimal}
      {:error, reason} -> {:error, reason}
    end
  end
end
