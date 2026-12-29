defmodule Rujira.Thorchain.Quote do
  @moduledoc """
  THORChain's quote for a swap: what a swap of an amount would give now, its
  fees, and the memo to send it with.

  Struct, construction, and queries. Use `Rujira.Thorchain` as the public API.

  `expected_amount_out` and the `fees` are in the asset the swap pays out, in
  base units (1e8). `memo` is the memo THORNode wrote for the swap, `nil` when
  the request named no destination. `inbound_address` and `router` are where
  a layer-1 inbound is sent; both are `nil` for a swap that starts on
  THORChain, which is sent as a `MsgDeposit`. `expiry` is when the quote stops
  being good. `warning` and `notes` are THORNode's texts, verbatim.

  ## A quote is for now

  THORNode quotes against recent state only. It answers at its head and for a
  few blocks behind it, and refuses an older height with
  `refusing quote on node with stale state`, which `swap/2` hands back
  unchanged. `height:` is therefore good for pinning a quote to the block
  other reads were made at, not for asking what a swap would have given in the
  past. Like every read here it is cached per block: THORNode's `warning` not
  to cache a quote is about time, and a later block is a new read.
  """

  alias Rujira.Amount
  alias Rujira.Assets.Asset
  alias Rujira.Cache
  alias Rujira.Math
  alias Rujira.Node
  alias Rujira.String
  alias Rujira.Thorchain.Quote.Fees
  alias Thorchain.Types.Query.Stub
  alias Thorchain.Types.QueryQuoteSwapRequest
  alias Thorchain.Types.QueryQuoteSwapResponse

  @typedoc "The node's swap quote protobuf struct, as `new/1` consumes it."
  @type raw :: %QueryQuoteSwapResponse{}

  @typedoc """
  What to quote. `from_asset` and `to_asset` are an `Asset` or an asset id
  (`"ETH.ETH"`), `amount` is in base units (1e8).

  | Key | |
  | --- | --- |
  | `:from_asset`, `:to_asset`, `:amount` | required |
  | `:destination` | where the result goes; without it the quote has no memo |
  | `:refund_address` | where a refund goes |
  | `:streaming_interval`, `:streaming_quantity` | for a streaming swap; a quantity of `0` lets THORNode choose |
  | `:tolerance_bps` | the most the result may fall short of the pool price, in basis points |
  | `:liquidity_tolerance_bps` | the same, measured after fees |
  | `:affiliate`, `:affiliate_bps` | an affiliate and its fee in basis points |
  """
  @type params :: keyword() | map()

  # --- Struct ---

  defstruct expected_amount_out: 0,
            fees: nil,
            memo: nil,
            inbound_address: nil,
            router: nil,
            expiry: nil,
            warning: nil,
            notes: nil,
            dust_threshold: nil,
            recommended_min_amount_in: nil,
            recommended_gas_rate: nil,
            gas_rate_units: nil,
            inbound_confirmation_blocks: 0,
            inbound_confirmation_seconds: 0,
            outbound_delay_blocks: 0,
            outbound_delay_seconds: 0,
            max_streaming_quantity: 0,
            streaming_swap_blocks: 0,
            streaming_swap_seconds: 0,
            total_swap_seconds: 0

  @type t :: %__MODULE__{
          expected_amount_out: Amount.t(),
          fees: Fees.t() | nil,
          memo: String.t() | nil,
          inbound_address: String.t() | nil,
          router: String.t() | nil,
          expiry: DateTime.t() | nil,
          warning: String.t() | nil,
          notes: String.t() | nil,
          dust_threshold: Amount.t() | nil,
          recommended_min_amount_in: Amount.t() | nil,
          recommended_gas_rate: integer() | nil,
          gas_rate_units: String.t() | nil,
          inbound_confirmation_blocks: integer(),
          inbound_confirmation_seconds: integer(),
          outbound_delay_blocks: integer(),
          outbound_delay_seconds: integer(),
          max_streaming_quantity: integer(),
          streaming_swap_blocks: integer(),
          streaming_swap_seconds: integer(),
          total_swap_seconds: integer()
        }

  @optional ~w(destination refund_address streaming_interval streaming_quantity tolerance_bps
               liquidity_tolerance_bps affiliate affiliate_bps)a

  # --- Construction ---

  @spec new(raw()) :: {:ok, t()} | {:error, term()}
  def new(%QueryQuoteSwapResponse{} = quote) do
    with {:ok, expected_amount_out} <- amount(quote.expected_amount_out),
         {:ok, fees} <- Fees.new(quote.fees),
         {:ok, expiry} <- DateTime.from_unix(quote.expiry),
         {:ok, dust_threshold} <- Amount.new(quote.dust_threshold),
         {:ok, recommended_min_amount_in} <- Amount.new(quote.recommended_min_amount_in),
         {:ok, recommended_gas_rate} <- Math.to_integer(quote.recommended_gas_rate) do
      {:ok,
       %__MODULE__{
         expected_amount_out: expected_amount_out,
         fees: fees,
         memo: String.nil_if_empty(quote.memo),
         inbound_address: String.nil_if_empty(quote.inbound_address),
         router: String.nil_if_empty(quote.router),
         expiry: expiry,
         warning: String.nil_if_empty(quote.warning),
         notes: String.nil_if_empty(quote.notes),
         dust_threshold: dust_threshold,
         recommended_min_amount_in: recommended_min_amount_in,
         recommended_gas_rate: recommended_gas_rate,
         gas_rate_units: String.nil_if_empty(quote.gas_rate_units),
         inbound_confirmation_blocks: quote.inbound_confirmation_blocks,
         inbound_confirmation_seconds: quote.inbound_confirmation_seconds,
         outbound_delay_blocks: quote.outbound_delay_blocks,
         outbound_delay_seconds: quote.outbound_delay_seconds,
         max_streaming_quantity: quote.max_streaming_quantity,
         streaming_swap_blocks: quote.streaming_swap_blocks,
         streaming_swap_seconds: quote.streaming_swap_seconds,
         total_swap_seconds: quote.total_swap_seconds
       }}
    else
      {:error, :invalid_unix_time} -> {:error, :invalid_time}
      {:error, _} = error -> error
    end
  end

  def new(_), do: {:error, :invalid_attrs}

  # --- Queries ---

  @doc """
  THORChain's quote for the swap `params` describes, cached per `Rujira.Cache`
  and read at `opts[:height]` or, without one, at the head.

      Rujira.Thorchain.Quote.swap(
        from_asset: "ETH.ETH",
        to_asset: "THOR.RUNE",
        amount: 100_000_000,
        destination: "thor1..."
      )

  Params that do not name two assets and a whole amount are
  `{:error, :invalid_attrs}` and never reach the node. A swap THORNode will
  not quote - an amount under the dust threshold, a pool that does not exist,
  a chain whose trading is halted, a height too far back - is the node's own
  error, handed back unchanged.
  """
  @spec swap(params(), Node.opts()) :: {:ok, t()} | {:error, term()}
  def swap(params, opts \\ []) do
    with {:ok, request} <- request(params),
         {:ok, opts} <- Cache.pin(opts) do
      Cache.fetch({__MODULE__, :swap, [request]}, [:per_block], opts, fn _height ->
        fetch(request, opts)
      end)
    end
  end

  # --- Private ---

  defp fetch(request, opts) do
    with {:ok, %QueryQuoteSwapResponse{} = quote} <-
           Node.query(&Stub.quote_swap/3, request, opts) do
      new(quote)
    end
  end

  defp request(params) when is_list(params) or (is_map(params) and not is_struct(params)) do
    params = Map.new(params)

    with {:ok, from_asset} <- asset_id(Map.get(params, :from_asset)),
         {:ok, to_asset} <- asset_id(Map.get(params, :to_asset)),
         {:ok, amount} <- whole(Map.get(params, :amount)),
         {:ok, optional} <- Rujira.Enum.reduce_while_ok(@optional, &optional(params, &1)) do
      {:ok,
       struct(
         %QueryQuoteSwapRequest{from_asset: from_asset, to_asset: to_asset, amount: amount},
         optional
       )}
    end
  end

  defp request(_params), do: {:error, :invalid_attrs}

  defp asset_id(%Asset{id: id}) when is_binary(id) and id != "", do: {:ok, id}
  defp asset_id(id) when is_binary(id) and id != "", do: {:ok, id}
  defp asset_id(_asset), do: {:error, :invalid_attrs}

  defp whole(amount) when is_integer(amount) and amount >= 0, do: {:ok, Integer.to_string(amount)}
  defp whole(_amount), do: {:error, :invalid_attrs}

  # The request's optional fields are strings on the wire; an absent one is
  # left out, so THORNode sees it as not given.
  defp optional(params, key) do
    case Map.get(params, key) do
      nil -> :skip
      value when is_binary(value) -> {:ok, {key, value}}
      value when is_integer(value) and value >= 0 -> {:ok, {key, Integer.to_string(value)}}
      _ -> {:error, :invalid_attrs}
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
