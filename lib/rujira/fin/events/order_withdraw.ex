defmodule Rujira.Fin.Events.OrderWithdraw do
  @moduledoc """
  An order claim/withdraw event (`wasm-rujira-fin/order.withdraw`).

  `amount` and `amount_exact` are the rounded-down and exact amounts;
  see "Exact order amounts" in `Rujira.Fin.Events`.
  """

  alias Rujira.Amount
  alias Rujira.Fin.Events
  alias Rujira.Fin.Price

  defstruct owner: nil, side: :base, price: nil, amount: 0, amount_exact: Decimal.new(0)

  @type t :: %__MODULE__{
          owner: String.t(),
          side: :base | :quote,
          price: Price.t(),
          amount: Amount.t() | nil,
          amount_exact: Decimal.t() | nil
        }

  @spec new(map()) :: {:ok, t()} | {:error, term()}
  def new(%{"owner" => owner, "side" => side, "price" => price, "amount" => amount}) do
    with {:ok, price} <- Price.parse(price),
         {:ok, {integer, exact}} <- Events.order_amount(amount) do
      {:ok,
       %__MODULE__{
         owner: owner,
         side: side |> String.downcase() |> String.to_existing_atom(),
         price: price,
         amount: integer,
         amount_exact: exact
       }}
    end
  end

  def new(_), do: {:error, :invalid_attrs}
end
