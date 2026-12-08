defmodule Rujira.Thorchain.TxVoter.Proto do
  @moduledoc false
  # Wire-boundary helpers for the observed-tx voter: THORChain's protobuf
  # `Asset`, `Coin` and `QueryObservedTx` into the shapes the domain
  # constructors take.

  alias Rujira.Coin
  alias Thorchain.Common.Asset
  alias Thorchain.Types.QueryObservedTx

  @typedoc "A THORChain protobuf coin."
  @type raw_coin :: %Thorchain.Common.Coin{}

  @typedoc "A THORChain protobuf observation."
  @type raw_observed_tx :: %QueryObservedTx{}

  @doc "Every coin of a protobuf coin list, or the first error one fails with."
  @spec coins([raw_coin()]) :: {:ok, [Coin.t()]} | {:error, term()}
  def coins(coins), do: Rujira.Enum.reduce_while_ok(coins, &coin/1)

  @doc "One protobuf coin, its asset named by THORChain id."
  @spec coin(raw_coin() | nil) :: {:ok, Coin.t()} | {:error, term()}
  def coin(coin), do: Coin.new(coin_attrs(coin))

  @doc """
  A protobuf observation as the string-keyed attrs
  `Rujira.Thorchain.Block.Messages.ObservedTx.new/1` takes. Signers are dropped,
  as the block message drops them.
  """
  @spec observed_tx_attrs(raw_observed_tx()) :: map()
  def observed_tx_attrs(%QueryObservedTx{tx: tx} = observed) do
    %{
      "tx" => tx_attrs(tx),
      "status" => Rujira.String.nil_if_empty(observed.status),
      "out_hashes" => observed.out_hashes,
      "observed_pub_key" => observed.observed_pub_key,
      "block_height" => observed.block_height,
      "finalise_height" => observed.finalise_height,
      "aggregator" => observed.aggregator,
      "aggregator_target" => observed.aggregator_target,
      "aggregator_target_limit" => observed.aggregator_target_limit
    }
  end

  defp tx_attrs(%Thorchain.Common.Tx{} = tx) do
    %{
      "id" => tx.id,
      "chain" => tx.chain,
      "from_address" => tx.from_address,
      "to_address" => tx.to_address,
      "coins" => Enum.map(tx.coins, &coin_attrs/1),
      "gas" => Enum.map(tx.gas, &coin_attrs/1),
      "memo" => tx.memo
    }
  end

  defp tx_attrs(_tx), do: %{}

  defp coin_attrs(%Thorchain.Common.Coin{asset: %Asset{} = asset, amount: amount}),
    do: %{"asset" => asset_id(asset), "amount" => amount}

  defp coin_attrs(_coin), do: %{}

  # THORNode's `Asset.String()`: the delimiter names the asset's kind.
  defp asset_id(%Asset{secured: true, chain: chain, symbol: symbol}), do: "#{chain}-#{symbol}"
  defp asset_id(%Asset{trade: true, chain: chain, symbol: symbol}), do: "#{chain}~#{symbol}"
  defp asset_id(%Asset{synth: true, chain: chain, symbol: symbol}), do: "#{chain}/#{symbol}"
  defp asset_id(%Asset{chain: chain, symbol: symbol}), do: "#{chain}.#{symbol}"
end
