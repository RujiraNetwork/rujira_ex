defmodule Rujira.Thorchain.TxVoter.TxOutItem do
  @moduledoc """
  An outbound a `Rujira.Thorchain.TxVoter` plans to send for its inbound - one
  of the voter's `actions`.

  `in_hash` is the inbound it settles; `out_hash` is `nil` until the outbound
  is signed. An embedded value struct with no `id` lookup of its own.
  """

  alias Rujira.Amount
  alias Rujira.Coin
  alias Rujira.Math
  alias Rujira.String
  alias Rujira.Thorchain.TxVoter.Proto
  alias Thorchain.Types.TxOutItem

  defstruct chain: nil,
            to: nil,
            vault_pub_key: nil,
            coin: nil,
            memo: nil,
            original_memo: nil,
            max_gas: [],
            gas_rate: 0,
            in_hash: nil,
            out_hash: nil,
            module_name: nil,
            aggregator: nil,
            aggregator_target_asset: nil,
            aggregator_target_limit: nil,
            clout_spent: nil

  @type t :: %__MODULE__{
          chain: String.t() | nil,
          to: String.t() | nil,
          vault_pub_key: String.t() | nil,
          coin: Coin.t() | nil,
          memo: String.t() | nil,
          original_memo: String.t() | nil,
          max_gas: [Coin.t()],
          gas_rate: integer(),
          in_hash: String.t() | nil,
          out_hash: String.t() | nil,
          module_name: String.t() | nil,
          aggregator: String.t() | nil,
          aggregator_target_asset: String.t() | nil,
          aggregator_target_limit: integer() | nil,
          clout_spent: Amount.t() | nil
        }

  @typedoc "The node's protobuf tx-out item, as `new/1` consumes it."
  @type raw :: %TxOutItem{}

  @spec new(raw()) :: {:ok, t()} | {:error, term()}
  def new(%TxOutItem{} = item) do
    with {:ok, coin} <- Proto.coin(item.coin),
         {:ok, max_gas} <- Proto.coins(item.max_gas),
         {:ok, aggregator_target_limit} <- Math.to_integer(item.aggregator_target_limit),
         {:ok, clout_spent} <- Amount.new(item.clout_spent) do
      {:ok,
       %__MODULE__{
         chain: String.nil_if_empty(item.chain),
         to: String.nil_if_empty(item.to_address),
         vault_pub_key: String.nil_if_empty(item.vault_pub_key),
         coin: coin,
         memo: String.nil_if_empty(item.memo),
         original_memo: String.nil_if_empty(item.original_memo),
         max_gas: max_gas,
         gas_rate: item.gas_rate,
         in_hash: String.nil_if_empty(item.in_hash),
         out_hash: String.nil_if_empty(item.out_hash),
         module_name: String.nil_if_empty(item.module_name),
         aggregator: String.nil_if_empty(item.aggregator),
         aggregator_target_asset: String.nil_if_empty(item.aggregator_target_asset),
         aggregator_target_limit: aggregator_target_limit,
         clout_spent: clout_spent
       }}
    end
  end

  def new(_item), do: {:error, :invalid_attrs}
end
