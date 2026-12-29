defmodule Rujira.Ghost.Credit.LiquidateMsg.Repay do
  @moduledoc """
  A liquidation step that repays the whole account balance of one asset
  (`LiquidateMsg::Repay`).

  One shape since credit v1.0.0:

  | Shape | Upstream                            | Wire                    |
  | ----- | ----------------------------------- | ----------------------- |
  | R1    | credit v1.0.0 (`355aafa`) and later | `{"repay": denom}`      |
  """

  alias Rujira.Assets
  alias Rujira.Assets.Asset
  alias Rujira.Node

  # --- Struct ---

  defstruct asset: nil

  @type t :: %__MODULE__{asset: Asset.t() | nil}

  # --- Construction ---

  @doc """
  Builds the step from the variant's denom - it carries nothing else.

  The denom is named with `Rujira.Assets.from_denom/2`, which reads a
  token-factory (`x/…`) denom's metadata from the node. `opts` is passed to it,
  so `metadata: false` builds the step without a read - what a caller writing a
  step for `to_msg/1` wants, where only the denom matters.
  """
  @spec new(String.t(), Node.opts()) :: {:ok, t()} | {:error, term()}
  def new(denom, opts \\ [])

  def new(denom, opts) when is_binary(denom) do
    with {:ok, asset} <- Assets.from_denom(denom, opts) do
      {:ok, %__MODULE__{asset: asset}}
    end
  end

  def new(_, _), do: {:error, :invalid_attrs}

  # --- Wire ---

  @doc """
  The step as the contract takes it: `%{"repay" => denom}`, the inverse of
  `new/2`.

  The denom is the asset's bank denom, so a step whose asset has none - a
  layer-1 asset on another chain, a synth, a trade asset - is
  `{:error, :no_native_denom}`, and a step with no asset
  `{:error, :invalid_attrs}`.
  """
  @spec to_msg(t()) :: {:ok, map()} | {:error, term()}
  def to_msg(%__MODULE__{asset: %Asset{} = asset}) do
    with {:ok, denom} <- Assets.to_native(asset), do: {:ok, %{"repay" => denom}}
  end

  def to_msg(_), do: {:error, :invalid_attrs}
end
