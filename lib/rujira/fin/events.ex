defmodule Rujira.Fin.Events do
  @moduledoc """
  Parser for FIN protocol wasm events.

  Transforms `%Event{}` into a `%FinEvent{address, data}` envelope.
  Sub-events are pure data constructors that receive a plain attrs map.

  | Event type | Data |
  |---|---|
  | `wasm-rujira-fin/trade` | `Rujira.Fin.Events.Trade` |
  | `wasm-rujira-fin/arb` | `Rujira.Fin.Events.Arb` |
  | `wasm-rujira-fin/arb_lot` | `Rujira.Fin.Events.ArbLot` |
  | `wasm-rujira-fin/order.create` | `Rujira.Fin.Events.OrderCreate` |
  | `wasm-rujira-fin/order.withdraw` | `Rujira.Fin.Events.OrderWithdraw` |
  | `wasm-rujira-fin/order.increase` | `Rujira.Fin.Events.OrderIncrease` |
  | `wasm-rujira-fin/order.retract` | `Rujira.Fin.Events.OrderRetract` |
  | `wasm-rujira-fin/range.create` | `Rujira.Fin.Events.RangeCreate` |
  | `wasm-rujira-fin/range.deposit` | `Rujira.Fin.Events.RangeDeposit` |
  | `wasm-rujira-fin/range.withdraw` | `Rujira.Fin.Events.RangeWithdraw` |
  | `wasm-rujira-fin/range.close` | `Rujira.Fin.Events.RangeClose` |
  | `wasm-rujira-fin/range.claim` | `Rujira.Fin.Events.RangeClaim` |
  | `wasm-rujira-fin/range.transfer` | `Rujira.Fin.Events.RangeTransfer` |
  | `wasm-rujira-fin/range.fee` | `Rujira.Fin.Events.RangeFee` |
  | `wasm-rujira-fin/swap` | `Rujira.Fin.Events.Swap` |

  Any other `wasm-rujira-fin/` action is wrapped unparsed, as the
  `Rujira.Events.Event` itself.

  ## Exact order amounts

  Order events (`OrderCreate`, `OrderIncrease`, `OrderRetract`,
  `OrderWithdraw`) carry their amount twice. The integer field is the
  contract's amount rounded down, exactly as before. The `*_exact` field is the
  unrounded atomic amount the event carries: upgraded contracts emit fractional
  amounts such as `"1000.37"`; historical events carry whole numbers, so it
  equals the integer. The FIN order query is rounded down inside the contract,
  so exact reconciliation of order balances is only possible by summing the
  exact field over events. Both fields are `nil` only when the event's amount
  is empty, as on some historical events. See `order_amount/1`.
  """

  alias Rujira.Events.Event
  alias Rujira.Fin.Events.Arb
  alias Rujira.Fin.Events.ArbLot
  alias Rujira.Fin.Events.Event, as: FinEvent
  alias Rujira.Fin.Events.OrderCreate
  alias Rujira.Fin.Events.OrderIncrease
  alias Rujira.Fin.Events.OrderRetract
  alias Rujira.Fin.Events.OrderWithdraw
  alias Rujira.Fin.Events.RangeClaim
  alias Rujira.Fin.Events.RangeClose
  alias Rujira.Fin.Events.RangeCreate
  alias Rujira.Fin.Events.RangeDeposit
  alias Rujira.Fin.Events.RangeFee
  alias Rujira.Fin.Events.RangeTransfer
  alias Rujira.Fin.Events.RangeWithdraw
  alias Rujira.Fin.Events.Swap
  alias Rujira.Fin.Events.Trade
  alias Rujira.Math

  @spec parse(Event.t()) :: {:ok, FinEvent.t()} | {:error, term()}

  def parse(
        %Event{
          type: "wasm-rujira-fin/" <> action,
          attributes: %{"_contract_address" => address} = attrs
        } = event
      ) do
    case new(action, attrs) do
      {:ok, data} -> {:ok, FinEvent.new(address, data)}
      {:error, _} = err -> err
      :pass -> {:ok, FinEvent.new(address, event)}
    end
  end

  def parse(%Event{} = event), do: {:ok, FinEvent.new(nil, event)}

  @doc """
  Parses an order event amount into `{integer, exact}`: the amount rounded
  down and the unrounded `Decimal` (see "Exact order amounts"). An empty amount
  gives `{nil, nil}`; a negative one `{:error, :invalid_amount}`.
  """
  @spec order_amount(term()) ::
          {:ok, {non_neg_integer(), Decimal.t()} | {nil, nil}} | {:error, term()}
  def order_amount(value) do
    with {:ok, exact} <- Math.to_decimal(value) do
      floored(exact, exact && Math.floor(exact))
    end
  end

  defp floored(nil, nil), do: {:ok, {nil, nil}}
  defp floored(_exact, integer) when integer < 0, do: {:error, :invalid_amount}
  defp floored(exact, integer), do: {:ok, {integer, exact}}

  defp new("trade", attrs), do: Trade.new(attrs)
  defp new("arb", attrs), do: Arb.new(attrs)
  defp new("arb_lot", attrs), do: ArbLot.new(attrs)
  defp new("order.create", attrs), do: OrderCreate.new(attrs)
  defp new("order.withdraw", attrs), do: OrderWithdraw.new(attrs)
  defp new("order.increase", attrs), do: OrderIncrease.new(attrs)
  defp new("order.retract", attrs), do: OrderRetract.new(attrs)
  defp new("range.create", attrs), do: RangeCreate.new(attrs)
  defp new("range.deposit", attrs), do: RangeDeposit.new(attrs)
  defp new("range.withdraw", attrs), do: RangeWithdraw.new(attrs)
  defp new("range.close", attrs), do: RangeClose.new(attrs)
  defp new("range.claim", attrs), do: RangeClaim.new(attrs)
  defp new("range.transfer", attrs), do: RangeTransfer.new(attrs)
  defp new("range.fee", attrs), do: RangeFee.new(attrs)
  defp new("swap", attrs), do: Swap.new(attrs)
  defp new(_, _), do: :pass
end
