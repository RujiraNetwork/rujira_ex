defmodule Rujira.Thorchain.Events.ScheduledOutbound do
  @moduledoc """
  A THORChain scheduled outbound event (`scheduled_outbound`): an outbound
  (a withdrawal, a refund, a swap payout) queued for a vault to sign and send.

  `in_hash` is the inbound that caused it and is always set. `out_hash` is `nil`
  until the outbound is signed, and `memo` is `nil` when empty. Hashes and
  addresses are kept exactly as the chain emits them. `coin_decimals` and
  `gas_rate` are integers, `0` when the chain says `0` - as
  `Rujira.Thorchain.TxVoter.TxOutItem`'s `gas_rate` is - and an empty one is
  an error rather than `nil`.

  `max_gas` is the gas the vault may spend, built from the indexed
  `max_gas_asset_N` / `max_gas_amount_N` attributes in index order.
  """

  alias Rujira.Coin
  alias Rujira.Math
  alias Rujira.String

  defstruct in_hash: nil,
            out_hash: nil,
            chain: nil,
            to: nil,
            coin: nil,
            coin_decimals: 0,
            memo: nil,
            vault_pub_key: nil,
            gas_rate: 0,
            module_name: nil,
            max_gas: []

  @type t :: %__MODULE__{
          in_hash: String.t(),
          out_hash: String.t() | nil,
          chain: String.t(),
          to: String.t(),
          coin: Coin.t(),
          coin_decimals: integer(),
          memo: String.t() | nil,
          vault_pub_key: String.t(),
          gas_rate: integer(),
          module_name: String.t(),
          max_gas: [Coin.t()]
        }

  @max_gas_asset ~r/^max_gas_asset_(\d+)$/

  @spec new(map()) :: {:ok, t()} | {:error, term()}
  def new(
        %{
          "chain" => chain,
          "to_address" => to,
          "vault_pub_key" => vault_pub_key,
          "coin_asset" => coin_asset,
          "coin_amount" => coin_amount,
          "coin_decimals" => coin_decimals,
          "memo" => memo,
          "gas_rate" => gas_rate,
          "in_hash" => in_hash,
          "out_hash" => out_hash,
          "module_name" => module_name
        } = attrs
      ) do
    with {:ok, coin} <- Coin.new(%{"asset" => coin_asset, "amount" => coin_amount}),
         {:ok, coin_decimals} <- integer(coin_decimals),
         {:ok, gas_rate} <- integer(gas_rate),
         {:ok, max_gas} <- max_gas(attrs) do
      {:ok,
       %__MODULE__{
         in_hash: in_hash,
         out_hash: String.nil_if_empty(out_hash),
         chain: chain,
         to: to,
         coin: coin,
         coin_decimals: coin_decimals,
         memo: String.nil_if_empty(memo),
         vault_pub_key: vault_pub_key,
         gas_rate: gas_rate,
         module_name: module_name,
         max_gas: max_gas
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

  defp max_gas(attrs) do
    attrs
    |> Enum.flat_map(&max_gas_index/1)
    |> Enum.sort()
    |> Rujira.Enum.reduce_while_ok(fn {_, index} -> max_gas_coin(attrs, index) end)
  end

  defp max_gas_index({key, _}) do
    with [_, index] <- Regex.run(@max_gas_asset, key),
         {:ok, n} <- Math.to_integer(index) do
      [{n, index}]
    else
      _ -> []
    end
  end

  defp max_gas_coin(attrs, index) do
    with {:ok, asset} <- Map.fetch(attrs, "max_gas_asset_" <> index),
         {:ok, amount} <- Map.fetch(attrs, "max_gas_amount_" <> index) do
      Coin.new(%{"asset" => asset, "amount" => amount})
    else
      :error -> {:error, :invalid_attrs}
    end
  end
end
