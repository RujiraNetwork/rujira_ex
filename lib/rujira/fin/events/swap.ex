defmodule Rujira.Fin.Events.Swap do
  @moduledoc """
  A FIN taker swap event (`wasm-rujira-fin/swap`).

  Emitted once per taker swap by upgraded FIN contracts. `sent` is the amount
  the taker offered, `received` the amount returned after `fee`. `price` is a
  plain `Decimal` rate, quote per base before the fee; unlike the order
  events' `price`, it is not a `Rujira.Fin.Price.t()`.
  """

  alias Rujira.Amount
  alias Rujira.Math

  defstruct owner: nil, side: :base, sent: 0, received: 0, fee: 0, price: Decimal.new(0)

  @type t :: %__MODULE__{
          owner: String.t(),
          side: :base | :quote,
          sent: Amount.t(),
          received: Amount.t(),
          fee: Amount.t(),
          price: Decimal.t()
        }

  @spec new(map()) :: {:ok, t()} | {:error, term()}
  def new(%{
        "owner" => owner,
        "side" => side,
        "sent" => sent,
        "received" => received,
        "fee" => fee,
        "price" => price
      }) do
    with {:ok, sent} <- Amount.new(sent),
         {:ok, received} <- Amount.new(received),
         {:ok, fee} <- Amount.new(fee),
         {:ok, price} <- Math.to_decimal(price) do
      {:ok,
       %__MODULE__{
         owner: owner,
         side: side |> String.downcase() |> String.to_existing_atom(),
         sent: sent,
         received: received,
         fee: fee,
         price: price
       }}
    end
  end

  def new(_), do: {:error, :invalid_attrs}
end
