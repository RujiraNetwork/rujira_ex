defmodule Rujira.Thorchain.SecuredAsset do
  @moduledoc """
  A secured asset's supply and the layer-1 funds behind it.

  Struct, construction, and queries. Use `Rujira.Thorchain` as the public API.

  `supply` is the secured asset issued on THORChain (`BTC-BTC`) and `depth` the
  layer-1 asset the network holds for it, both in base units (1e8).
  """

  alias Rujira.Amount
  alias Rujira.Assets
  alias Rujira.Assets.Asset
  alias Rujira.Cache
  alias Rujira.Node
  alias Thorchain.Types.Query.Stub
  alias Thorchain.Types.QuerySecuredAssetResponse
  alias Thorchain.Types.QuerySecuredAssetsRequest
  alias Thorchain.Types.QuerySecuredAssetsResponse

  @typedoc "The node's secured asset protobuf struct, as `new/1` consumes it."
  @type raw :: %QuerySecuredAssetResponse{}

  # --- Struct ---

  defstruct id: nil, asset: nil, supply: 0, depth: 0

  @type t :: %__MODULE__{
          id: String.t() | nil,
          asset: Asset.t() | nil,
          supply: Amount.t(),
          depth: Amount.t()
        }

  # --- Construction ---

  @spec new(raw()) :: {:ok, t()} | {:error, term()}
  def new(%QuerySecuredAssetResponse{asset: asset} = secured) when is_binary(asset) do
    with {:ok, supply} <- amount(secured.supply),
         {:ok, depth} <- amount(secured.depth) do
      {:ok,
       %__MODULE__{id: asset, asset: Assets.from_string(asset), supply: supply, depth: depth}}
    end
  end

  def new(_), do: {:error, :invalid_attrs}

  # --- Queries ---

  @doc "Every secured asset, cached per `Rujira.Cache`."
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
  The secured asset with the id `asset` (`BTC-BTC`), from `list/1`;
  `{:error, :not_found}` when there is none.
  """
  @spec from_id(String.t(), Node.opts()) :: {:ok, t()} | {:error, term()}
  def from_id(asset, opts \\ []) do
    with {:ok, assets} <- list(opts) do
      case Enum.find(assets, &(&1.id == asset)) do
        nil -> {:error, :not_found}
        secured -> {:ok, secured}
      end
    end
  end

  # --- Private ---

  defp fetch(opts) do
    with {:ok, %QuerySecuredAssetsResponse{assets: assets}} <-
           Node.query(&Stub.secured_assets/3, %QuerySecuredAssetsRequest{}, opts) do
      Rujira.Enum.reduce_while_ok(assets, &new/1)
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
