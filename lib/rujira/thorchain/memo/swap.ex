defmodule Rujira.Thorchain.Memo.Swap do
  @moduledoc """
  A THORChain swap memo as typed values:

      =:ASSET:DESTINATION:LIMIT[/INTERVAL/QUANTITY][:AFFILIATE:BPS]

  Built into a string by `Rujira.Thorchain.Memo.build_swap/1` and read back by
  `Rujira.Thorchain.Memo.parse_swap/1`, which document the grammar.

  | Field           | Memo part     | Value                                                         |
  | --------------- | ------------- | ------------------------------------------------------------- |
  | `asset`         | `ASSET`       | the asset to receive, as `Rujira.Assets` names it             |
  | `destination`   | `DESTINATION` | the address that receives it, on the asset's chain            |
  | `limit`         | `LIMIT`       | the least to receive, in base units; `0` sets no limit        |
  | `interval`      | `INTERVAL`    | blocks between the sub-swaps of a streaming swap, or `nil`    |
  | `quantity`      | `QUANTITY`    | how many sub-swaps; `0` lets THORChain choose, or `nil`       |
  | `affiliate`     | `AFFILIATE`   | the affiliate's THOR address or THORName, or `nil`            |
  | `affiliate_bps` | `BPS`         | the affiliate's fee in basis points, or `nil`                 |

  `interval` and `quantity` are set together or not at all, and so are
  `affiliate` and `affiliate_bps`.
  """

  alias Rujira.Assets.Asset

  # --- Struct ---

  defstruct asset: nil,
            destination: nil,
            limit: 0,
            interval: nil,
            quantity: nil,
            affiliate: nil,
            affiliate_bps: nil

  @type t :: %__MODULE__{
          asset: Asset.t() | nil,
          destination: String.t() | nil,
          limit: non_neg_integer(),
          interval: non_neg_integer() | nil,
          quantity: non_neg_integer() | nil,
          affiliate: String.t() | nil,
          affiliate_bps: non_neg_integer() | nil
        }

  @typedoc """
  The optional parts of a swap: `streaming: {interval, quantity}` and
  `affiliate: {address_or_name, bps}`.
  """
  @type opts :: [
          streaming: {non_neg_integer(), non_neg_integer()},
          affiliate: {String.t(), non_neg_integer()}
        ]

  # --- Construction ---

  @doc """
  A swap to `asset`, delivered to `destination`, returning at least `limit`
  base units.

  The values are not checked here: `Rujira.Thorchain.Memo.build_swap/1` checks
  every one of them when it writes the memo, and is the only way to a string.

      iex> asset = Rujira.Assets.from_string("BTC-BTC")
      iex> swap = Rujira.Thorchain.Memo.Swap.new(asset, "thor1dest", 1_000, streaming: {1, 0})
      iex> {swap.limit, swap.interval, swap.quantity, swap.affiliate}
      {1000, 1, 0, nil}
  """
  @spec new(Asset.t(), String.t(), non_neg_integer(), opts()) :: t()
  def new(asset, destination, limit, opts \\ []) do
    {interval, quantity} = Keyword.get(opts, :streaming, {nil, nil})
    {affiliate, affiliate_bps} = Keyword.get(opts, :affiliate, {nil, nil})

    %__MODULE__{
      asset: asset,
      destination: destination,
      limit: limit,
      interval: interval,
      quantity: quantity,
      affiliate: affiliate,
      affiliate_bps: affiliate_bps
    }
  end
end
