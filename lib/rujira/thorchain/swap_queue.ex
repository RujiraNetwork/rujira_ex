defmodule Rujira.Thorchain.SwapQueue do
  @moduledoc """
  A swap waiting in THORChain's swap queue: a market swap still streaming, or
  a limit swap not yet filled.

  Struct, construction, and queries. Use `Rujira.Thorchain` as the public API.

  `tx_id` is the swap's inbound and its `id`. `coin` is what was sent in,
  `target_asset` what it is to become, and `trade_target` the least of the
  target asset it must give, in base units (1e8) and `0` for none. `from` is
  the sender and `destination` where the result goes. `memo` is the inbound's
  memo, verbatim.

  `type` is `:market` or `:limit`. `stream_quantity` and `stream_interval` are
  what the swap asked for; `state` is how far it has got - see
  `Rujira.Thorchain.SwapQueue.State`. A swap of an older THORNode version
  carries no state, and `state` is then `nil`.

  `affiliate_address`, `aggregator` and `aggregator_target_address` are `nil`
  when the swap names none, and `aggregator_target_limit` when it sets none.

  On mainnet the queue is long - over a thousand entries, nearly all of them
  limit swaps - and `list/1` reads it whole.
  """

  alias Rujira.Amount
  alias Rujira.Assets
  alias Rujira.Assets.Asset
  alias Rujira.Cache
  alias Rujira.Coin
  alias Rujira.Node
  alias Rujira.String
  alias Rujira.Thorchain.SwapQueue.State
  alias Thorchain.Common.Asset, as: CommonAsset
  alias Thorchain.Common.Coin, as: CommonCoin
  alias Thorchain.Common.Tx
  alias Thorchain.Types.MsgSwap
  alias Thorchain.Types.Query.Stub
  alias Thorchain.Types.QuerySwapQueueRequest
  alias Thorchain.Types.QuerySwapQueueResponse

  @typedoc "The node's queued swap protobuf struct, as `new/1` consumes it."
  @type raw :: %MsgSwap{}

  # --- Struct ---

  defstruct id: nil,
            tx_id: nil,
            index: 0,
            type: :market,
            version: :v1,
            from: nil,
            coin: nil,
            target_asset: nil,
            destination: nil,
            trade_target: 0,
            memo: nil,
            affiliate_address: nil,
            affiliate_basis_points: 0,
            aggregator: nil,
            aggregator_target_address: nil,
            aggregator_target_limit: nil,
            stream_quantity: 0,
            stream_interval: 0,
            initial_block_height: 0,
            state: nil

  @type t :: %__MODULE__{
          id: String.t() | nil,
          tx_id: String.t() | nil,
          index: non_neg_integer(),
          type: :market | :limit,
          version: :v1 | :v2,
          from: String.t() | nil,
          coin: Coin.t() | nil,
          target_asset: Asset.t() | nil,
          destination: String.t() | nil,
          trade_target: Amount.t(),
          memo: String.t() | nil,
          affiliate_address: String.t() | nil,
          affiliate_basis_points: Amount.t(),
          aggregator: String.t() | nil,
          aggregator_target_address: String.t() | nil,
          aggregator_target_limit: Amount.t() | nil,
          stream_quantity: non_neg_integer(),
          stream_interval: non_neg_integer(),
          initial_block_height: integer(),
          state: State.t() | nil
        }

  # --- Construction ---

  @spec new(raw()) :: {:ok, t()} | {:error, term()}
  def new(%MsgSwap{tx: %Tx{id: tx_id, coins: [%CommonCoin{} = coin]} = tx} = swap)
      when is_binary(tx_id) and swap.swap_type in [:market, :limit] and
             swap.version in [:v1, :v2] do
    with {:ok, coin} <- coin(coin),
         {:ok, target_asset} <- asset(swap.target_asset),
         {:ok, trade_target} <- amount(swap.trade_target),
         {:ok, affiliate_basis_points} <- amount(swap.affiliate_basis_points),
         {:ok, aggregator_target_limit} <- Amount.new(swap.aggregator_target_limit),
         {:ok, state} <- state(swap.state) do
      {:ok,
       %__MODULE__{
         id: tx_id,
         tx_id: tx_id,
         index: swap.index,
         type: swap.swap_type,
         version: swap.version,
         from: tx.from_address,
         coin: coin,
         target_asset: target_asset,
         destination: swap.destination,
         trade_target: trade_target,
         memo: String.nil_if_empty(tx.memo),
         affiliate_address: String.nil_if_empty(swap.affiliate_address),
         affiliate_basis_points: affiliate_basis_points,
         aggregator: String.nil_if_empty(swap.aggregator),
         aggregator_target_address: String.nil_if_empty(swap.aggregator_target_address),
         aggregator_target_limit: aggregator_target_limit,
         stream_quantity: swap.stream_quantity,
         stream_interval: swap.stream_interval,
         initial_block_height: swap.initial_block_height,
         state: state
       }}
    end
  end

  def new(_), do: {:error, :invalid_attrs}

  # --- Queries ---

  @doc "Every swap in the swap queue, cached per `Rujira.Cache`."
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
    with {:ok, %QuerySwapQueueResponse{swap_queue: swaps}} <-
           Node.query(&Stub.swap_queue/3, %QuerySwapQueueRequest{}, opts) do
      Rujira.Enum.reduce_while_ok(swaps, &new/1)
    end
  end

  defp state(nil), do: {:ok, nil}
  defp state(state), do: State.new(state)

  defp coin(%CommonCoin{asset: asset, amount: amount}) do
    with {:ok, asset} <- asset(asset),
         {:ok, amount} <- amount(amount) do
      {:ok, Coin.new(asset, amount)}
    end
  end

  # The asset id of a `common.Asset`: its chain and symbol, joined by the
  # delimiter of the one flag that is set.
  defp asset(%CommonAsset{chain: chain, symbol: symbol} = asset)
       when is_binary(chain) and chain != "" and is_binary(symbol) and symbol != "" do
    with {:ok, delimiter} <- delimiter(asset.secured, asset.synth, asset.trade) do
      {:ok, Assets.from_string(chain <> delimiter <> symbol)}
    end
  end

  defp asset(_asset), do: {:error, :invalid_attrs}

  defp delimiter(false, false, false), do: {:ok, "."}
  defp delimiter(true, false, false), do: {:ok, "-"}
  defp delimiter(false, true, false), do: {:ok, "/"}
  defp delimiter(false, false, true), do: {:ok, "~"}
  defp delimiter(_secured, _synth, _trade), do: {:error, :invalid_attrs}

  # A required amount: an empty one is an error, never nil.
  defp amount(value) do
    case Amount.new(value) do
      {:ok, nil} -> {:error, :invalid_amount}
      other -> other
    end
  end
end
