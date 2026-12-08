defmodule Rujira.Thorchain.Events.SecuredAsset do
  @moduledoc false
  # The attribute parsing `SecuredAssetDeposit` and `SecuredAssetWithdraw`
  # share: the chain emits both with the same attributes.

  alias Rujira.Amount

  @spec fields(map()) :: {:ok, map()} | {:error, term()}
  def fields(%{
        "tx_id" => tx_id,
        "asset" => asset,
        "amount" => amount,
        "rune_address" => rune_address,
        "asset_address" => asset_address
      }) do
    with {:ok, amount} <- amount(amount) do
      {:ok,
       %{
         tx_id: tx_id,
         asset: asset,
         amount: amount,
         rune_address: rune_address,
         asset_address: asset_address
       }}
    end
  end

  def fields(_), do: {:error, :invalid_attrs}

  # A required amount: an empty one is an error, never nil.
  defp amount(value) do
    case Amount.new(value) do
      {:ok, nil} -> {:error, :invalid_amount}
      other -> other
    end
  end
end
