defmodule Rujira.Brune.State do
  @moduledoc """
  Live state of a rujira-brune pool: minted supply, the aggregated node set,
  and pending/collected revenue.

  Struct, construction, and queries. Use `Rujira.Brune` as the public API.
  """

  alias Rujira.Amount
  alias Rujira.Brune.Node
  alias Rujira.Brune.Pool
  alias Rujira.Cache
  alias Rujira.Contracts
  alias Rujira.Math

  defmodule Nodes do
    @moduledoc "Aggregate bond, weight and capacity across a pool's node set."
    defstruct bond: 0, weight: Decimal.new(0), capacity: 0, nodes: []

    @type t :: %__MODULE__{
            bond: Rujira.Amount.t(),
            weight: Decimal.t(),
            capacity: Rujira.Amount.t(),
            nodes: [Node.t()]
          }
  end

  defmodule Revenue do
    @moduledoc """
    Revenue the pool holds for its staking contract.

    `pending` is everything not yet paid out. `due` is the part of it already
    accrued, payable as soon as the pool's liquid surplus permits. `due` is
    `nil` before v3.3.0, which does not serve it.

    v3.3.0 also changed the RUNE the pool reserves from its bids: the surplus
    alone, where earlier versions reserved the larger of `pending` and the
    surplus. A `nil` `due` therefore tells the two rules apart at any height.
    """
    defstruct pending: 0, due: nil, fee_rate: Decimal.new(0), timestamp: nil

    @type t :: %__MODULE__{
            pending: Rujira.Amount.t(),
            due: Rujira.Amount.t() | nil,
            fee_rate: Decimal.t(),
            timestamp: DateTime.t() | nil
          }
  end

  # --- Struct ---

  defstruct minted: 0, nodes: nil, revenue: nil

  @type t :: %__MODULE__{
          minted: Amount.t(),
          nodes: Nodes.t() | nil,
          revenue: Revenue.t() | nil
        }

  # --- Construction ---

  @spec new(map()) :: {:ok, t()} | {:error, term()}
  def new(%{"minted" => minted, "nodes" => nodes, "revenue" => revenue}) do
    with {:ok, minted} <- Amount.new(minted),
         {:ok, nodes} <- nodes(nodes),
         {:ok, revenue} <- revenue(revenue) do
      {:ok, %__MODULE__{minted: minted, nodes: nodes, revenue: revenue}}
    end
  end

  def new(_), do: {:error, :invalid_attrs}

  # --- Queries ---

  # `Node` is this module's `Rujira.Brune.Node`, so `Rujira.Node` is named in full here.
  @doc "Loads the pool's live state into its `state` field, at `opts[:height]` when given."
  @spec load(Pool.t(), Rujira.Node.opts()) :: {:ok, Pool.t()} | {:error, term()}
  def load(%Pool{address: address} = pool, opts \\ []) do
    with {:ok, opts} <- Cache.pin(opts),
         {:ok, res} <- query(address, opts),
         {:ok, state} <- new(res) do
      {:ok, %{pool | state: state}}
    end
  end

  @doc "A pool's live state, cached per `Rujira.Cache`."
  @spec query(String.t()) :: {:ok, map()} | {:error, term()}
  def query(address), do: query(address, [])

  @doc """
  As `query/1`, cached per `Rujira.Cache`; resolved at `opts[:height]` or the
  head.
  """
  @spec query(String.t(), Rujira.Node.opts()) :: {:ok, map()} | {:error, term()}
  def query(address, opts) do
    with {:ok, opts} <- Cache.pin(opts) do
      Cache.fetch({__MODULE__, :query, [address]}, [:per_block], opts, fn _height ->
        fetch(address, opts)
      end)
    end
  end

  # --- Private ---

  defp fetch(address, opts) do
    Contracts.query_state_smart(address, %{state: %{}}, opts)
  end

  defp nodes(%{"bond" => bond, "weight" => weight, "capacity" => capacity, "nodes" => nodes}) do
    with {:ok, bond} <- Amount.new(bond),
         {:ok, weight} <- Math.to_decimal(weight),
         {:ok, capacity} <- Amount.new(capacity),
         {:ok, nodes} <- Rujira.Enum.reduce_while_ok(nodes, &Node.new/1) do
      {:ok, %Nodes{bond: bond, weight: weight, capacity: capacity, nodes: nodes}}
    end
  end

  defp nodes(_), do: {:error, :invalid_attrs}

  defp revenue(%{"pending" => pending, "fee_rate" => fee_rate, "timestamp" => timestamp} = attrs) do
    with {:ok, pending} <- Amount.new(pending),
         {:ok, due} <- attrs |> Map.get("due") |> Amount.new(),
         {:ok, fee_rate} <- Math.to_decimal(fee_rate),
         {:ok, timestamp} <- Math.to_integer(timestamp),
         {:ok, timestamp} <- DateTime.from_unix(timestamp, :nanosecond) do
      {:ok, %Revenue{pending: pending, due: due, fee_rate: fee_rate, timestamp: timestamp}}
    end
  end

  defp revenue(_), do: {:error, :invalid_attrs}
end
