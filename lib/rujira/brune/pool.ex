defmodule Rujira.Brune.Pool do
  @moduledoc """
  A rujira-brune node/bond pool: configuration for a permissioned or
  permissionless set of THORChain nodes bonded and rewarded through the
  contract.

  `minimum_bond_fallback` is the node bond, in RUNE, the contract assumes while
  THORChain's `MinimumBondInRune` is unset. It is `nil` before v3.3.0, which
  does not serve it.

  Struct, construction, and queries. Use `Rujira.Brune` as the public API.
  """

  alias Rujira.Amount
  alias Rujira.Assets
  alias Rujira.Assets.Asset
  alias Rujira.Cache
  alias Rujira.Contracts
  alias Rujira.Deployments
  alias Rujira.Math
  alias Rujira.Node

  defmodule Range do
    @moduledoc "The pool's target bond-utilization curve."
    defstruct high: Decimal.new(0),
              low: Decimal.new(0),
              skew: nil,
              step: Decimal.new(0)

    @type t :: %__MODULE__{
            high: Decimal.t(),
            low: Decimal.t(),
            skew: Decimal.t() | nil,
            step: Decimal.t()
          }

    @spec new(map()) :: {:ok, t()} | {:error, term()}
    def new(%{"high" => high, "low" => low, "step" => step} = range) do
      with {:ok, high} <- Math.to_decimal(high),
           {:ok, low} <- Math.to_decimal(low),
           {:ok, skew} <- range |> Map.get("skew") |> Math.to_decimal(),
           {:ok, step} <- Math.to_decimal(step) do
        {:ok, %__MODULE__{high: high, low: low, skew: skew, step: step}}
      end
    end

    def new(_), do: {:error, :invalid_attrs}
  end

  # --- Struct ---

  defstruct id: nil,
            address: nil,
            fin_contract: nil,
            stake_contract: nil,
            token: nil,
            target_utilization: Decimal.new(0),
            min_node_fee: Decimal.new(0),
            range: nil,
            permissionless: false,
            revenue_smear: 0,
            quarantine: {:height, 0},
            nodes_cache_ttl: 0,
            minimum_bond_fallback: nil,
            max_bond: 0,
            max_effective_bond: 0,
            mint_cap: 0,
            state: :not_loaded

  @type quarantine :: {:height, integer()} | {:time, integer()}

  @type t :: %__MODULE__{
          id: String.t() | nil,
          address: String.t() | nil,
          fin_contract: String.t() | nil,
          stake_contract: String.t() | nil,
          token: Asset.t() | nil,
          target_utilization: Decimal.t(),
          min_node_fee: Decimal.t(),
          range: Range.t() | nil,
          permissionless: boolean(),
          revenue_smear: integer(),
          quarantine: quarantine(),
          nodes_cache_ttl: integer(),
          minimum_bond_fallback: Amount.t() | nil,
          max_bond: Amount.t(),
          max_effective_bond: Amount.t(),
          mint_cap: Amount.t(),
          state: :not_loaded | Rujira.Brune.State.t()
        }

  # --- Construction ---

  @spec new(map()) :: {:ok, t()} | {:error, term()}
  def new(
        %{
          "address" => address,
          "fin_contract" => fin_contract,
          "stake_contract" => stake_contract,
          "token_id" => token_id,
          "target_utilization" => target_utilization,
          "min_node_fee" => min_node_fee,
          "range" => range,
          "permissionless" => permissionless,
          "revenue_smear" => revenue_smear,
          "quarantine" => quarantine,
          "nodes_cache_ttl" => nodes_cache_ttl,
          "max_bond" => max_bond,
          "max_effective_bond" => max_effective_bond,
          "mint_cap" => mint_cap
        } = attrs
      ) do
    with {:ok, target_utilization} <- Math.to_decimal(target_utilization),
         {:ok, min_node_fee} <- Math.to_decimal(min_node_fee),
         {:ok, range} <- Range.new(range),
         {:ok, revenue_smear} <- Math.to_integer(revenue_smear),
         {:ok, quarantine} <- quarantine(quarantine),
         {:ok, nodes_cache_ttl} <- Math.to_integer(nodes_cache_ttl),
         {:ok, minimum_bond_fallback} <-
           attrs |> Map.get("minimum_bond_fallback") |> Amount.new(),
         {:ok, max_bond} <- Amount.new(max_bond),
         {:ok, max_effective_bond} <- Amount.new(max_effective_bond),
         {:ok, mint_cap} <- Amount.new(mint_cap),
         {:ok, token} <- Assets.from_denom("x/" <> token_id) do
      {:ok,
       %__MODULE__{
         id: address,
         address: address,
         fin_contract: fin_contract,
         stake_contract: stake_contract,
         token: token,
         target_utilization: target_utilization,
         min_node_fee: min_node_fee,
         range: range,
         permissionless: permissionless,
         revenue_smear: revenue_smear,
         quarantine: quarantine,
         nodes_cache_ttl: nodes_cache_ttl,
         minimum_bond_fallback: minimum_bond_fallback,
         max_bond: max_bond,
         max_effective_bond: max_effective_bond,
         mint_cap: mint_cap
       }}
    end
  end

  def new(_), do: {:error, :invalid_attrs}

  # --- Queries ---

  @spec get(String.t(), Node.opts()) :: {:ok, t()} | {:error, term()}
  def get(address, opts \\ []), do: Contracts.get({__MODULE__, address}, opts)

  @doc """
  Lists every deployed Brune pool.

  Each pool is read concurrently; `opts[:fan_out]` sets the per-pool timeout
  and how many run at once - see `Rujira.Enum`.
  """
  @spec list(Node.opts()) :: {:ok, [t()]} | {:error, term()}
  def list(opts \\ []) do
    with {:ok, opts} <- Cache.pin(opts),
         {:ok, targets} <- Deployments.list_targets(__MODULE__, opts) do
      Rujira.Enum.reduce_async_while_ok(
        targets,
        fn %{address: address} -> Contracts.get({__MODULE__, address}, opts) end,
        opts,
        __MODULE__
      )
    end
  end

  @spec from_id(String.t(), Node.opts()) :: {:ok, t()} | {:error, term()}
  def from_id(address, opts \\ []), do: get(address, opts)

  # --- Private ---

  defp quarantine(%{"height" => height}) do
    with {:ok, height} <- Math.to_integer(height), do: {:ok, {:height, height}}
  end

  defp quarantine(%{"time" => time}) do
    with {:ok, time} <- Math.to_integer(time), do: {:ok, {:time, time}}
  end

  defp quarantine(_), do: {:error, :invalid_attrs}
end
