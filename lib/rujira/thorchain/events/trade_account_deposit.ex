defmodule Rujira.Thorchain.Events.TradeAccountDeposit do
  @moduledoc """
  A THORChain trade-account deposit event (`trade_account_deposit`).

  Emitted when `amount` of the trade `asset` (`ETH~ETH`) is credited to the
  trade account of `rune_address`: by a `trade+` inbound, or by a swap whose
  target is a trade asset. `tx_id` is the transaction that caused it.

  `asset_address` is the layer-1 sender of a `trade+` inbound. A credit from a
  swap has none - the chain emits an empty string - and it is `nil` here. That
  is most of them on mainnet.

  `asset` is the asset id as the chain emits it, as in
  `Rujira.Thorchain.Events.SecuredAssetDeposit`, and `tx_id` and the addresses
  keep the chain's casing.
  """

  alias Rujira.Amount
  alias Rujira.String
  alias Rujira.Thorchain.Events.SecuredAsset

  defstruct tx_id: nil,
            asset: nil,
            amount: 0,
            rune_address: nil,
            asset_address: nil

  @type t :: %__MODULE__{
          tx_id: String.t(),
          asset: String.t(),
          amount: Amount.t(),
          rune_address: String.t(),
          asset_address: String.t() | nil
        }

  # The chain emits it with the attributes of a secured-asset deposit.
  @spec new(map()) :: {:ok, t()} | {:error, term()}
  def new(attrs) do
    case SecuredAsset.fields(attrs) do
      {:ok, %{asset_address: asset_address} = fields} when is_binary(asset_address) ->
        {:ok, struct(__MODULE__, %{fields | asset_address: String.nil_if_empty(asset_address)})}

      {:ok, _fields} ->
        {:error, :invalid_attrs}

      {:error, _} = error ->
        error
    end
  end
end
