defmodule Rujira.Ghost.Credit.Account do
  @moduledoc """
  A credit account: the `rujira-account` contract a credit contract opens for an
  owner, its collateral, its debts and its owner's liquidation preferences.

  `ltv`, and the value on every collateral and debt, are the credit contract's
  own response fields, in the unit it priced them in - nothing is re-derived and
  no total is added here.

  The `AccountResponse` has kept its keys since credit v1.0.0. Only the value
  format of the embedded delegate's `shares` changed, and both forms parse to
  a `Decimal`:

  | Shape | Upstream                                   | Keys                                                                         | Debt `shares`          |
  | ----- | ------------------------------------------ | ---------------------------------------------------------------------------- | ---------------------- |
  | A1    | credit v1.0.0 (`355aafa`) to `c1e1d62`     | `owner, account, tag, collaterals, debts, ltv, liquidation_preferences`      | `Uint128` (integer)    |
  | A2    | `3ee2d68` (ghost-vault v1.1.0) and later   | unchanged                                                                    | `Decimal`              |

  Unknown extra keys are ignored; a response missing any key is
  `{:error, :invalid_attrs}`.

  Struct, construction, and queries. Use `Rujira.Ghost` as the public API.
  """

  alias Rujira.Cache
  alias Rujira.Contracts
  alias Rujira.Ghost.Credit.Collateral
  alias Rujira.Ghost.Credit.Debt
  alias Rujira.Ghost.Credit.LiquidationPreferences
  alias Rujira.Ghost.Credit.Strict
  alias Rujira.Math
  alias Rujira.Node
  alias Rujira.String

  @max_limit 100

  # --- Struct ---

  defstruct id: nil,
            credit: nil,
            owner: nil,
            account: nil,
            tag: nil,
            collaterals: [],
            debts: [],
            ltv: Decimal.new(0),
            liquidation_preferences: nil

  @type t :: %__MODULE__{
          id: String.t() | nil,
          credit: String.t() | nil,
          owner: String.t() | nil,
          account: String.t() | nil,
          tag: String.t() | nil,
          collaterals: [Collateral.t() | Collateral.Unknown.t()],
          debts: [Debt.t()],
          ltv: Decimal.t(),
          liquidation_preferences: LiquidationPreferences.t() | nil
        }

  # --- Construction ---

  @doc """
  Builds an account from an `AccountResponse` and the address of the credit
  contract that served it - the response names the account, not its contract.
  """
  @spec new(String.t(), map()) :: {:ok, t()} | {:error, term()}
  def new(credit, %{
        "owner" => owner,
        "account" => account,
        "tag" => tag,
        "collaterals" => collaterals,
        "debts" => debts,
        "ltv" => ltv,
        "liquidation_preferences" => liquidation_preferences
      })
      when is_binary(credit) and is_binary(account) and is_list(collaterals) and is_list(debts) do
    with {:ok, collaterals} <- Rujira.Enum.reduce_while_ok(collaterals, [], &Collateral.new/1),
         {:ok, debts} <- Rujira.Enum.reduce_while_ok(debts, [], &Debt.new/1),
         {:ok, ltv} <- Math.to_decimal(ltv),
         {:ok, liquidation_preferences} <- LiquidationPreferences.new(liquidation_preferences) do
      {:ok,
       %__MODULE__{
         id: "#{credit}/#{account}",
         credit: credit,
         owner: owner,
         account: account,
         tag: String.nil_if_empty(tag),
         collaterals: collaterals,
         debts: debts,
         ltv: ltv,
         liquidation_preferences: liquidation_preferences
       }}
    end
  end

  def new(_, _), do: {:error, :invalid_attrs}

  @doc """
  As `new/2`, with `strict: true` in `opts` for the strict decode - the one for
  an answer that is archived, or that the caller does not want coerced.

  It builds the same struct, never reads the node, and refuses what `new/2`
  coerces: an amount must be a string of digits, a decimal a string of digits
  with an optional fraction, and nothing may be missing. An empty `tag` stays
  `""`, and a collateral of an unknown kind is kept as a
  `Rujira.Ghost.Credit.Collateral.Unknown` rather than failing the account. An
  error names the field: `{:error, {:invalid_attrs, "debts.0.debt.current"}}`.
  See `Rujira.Ghost.Credit.Strict` for the full comparison.

  Without `strict: true` this is `new/2`. The queries of this module decode
  with `new/2`.
  """
  @spec new(String.t(), map(), strict: boolean()) :: {:ok, t()} | {:error, term()}
  def new(credit, attrs, opts) when is_list(opts),
    do: new(credit, attrs, opts, Keyword.get(opts, :strict, false))

  defp new(credit, attrs, _opts, true), do: Strict.account(credit, attrs)
  defp new(credit, attrs, _opts, _strict), do: new(credit, attrs)

  # --- Queries ---

  @doc """
  Reads one account of a credit contract by the account's address.

  An address the credit contract holds no account for is
  `{:error, :not_found}`, cached as the fact it is until the account's sources
  change.
  """
  @spec get(String.t(), String.t(), Node.opts()) ::
          {:ok, t()} | {:error, :not_found} | {:error, term()}
  def get(credit, account, opts \\ []) do
    with {:ok, opts} <- Cache.pin(opts),
         {:ok, res} <- account(credit, account, opts) do
      new(credit, res)
    end
  end

  @doc """
  Lists every account of a credit contract, paging `all_accounts` #{@max_limit}
  at a time.
  """
  @spec list(String.t(), Node.opts()) :: {:ok, [t()]} | {:error, term()}
  def list(credit, opts \\ []) do
    with {:ok, opts} <- Cache.pin(opts),
         {:ok, accounts} <- all_accounts(credit, opts) do
      Rujira.Enum.reduce_while_ok(accounts, [], &new(credit, &1))
    end
  end

  @doc """
  Lists an owner's accounts on a credit contract, optionally filtered by the
  `tag` they were created with.
  """
  @spec list_by_owner(String.t(), String.t(), String.t() | nil, Node.opts()) ::
          {:ok, [t()]} | {:error, term()}
  def list_by_owner(credit, owner, tag \\ nil, opts \\ []) do
    with {:ok, opts} <- Cache.pin(opts),
         {:ok, accounts} <- accounts_by_owner(credit, owner, tag, opts) do
      Rujira.Enum.reduce_while_ok(accounts, [], &new(credit, &1))
    end
  end

  @doc """
  Resolves an account from its `"<credit>/<account>"` id.

  An id that is not that shape is `{:error, :invalid_id}`; one that names no
  account on the credit contract is `{:error, :not_found}`.
  """
  @spec from_id(String.t(), Node.opts()) :: {:ok, t()} | {:error, term()}
  def from_id(id, opts \\ []) do
    case String.split(id, "/") do
      [credit, account] -> get(credit, account, opts)
      _ -> {:error, :invalid_id}
    end
  end

  @doc """
  The address the credit contract would open an owner's next account at, for the
  given `salt` - the raw salt bytes, base64-encoded on the wire.

  Deterministic given the credit contract's `code_id`, so it is cached per
  `Rujira.Cache` against `{:contract, credit}`.
  """
  @spec predict(String.t(), String.t(), binary(), Node.opts()) ::
          {:ok, String.t()} | {:error, term()}
  def predict(credit, owner, salt, opts \\ []) when is_binary(salt) do
    with {:ok, opts} <- Cache.pin(opts),
         {:ok, address} <-
           Cache.fetch(
             {__MODULE__, :predict, [credit, owner, salt]},
             [{:contract, credit}],
             opts,
             fn _height ->
               Contracts.query_state_smart(
                 credit,
                 %{predict: %{owner: owner, salt: Base.encode64(salt)}},
                 opts
               )
             end
           ) do
      predicted(address)
    end
  end

  # --- Private ---

  # The contract answers `predict` with a bare `Addr` - a JSON string, not an
  # object - so anything else is a malformed reply rather than an address.
  @spec predicted(term()) :: {:ok, String.t()} | {:error, :invalid_response}
  defp predicted(address) when is_binary(address), do: {:ok, address}
  defp predicted(_), do: {:error, :invalid_response}

  defp account(credit, account, opts) do
    with {:ok, value} <-
           Cache.fetch(
             {__MODULE__, :query_account, [credit, account]},
             [:per_block],
             opts,
             fn _height -> fetch_account(credit, account, opts) end
           ) do
      found(value)
    end
  end

  defp found(:none), do: {:error, :not_found}
  defp found(value), do: {:ok, value}

  defp accounts_by_owner(credit, owner, tag, opts) do
    Cache.fetch(
      {__MODULE__, :query_accounts_by_owner, [credit, owner, tag]},
      [:per_block],
      opts,
      fn _height -> fetch_accounts_by_owner(credit, owner, tag, opts) end
    )
  end

  defp all_accounts(credit, opts) do
    Cache.fetch(
      {__MODULE__, :query_all_accounts, [credit]},
      [:per_block],
      opts,
      fn _height -> fetch_all_accounts_page(credit, nil, opts) end
    )
  end

  defp fetch_account(credit, account, opts) do
    credit
    |> Contracts.query_state_smart(%{account: account}, opts)
    |> not_found()
  end

  defp fetch_accounts_by_owner(credit, owner, tag, opts) do
    credit
    |> Contracts.query_state_smart(%{accounts: %{owner: owner, tag: tag}}, opts)
    |> accounts()
  end

  defp fetch_all_accounts_page(credit, cursor, opts) do
    credit
    |> Contracts.query_state_smart(%{all_accounts: %{cursor: cursor, limit: @max_limit}}, opts)
    |> Contracts.paginate("accounts", @max_limit, fn accounts ->
      fetch_all_accounts_page(credit, accounts |> List.last() |> Map.get("account"), opts)
    end)
  end

  defp accounts({:ok, %{"accounts" => accounts}}) when is_list(accounts), do: {:ok, accounts}
  defp accounts({:ok, _}), do: {:error, :invalid_attrs}
  defp accounts({:error, _} = err), do: err

  # The contract loads the account bare, so an address it holds no account for is
  # a `StdError::NotFound` - a missing account, not a failed read. It is a fact
  # about the credit contract, so it is cached as one rather than re-read.
  defp not_found({:error, err} = result) do
    if Contracts.not_found?(err), do: {:ok, :none}, else: result
  end

  defp not_found(result), do: result
end
