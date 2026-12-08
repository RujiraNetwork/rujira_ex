defmodule Rujira.Thorchain.Events.Outbound do
  @moduledoc """
  A THORChain outbound event (`outbound`): an outbound send observed as done.

  `in_tx_id` is the inbound the outbound settles and is always set. `id` is the
  outbound's own hash, or `nil` when the chain emits THORChain's blank tx id (64
  zeros), as a native THOR outbound does. An empty `memo` is `nil`.
  Tx ids and addresses keep the chain's casing.
  """

  alias Rujira.Coin
  alias Rujira.String

  @blank_tx_id String.duplicate("0", 64)

  defstruct in_tx_id: nil,
            id: nil,
            chain: nil,
            from: nil,
            to: nil,
            coins: [],
            memo: nil

  @type t :: %__MODULE__{
          in_tx_id: String.t(),
          id: String.t() | nil,
          chain: String.t(),
          from: String.t(),
          to: String.t(),
          coins: [Coin.t()],
          memo: String.t() | nil
        }

  @spec new(map()) :: {:ok, t()} | {:error, term()}
  def new(%{
        "in_tx_id" => in_tx_id,
        "id" => id,
        "chain" => chain,
        "from" => from,
        "to" => to,
        "coin" => coin,
        "memo" => memo
      }) do
    with {:ok, coins} <- Coin.from_asset_string(coin) do
      {:ok,
       %__MODULE__{
         in_tx_id: in_tx_id,
         id: tx_id(id),
         chain: chain,
         from: from,
         to: to,
         coins: coins,
         memo: String.nil_if_empty(memo)
       }}
    end
  end

  def new(_), do: {:error, :invalid_attrs}

  defp tx_id(@blank_tx_id), do: nil
  defp tx_id(id), do: id
end
