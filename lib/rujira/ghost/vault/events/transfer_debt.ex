defmodule Rujira.Ghost.Vault.Events.TransferDebt do
  @moduledoc """
  A Ghost vault debt transfer event (`wasm-rujira-ghost-vault/transfer_debt`).

  Governance moves debt `borrower` holds directly over to `target`, another
  registered borrower. The vault's total debt is unchanged and no funds move,
  so no `Borrow` or `Repay` accompanies it. Emitted from v1.2.0.
  """

  alias Rujira.Amount
  alias Rujira.Math

  defstruct borrower: nil, target: nil, amount: 0, shares: Decimal.new(0)

  @type t :: %__MODULE__{
          borrower: String.t(),
          target: String.t(),
          amount: Amount.t(),
          shares: Decimal.t()
        }

  @spec new(map()) :: {:ok, t()} | {:error, term()}
  def new(%{"borrower" => borrower, "target" => target, "amount" => amount, "shares" => shares}) do
    with {:ok, amount} <- Amount.new(amount),
         {:ok, shares} <- Math.to_decimal(shares) do
      {:ok, %__MODULE__{borrower: borrower, target: target, amount: amount, shares: shares}}
    end
  end

  def new(_), do: {:error, :invalid_attrs}
end
