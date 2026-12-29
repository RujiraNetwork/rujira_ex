defmodule Rujira.Thorchain.Events.Fee do
  @moduledoc """
  A THORChain fee event (`fee`): the fee THORChain took from a transaction.

  `tx_id` is the transaction the fee was charged on - for an outbound, the
  inbound that caused it. `coins` is what was withheld, in the asset the
  transaction pays out. `pool_deduct` is the RUNE the pool gave up to the
  reserve in exchange, in base units (1e8): for a fee withheld in a pool's
  asset the asset stays in the pool and this much RUNE leaves it, so both
  sides are needed to carry a pool's depths forward.

  The chain emits it from a transaction's handler and from the end of the
  block; the `mode` and `msg_index` attributes that tell those apart are not
  kept.
  """

  alias Rujira.Amount
  alias Rujira.Coin

  defstruct tx_id: nil, coins: [], pool_deduct: 0

  @type t :: %__MODULE__{
          tx_id: String.t(),
          coins: [Coin.t()],
          pool_deduct: Amount.t()
        }

  @spec new(map()) :: {:ok, t()} | {:error, term()}
  def new(%{"tx_id" => tx_id, "coins" => coins, "pool_deduct" => pool_deduct}) do
    with {:ok, coins} <- coins(coins),
         {:ok, pool_deduct} <- amount(pool_deduct) do
      {:ok, %__MODULE__{tx_id: tx_id, coins: coins, pool_deduct: pool_deduct}}
    end
  end

  def new(_), do: {:error, :invalid_attrs}

  # A fee is at least one coin: an empty list is an error, never no fee.
  defp coins(value) when is_binary(value) do
    case Coin.from_asset_string(value) do
      {:ok, []} -> {:error, :invalid_coin_format}
      other -> other
    end
  end

  defp coins(_value), do: {:error, :invalid_coin_format}

  # A required amount: an empty one is an error, never nil.
  defp amount(value) do
    case Amount.new(value) do
      {:ok, nil} -> {:error, :invalid_amount}
      other -> other
    end
  end
end
