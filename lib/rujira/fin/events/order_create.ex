defmodule Rujira.Fin.Events.OrderCreate do
  @moduledoc """
  An order creation event (`wasm-rujira-fin/order.create`).

  `offer` and `offer_exact` are the rounded-down and exact amounts;
  see "Exact order amounts" in `Rujira.Fin.Events`.
  """

  alias Rujira.Amount
  alias Rujira.Fin.Events
  alias Rujira.Fin.Price

  defstruct owner: nil, side: :base, price: nil, offer: 0, offer_exact: Decimal.new(0)

  @type t :: %__MODULE__{
          owner: String.t(),
          side: :base | :quote,
          price: Price.t(),
          offer: Amount.t() | nil,
          offer_exact: Decimal.t() | nil
        }

  @spec new(map()) :: {:ok, t()} | {:error, term()}
  def new(%{"owner" => owner, "side" => side, "price" => price, "offer" => offer}) do
    with {:ok, price} <- Price.parse(price),
         {:ok, {integer, exact}} <- Events.order_amount(offer) do
      {:ok,
       %__MODULE__{
         owner: owner,
         side: side |> String.downcase() |> String.to_existing_atom(),
         price: price,
         offer: integer,
         offer_exact: exact
       }}
    end
  end

  def new(_), do: {:error, :invalid_attrs}
end
