defmodule Rujira.ThorchainSwap.PairPricing do
  @moduledoc """
  What a rujira-thorchain-swap strategy charges on one pair of assets.

  From v1.5.0 a strategy can price a pair apart from its global config.
  `reserve_fee` and `spread_bps` are the values in force for the pair, and
  `reserve_fee_override` and `spread_bps_override` the pair's own settings:
  `nil` where the pair inherits the strategy's `reserve_fee` or `spread_bps`.

  A pair has no direction. The contract answers with its two denoms in
  alphabetical order whichever way round they are asked for, so `asset_a` and
  `asset_b` may be swapped from the arguments.

  Struct, construction, and queries. Use `Rujira.ThorchainSwap` as the public API.
  """

  alias Rujira.Assets
  alias Rujira.Assets.Asset
  alias Rujira.Cache
  alias Rujira.Contracts
  alias Rujira.Math
  alias Rujira.Node

  # --- Struct ---

  defstruct address: nil,
            asset_a: nil,
            asset_b: nil,
            reserve_fee: Decimal.new(0),
            spread_bps: 0,
            reserve_fee_override: nil,
            spread_bps_override: nil

  @type t :: %__MODULE__{
          address: String.t() | nil,
          asset_a: Asset.t() | nil,
          asset_b: Asset.t() | nil,
          reserve_fee: Decimal.t(),
          spread_bps: non_neg_integer(),
          reserve_fee_override: Decimal.t() | nil,
          spread_bps_override: non_neg_integer() | nil
        }

  # --- Construction ---

  @spec new(String.t(), map()) :: {:ok, t()} | {:error, term()}
  def new(address, %{
        "denom_a" => denom_a,
        "denom_b" => denom_b,
        "reserve_fee" => reserve_fee,
        "spread_bps" => spread_bps,
        "overrides" => %{
          "reserve_fee" => reserve_fee_override,
          "spread_bps" => spread_bps_override
        }
      }) do
    with {:ok, asset_a} <- Assets.from_denom(denom_a),
         {:ok, asset_b} <- Assets.from_denom(denom_b),
         {:ok, reserve_fee} <- Math.to_decimal(reserve_fee),
         {:ok, spread_bps} <- Math.to_integer(spread_bps),
         {:ok, reserve_fee_override} <- Math.to_decimal(reserve_fee_override),
         {:ok, spread_bps_override} <- Math.to_integer(spread_bps_override) do
      {:ok,
       %__MODULE__{
         address: address,
         asset_a: asset_a,
         asset_b: asset_b,
         reserve_fee: reserve_fee,
         spread_bps: spread_bps,
         reserve_fee_override: reserve_fee_override,
         spread_bps_override: spread_bps_override
       }}
    end
  end

  def new(_, _), do: {:error, :invalid_attrs}

  # --- Queries ---

  @doc """
  What the strategy at `address` charges between `asset_a` and `asset_b`, in
  either order.

  Cached per `Rujira.Cache`, resolved at `opts[:height]` or the head. A
  strategy before v1.5.0 does not know the query, and its error is returned
  unchanged.
  """
  @spec query(String.t(), Asset.t(), Asset.t(), Node.opts()) :: {:ok, t()} | {:error, term()}
  def query(address, %Asset{} = asset_a, %Asset{} = asset_b, opts \\ []) do
    with {:ok, opts} <- Cache.pin(opts),
         {:ok, denom_a} <- Assets.to_native(asset_a),
         {:ok, denom_b} <- Assets.to_native(asset_b),
         [denom_a, denom_b] = Enum.sort([denom_a, denom_b]),
         {:ok, res} <-
           Cache.fetch(
             {__MODULE__, :query, [address, denom_a, denom_b]},
             [{:contract, address}],
             opts,
             fn _height -> fetch(address, denom_a, denom_b, opts) end
           ) do
      new(address, res)
    end
  end

  # --- Private ---

  defp fetch(address, denom_a, denom_b, opts) do
    Contracts.query_state_smart(
      address,
      %{pair_pricing: %{denom_a: denom_a, denom_b: denom_b}},
      opts
    )
  end
end
