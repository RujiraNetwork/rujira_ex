defmodule Rujira.Ghost.Credit.LiquidateMsg do
  @moduledoc """
  One step of a liquidation route (`LiquidateMsg`).

  The contract's enum has two variants, each its own struct:
  `Rujira.Ghost.Credit.LiquidateMsg.Repay` and
  `Rujira.Ghost.Credit.LiquidateMsg.Execute`. A variant this library does not
  know is `{:error, :invalid_attrs}` - never a dropped or placeholder step.

  `new/2` reads a step, as an owner's liquidation preferences store it;
  `to_msg/1` writes one, for the route of a `liquidate` message - see
  `Rujira.Ghost.Credit.liquidate/2`.

  The variants have not changed since credit v1.0.0:

  | Shape | Upstream                            | Variants             |
  | ----- | ----------------------------------- | -------------------- |
  | L1    | credit v1.0.0 (`355aafa`) and later | `repay`, `execute`   |
  """

  alias Rujira.Ghost.Credit.LiquidateMsg.Execute
  alias Rujira.Ghost.Credit.LiquidateMsg.Repay
  alias Rujira.Node

  @type t :: Repay.t() | Execute.t()

  @doc """
  Decodes one step from its wire form.

  A step's denoms are named with `Rujira.Assets.from_denom/2`, which reads a
  token-factory (`x/…`) denom's metadata from the node; `opts` is passed to it,
  so `metadata: false` decodes without a read.
  """
  @spec new(map(), Node.opts()) :: {:ok, t()} | {:error, term()}
  def new(attrs, opts \\ [])
  def new(%{"repay" => denom}, opts), do: Repay.new(denom, opts)
  def new(%{"execute" => attrs}, opts), do: Execute.new(attrs, opts)
  def new(_, _), do: {:error, :invalid_attrs}

  @doc """
  One step as the contract takes it - the inverse of `new/2`, so a step read
  from an owner's liquidation preferences writes back to what the contract
  stored:

      %{"repay" => denom}
      %{"execute" => %{"contract_addr" => contract, "msg" => base64, "funds" => [%{"denom" => denom, "amount" => "1000"}]}}

  Anything that is not a step is `{:error, :invalid_attrs}`. See
  `Rujira.Ghost.Credit.liquidate/2` for the whole message.
  """
  @spec to_msg(t()) :: {:ok, map()} | {:error, term()}
  def to_msg(%Repay{} = step), do: Repay.to_msg(step)
  def to_msg(%Execute{} = step), do: Execute.to_msg(step)
  def to_msg(_), do: {:error, :invalid_attrs}
end
