defmodule Rujira.Thorchain.TxVoter.Tx do
  @moduledoc """
  A transaction as a `Rujira.Thorchain.TxVoter` carries it among its `out_txs`:
  an outbound sent to settle the voter's inbound, as its own chain saw it.

  An embedded value struct with no `id` lookup of its own.
  """

  alias Rujira.Coin
  alias Rujira.String
  alias Rujira.Thorchain.TxVoter.Proto

  defstruct id: nil,
            chain: nil,
            from: nil,
            to: nil,
            coins: [],
            gas: [],
            memo: nil

  @type t :: %__MODULE__{
          id: String.t() | nil,
          chain: String.t() | nil,
          from: String.t() | nil,
          to: String.t() | nil,
          coins: [Coin.t()],
          gas: [Coin.t()],
          memo: String.t() | nil
        }

  @typedoc "The node's protobuf tx, as `new/1` consumes it."
  @type raw :: %Thorchain.Common.Tx{}

  @spec new(raw()) :: {:ok, t()} | {:error, term()}
  def new(%Thorchain.Common.Tx{} = tx) do
    with {:ok, coins} <- Proto.coins(tx.coins),
         {:ok, gas} <- Proto.coins(tx.gas) do
      {:ok,
       %__MODULE__{
         id: String.nil_if_empty(tx.id),
         chain: String.nil_if_empty(tx.chain),
         from: String.nil_if_empty(tx.from_address),
         to: String.nil_if_empty(tx.to_address),
         coins: coins,
         gas: gas,
         memo: String.nil_if_empty(tx.memo)
       }}
    end
  end

  def new(_tx), do: {:error, :invalid_attrs}
end
