defmodule Rujira.Thorchain.Oracle do
  @moduledoc """
  A price of THORChain's enshrined oracle.

  Struct, construction, and queries. Use `Rujira.Thorchain` as the public API.

  The oracle prices a symbol (`BTC`, `RUNE`, `USDC`) in USD. A price read from
  the node has that symbol as its `id` and `ticker`, and no `asset`: the oracle
  does not say which asset a symbol stands for. `Rujira.Fin.Pair` builds the
  same struct without a price for the oracles a pair names in its
  configuration, where `asset` is set for one named by chain and symbol.

  `price` is the node's decimal string as a `Decimal`, unrounded.
  """

  alias Rujira.Assets.Asset
  alias Rujira.Cache
  alias Rujira.Math
  alias Rujira.Node
  alias Thorchain.Types.OraclePrice
  alias Thorchain.Types.Query.Stub
  alias Thorchain.Types.QueryOraclePriceRequest
  alias Thorchain.Types.QueryOraclePriceResponse
  alias Thorchain.Types.QueryOraclePricesRequest
  alias Thorchain.Types.QueryOraclePricesResponse

  @typedoc "The node's oracle price protobuf struct, as `new/1` consumes it."
  @type raw :: %OraclePrice{}

  # --- Struct ---

  defstruct id: nil, asset: nil, ticker: nil, price: nil

  @type t :: %__MODULE__{
          id: String.t(),
          asset: Asset.t() | nil,
          ticker: String.t(),
          price: Decimal.t() | nil
        }

  # --- Construction ---

  @spec new(raw()) :: {:ok, t()} | {:error, term()}
  def new(%OraclePrice{symbol: symbol, price: price}) when is_binary(symbol) and symbol != "" do
    with {:ok, price} <- price(price) do
      {:ok, %__MODULE__{id: symbol, ticker: symbol, asset: nil, price: price}}
    end
  end

  def new(_), do: {:error, :invalid_attrs}

  # --- Queries ---

  @doc "Every price of the enshrined oracle, cached per `Rujira.Cache`."
  @spec list() :: {:ok, [t()]} | {:error, term()}
  def list, do: list([])

  @doc "As `list/0`, read at `opts[:height]` or, without one, at the head."
  @spec list(Node.opts()) :: {:ok, [t()]} | {:error, term()}
  def list(opts) do
    with {:ok, opts} <- Cache.pin(opts) do
      Cache.fetch({__MODULE__, :list, []}, [:per_block], opts, fn _height -> fetch(opts) end)
    end
  end

  @doc """
  The oracle's price of `symbol` (`"BTC"`), cached per `Rujira.Cache` and read
  at `opts[:height]` or, without one, at the head.

  A symbol the oracle does not price is `{:error, :not_found}`; any other node
  error is handed back unchanged.
  """
  @spec get(String.t(), Node.opts()) :: {:ok, t()} | {:error, term()}
  def get(symbol, opts \\ [])

  def get(symbol, opts) when is_binary(symbol) do
    with {:ok, opts} <- Cache.pin(opts) do
      Cache.fetch({__MODULE__, :get, [symbol]}, [:per_block], opts, fn _height ->
        fetch(symbol, opts)
      end)
    end
  end

  def get(_symbol, _opts), do: {:error, :invalid_id}

  # --- Private ---

  defp fetch(opts) do
    with {:ok, %QueryOraclePricesResponse{prices: prices}} <-
           Node.query(&Stub.oracle_prices/3, %QueryOraclePricesRequest{}, opts) do
      Rujira.Enum.reduce_while_ok(prices, &new/1)
    end
  end

  defp fetch(symbol, opts) do
    case Node.query(&Stub.oracle_price/3, %QueryOraclePriceRequest{symbol: symbol}, opts) do
      {:ok, %QueryOraclePriceResponse{price: %OraclePrice{} = price}} -> new(price)
      {:ok, %QueryOraclePriceResponse{}} -> {:error, :not_found}
      {:error, error} -> {:error, not_found(error)}
    end
  end

  # THORNode answers an unknown symbol with InvalidArgument and this message.
  defp not_found(%GRPC.RPCError{message: message} = error) when is_binary(message),
    do: not_found(String.contains?(message, "Price not found"), error)

  defp not_found(error), do: error

  defp not_found(true, _error), do: :not_found
  defp not_found(false, error), do: error

  # A required price: an empty one is an error, never nil.
  defp price(value) do
    case Math.to_decimal(value) do
      {:ok, nil} -> {:error, :invalid_decimal}
      other -> other
    end
  end
end
