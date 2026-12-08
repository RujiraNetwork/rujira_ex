defmodule Rujira.Thorchain.Events.SecuredAssetWithdraw do
  @moduledoc """
  A THORChain secured-asset withdraw event (`secured_asset_withdraw`).

  Emitted when a `secure-` deposit debits `amount` of the secured `asset`
  from `rune_address`. `tx_id` is the inbound hash and `asset_address` the L1
  destination; both are kept exactly as the chain emits them.
  """

  alias Rujira.Amount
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
          asset_address: String.t()
        }

  @spec new(map()) :: {:ok, t()} | {:error, term()}
  def new(attrs) do
    with {:ok, fields} <- SecuredAsset.fields(attrs) do
      {:ok, struct(__MODULE__, fields)}
    end
  end
end
