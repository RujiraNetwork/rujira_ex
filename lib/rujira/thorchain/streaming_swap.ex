defmodule Rujira.Thorchain.StreamingSwap do
  @moduledoc """
  A streaming swap in progress.

  Struct, construction, and queries. Use `Rujira.Thorchain` as the public API.

  `tx_id` is the swap's inbound and its `id`. `quantity` is the number of
  sub-swaps the swap is split into, `interval` the blocks between two of them
  and `count` how many were attempted so far. `initial_height` is the height
  the swap entered the queue and `last_height` that of its last sub-swap.

  The amounts are in base units (1e8):

  | Field | Node field | Meaning |
  | --- | --- | --- |
  | `deposit` | `deposit` | the whole amount of `source_asset` put up |
  | `in_amount` | `in` | how much of it was swapped so far |
  | `out_amount` | `out` | what that gave so far, in `target_asset` |
  | `trade_target` | `trade_target` | the least of `target_asset` the whole swap must give; `0` for none |

  The node's fields are `in` and `out`; `in` is a reserved word in Elixir,
  hence the field names.

  `failed_swaps` are the indexes, from `0`, of the sub-swaps that failed and
  `failed_swap_reasons` THORNode's messages for them, verbatim.
  """

  alias Rujira.Amount
  alias Rujira.Assets
  alias Rujira.Assets.Asset
  alias Rujira.Cache
  alias Rujira.Node
  alias Thorchain.Types.Query.Stub
  alias Thorchain.Types.QueryStreamingSwapResponse
  alias Thorchain.Types.QueryStreamingSwapsRequest
  alias Thorchain.Types.QueryStreamingSwapsResponse

  @typedoc "The node's streaming swap protobuf struct, as `new/1` consumes it."
  @type raw :: %QueryStreamingSwapResponse{}

  # --- Struct ---

  defstruct id: nil,
            tx_id: nil,
            source_asset: nil,
            target_asset: nil,
            destination: nil,
            interval: 0,
            quantity: 0,
            count: 0,
            initial_height: 0,
            last_height: 0,
            deposit: 0,
            in_amount: 0,
            out_amount: 0,
            trade_target: 0,
            failed_swaps: [],
            failed_swap_reasons: []

  @type t :: %__MODULE__{
          id: String.t() | nil,
          tx_id: String.t() | nil,
          source_asset: Asset.t() | nil,
          target_asset: Asset.t() | nil,
          destination: String.t() | nil,
          interval: integer(),
          quantity: integer(),
          count: integer(),
          initial_height: integer(),
          last_height: integer(),
          deposit: Amount.t(),
          in_amount: Amount.t(),
          out_amount: Amount.t(),
          trade_target: Amount.t(),
          failed_swaps: [integer()],
          failed_swap_reasons: [String.t()]
        }

  # --- Construction ---

  @spec new(raw()) :: {:ok, t()} | {:error, term()}
  def new(
        %QueryStreamingSwapResponse{tx_id: tx_id, source_asset: source, target_asset: target} =
          swap
      )
      when is_binary(tx_id) and is_binary(source) and is_binary(target) do
    with {:ok, deposit} <- amount(swap.deposit),
         {:ok, in_amount} <- amount(swap.in),
         {:ok, out_amount} <- amount(swap.out),
         {:ok, trade_target} <- amount(swap.trade_target) do
      {:ok,
       %__MODULE__{
         id: tx_id,
         tx_id: tx_id,
         source_asset: Assets.from_string(source),
         target_asset: Assets.from_string(target),
         destination: swap.destination,
         interval: swap.interval,
         quantity: swap.quantity,
         count: swap.count,
         initial_height: swap.initial_height,
         last_height: swap.last_height,
         deposit: deposit,
         in_amount: in_amount,
         out_amount: out_amount,
         trade_target: trade_target,
         failed_swaps: swap.failed_swaps,
         failed_swap_reasons: swap.failed_swap_reasons
       }}
    end
  end

  def new(_), do: {:error, :invalid_attrs}

  # --- Queries ---

  @doc "Every streaming swap in progress, cached per `Rujira.Cache`."
  @spec list() :: {:ok, [t()]} | {:error, term()}
  def list, do: list([])

  @doc "As `list/0`, read at `opts[:height]` or, without one, at the head."
  @spec list(Node.opts()) :: {:ok, [t()]} | {:error, term()}
  def list(opts) do
    with {:ok, opts} <- Cache.pin(opts) do
      Cache.fetch({__MODULE__, :list, []}, [:per_block], opts, fn _height -> fetch(opts) end)
    end
  end

  # --- Private ---

  defp fetch(opts) do
    with {:ok, %QueryStreamingSwapsResponse{streaming_swaps: swaps}} <-
           Node.query(&Stub.streaming_swaps/3, %QueryStreamingSwapsRequest{}, opts) do
      Rujira.Enum.reduce_while_ok(swaps, &new/1)
    end
  end

  # A required amount: an empty one is an error, never nil.
  defp amount(value) do
    case Amount.new(value) do
      {:ok, nil} -> {:error, :invalid_amount}
      other -> other
    end
  end
end
