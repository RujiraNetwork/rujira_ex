defmodule Rujira.Thorchain.Events.Refund do
  @moduledoc """
  A THORChain refund event (`refund`): an inbound refunded to its sender.

  `id` is the refunded inbound. `code` is THORNode's numeric refund code and
  `reason` its message, kept verbatim — a refund that itself failed carries
  `fail to refund` in its reason. An empty `memo` is `nil`. Tx ids and addresses
  keep the chain's casing.
  """

  alias Rujira.Coin
  alias Rujira.Math
  alias Rujira.String

  defstruct id: nil,
            code: 0,
            reason: nil,
            chain: nil,
            from: nil,
            to: nil,
            coins: [],
            memo: nil

  @type t :: %__MODULE__{
          id: String.t(),
          code: integer(),
          reason: String.t(),
          chain: String.t(),
          from: String.t(),
          to: String.t(),
          coins: [Coin.t()],
          memo: String.t() | nil
        }

  @spec new(map()) :: {:ok, t()} | {:error, term()}
  def new(%{
        "code" => code,
        "reason" => reason,
        "id" => id,
        "chain" => chain,
        "from" => from,
        "to" => to,
        "coin" => coin,
        "memo" => memo
      }) do
    with {:ok, code} <- integer(code),
         {:ok, coins} <- Coin.from_asset_string(coin) do
      {:ok,
       %__MODULE__{
         id: id,
         code: code,
         reason: reason,
         chain: chain,
         from: from,
         to: to,
         coins: coins,
         memo: String.nil_if_empty(memo)
       }}
    end
  end

  def new(_), do: {:error, :invalid_attrs}

  # A required number: an empty one is an error, never nil.
  defp integer(value) do
    case Math.to_integer(value) do
      {:ok, nil} -> {:error, :invalid_integer}
      other -> other
    end
  end
end
