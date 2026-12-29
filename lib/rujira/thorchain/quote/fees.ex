defmodule Rujira.Thorchain.Quote.Fees do
  @moduledoc """
  The fees of a swap quote, all in `asset` - the asset the swap pays out - and
  in base units (1e8).

  `liquidity` is the pools' fee, `outbound` the fee of the outbound
  transaction and `affiliate` the affiliate's cut; `total` is their sum.
  `slippage_bps` is the price impact and `total_bps` all fees, in basis points
  of the amount out.
  """

  alias Rujira.Amount
  alias Rujira.Assets
  alias Rujira.Assets.Asset
  alias Thorchain.Types.QuoteFees

  @typedoc "The node's quote fees protobuf struct, as `new/1` consumes it."
  @type raw :: %QuoteFees{}

  # --- Struct ---

  defstruct asset: nil,
            affiliate: 0,
            outbound: 0,
            liquidity: 0,
            total: 0,
            slippage_bps: 0,
            total_bps: 0

  @type t :: %__MODULE__{
          asset: Asset.t() | nil,
          affiliate: Amount.t(),
          outbound: Amount.t(),
          liquidity: Amount.t(),
          total: Amount.t(),
          slippage_bps: integer(),
          total_bps: integer()
        }

  # --- Construction ---

  @spec new(raw()) :: {:ok, t()} | {:error, term()}
  def new(%QuoteFees{asset: asset} = fees) when is_binary(asset) and asset != "" do
    with {:ok, affiliate} <- optional(fees.affiliate),
         {:ok, outbound} <- optional(fees.outbound),
         {:ok, liquidity} <- amount(fees.liquidity),
         {:ok, total} <- amount(fees.total) do
      {:ok,
       %__MODULE__{
         asset: Assets.from_string(asset),
         affiliate: affiliate,
         outbound: outbound,
         liquidity: liquidity,
         total: total,
         slippage_bps: fees.slippage_bps,
         total_bps: fees.total_bps
       }}
    end
  end

  def new(_), do: {:error, :invalid_attrs}

  # A required amount: an empty one is an error, never nil.
  defp amount(value) do
    case Amount.new(value) do
      {:ok, nil} -> {:error, :invalid_amount}
      other -> other
    end
  end

  # THORNode leaves these two out of a quote that has none: no fee is zero.
  defp optional(value) do
    case Amount.new(value) do
      {:ok, nil} -> {:ok, 0}
      other -> other
    end
  end
end
