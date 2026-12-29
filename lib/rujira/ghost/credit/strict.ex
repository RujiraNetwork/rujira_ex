defmodule Rujira.Ghost.Credit.Strict do
  @moduledoc """
  The strict decode of Ghost Credit answers: the one behind
  `Rujira.Ghost.Credit.Account.new/3` and `Rujira.Ghost.Credit.new/2` with
  `strict: true`. Use those; this module is their implementation.

  It builds the same structs as the default decode, and differs in what it
  refuses and in never reading the node:

  | | Default decode | Strict decode |
  | --- | --- | --- |
  | A token-factory (`x/…`) denom | reads its metadata from the node | named without a read (`metadata: false`) |
  | An amount (`Uint128`) | any number, rounded down (`"1.5"` is `1`) | a string of digits, at most `2^128 - 1` |
  | A decimal | a string, an integer or a float; `""` is `nil` | a string of digits with an optional fraction |
  | An account's empty `tag` | `nil` | `""`, as sent |
  | A collateral kind other than `coin` | fails the account | kept as a `Rujira.Ghost.Credit.Collateral.Unknown` |
  | The config's `address` | required | optional - the contract does not send it |
  | An error | `:invalid_attrs`, `:invalid_amount`, … | `{:invalid_attrs, path}`, naming the field |

  `path` is the place in the answer, its keys and list indexes joined by `.`:
  `"debts.0.debt.current"`, `"collateral_ratios.btc-btc"`. A missing key and a
  malformed value give the same error for the same path. Unknown extra keys are
  ignored, as in the default decode.

  A denom is kept as sent in the sense that `Rujira.Assets.to_native/1` gives
  it back unchanged; it still becomes an `Asset`, so the structs keep their
  types.
  """

  alias Rujira.Assets
  alias Rujira.Coin
  alias Rujira.Ghost.Credit
  alias Rujira.Ghost.Credit.Account
  alias Rujira.Ghost.Credit.Collateral
  alias Rujira.Ghost.Credit.CollateralRatio
  alias Rujira.Ghost.Credit.Debt
  alias Rujira.Ghost.Credit.LiquidateMsg.Execute
  alias Rujira.Ghost.Credit.LiquidateMsg.Repay
  alias Rujira.Ghost.Credit.LiquidationPreferences
  alias Rujira.Ghost.Credit.LiquidationPreferences.Order
  alias Rujira.Ghost.Vault.Borrower
  alias Rujira.Ghost.Vault.Delegate
  alias Rujira.Math

  @max_uint128 2 ** 128 - 1

  @typedoc "Where in the answer a value was missing or malformed."
  @type path :: String.t()
  @type error :: {:error, {:invalid_attrs, path()}}

  # --- Account ---

  @doc "Strictly decodes an `AccountResponse` served by the credit contract `credit`."
  @spec account(String.t(), term()) :: {:ok, Account.t()} | error()
  def account(credit, attrs) when is_binary(credit) do
    with {:ok, attrs} <- map(attrs, []),
         {:ok, account} <- field(attrs, "account", [], &string/2),
         {:ok, owner} <- field(attrs, "owner", [], &string/2),
         {:ok, tag} <- field(attrs, "tag", [], &string/2),
         {:ok, collaterals} <-
           field(attrs, "collaterals", [], &list(&1, &2, fn v, p -> collateral(v, p) end)),
         {:ok, debts} <- field(attrs, "debts", [], &list(&1, &2, fn v, p -> debt(v, p) end)),
         {:ok, ltv} <- field(attrs, "ltv", [], &decimal/2),
         {:ok, preferences} <- field(attrs, "liquidation_preferences", [], &preferences/2) do
      {:ok,
       %Account{
         id: "#{credit}/#{account}",
         credit: credit,
         owner: owner,
         account: account,
         tag: tag,
         collaterals: collaterals,
         debts: debts,
         ltv: ltv,
         liquidation_preferences: preferences
       }}
    end
  end

  def account(_credit, _attrs), do: invalid([])

  # --- Config ---

  @doc "Strictly decodes the credit contract's `config`, with or without an `address`."
  @spec config(term()) :: {:ok, Credit.t()} | error()
  def config(attrs) do
    with {:ok, attrs} <- map(attrs, []),
         {:ok, address} <- optional(attrs, "address", [], &string/2),
         {:ok, code_id} <- field(attrs, "code_id", [], &integer/2),
         {:ok, ratios} <- field(attrs, "collateral_ratios", [], &collateral_ratios/2),
         {:ok, fee_liquidation} <- field(attrs, "fee_liquidation", [], &decimal/2),
         {:ok, fee_liquidator} <- field(attrs, "fee_liquidator", [], &decimal/2),
         {:ok, fee_address} <- field(attrs, "fee_address", [], &string/2),
         {:ok, max_slip} <- field(attrs, "liquidation_max_slip", [], &decimal/2),
         {:ok, liquidation} <- field(attrs, "liquidation_threshold", [], &decimal/2),
         {:ok, adjustment} <- field(attrs, "adjustment_threshold", [], &decimal/2),
         {:ok, full} <- optional(attrs, "full_liquidation_threshold", [], &uint/2) do
      {:ok,
       %Credit{
         id: address,
         address: address,
         code_id: code_id,
         collateral_ratios: ratios,
         fee_liquidation: fee_liquidation,
         fee_liquidator: fee_liquidator,
         fee_address: fee_address,
         liquidation_max_slip: max_slip,
         liquidation_threshold: liquidation,
         adjustment_threshold: adjustment,
         full_liquidation_threshold: full
       }}
    end
  end

  # A `BTreeMap<denom, ratio>` on the wire, sorted by denom here as in the
  # default decode.
  defp collateral_ratios(value, path) do
    with {:ok, ratios} <- map(value, path) do
      ratios
      |> Enum.sort_by(&elem(&1, 0))
      |> Rujira.Enum.reduce_while_ok([], &collateral_ratio(&1, path))
    end
  end

  defp collateral_ratio({denom, ratio}, path) do
    with {:ok, asset} <- asset(denom, path ++ [denom]),
         {:ok, ratio} <- decimal(ratio, path ++ [denom]) do
      {:ok, %CollateralRatio{asset: asset, ratio: ratio}}
    end
  end

  # --- Collateral ---

  defp collateral(value, path) do
    with {:ok, attrs} <- map(value, path),
         {:ok, kind} <- field(attrs, "collateral", path, &map/2),
         {:ok, value_full} <- field(attrs, "value_full", path, &decimal/2),
         {:ok, value_adjusted} <- field(attrs, "value_adjusted", path, &decimal/2) do
      collateral(kind, value_full, value_adjusted, path ++ ["collateral"])
    end
  end

  defp collateral(%{"coin" => coin} = kind, value_full, value_adjusted, path)
       when map_size(kind) == 1 do
    with {:ok, coin} <- coin(coin, path ++ ["coin"]) do
      {:ok, %Collateral{coin: coin, value_full: value_full, value_adjusted: value_adjusted}}
    end
  end

  # The contract's `Collateral` is an enum, so a variant is a map of one key.
  # One this library does not know is kept, with the values the contract
  # reported for it.
  defp collateral(kind, value_full, value_adjusted, _path) when map_size(kind) == 1 do
    [{name, raw}] = Map.to_list(kind)

    {:ok,
     %Collateral.Unknown{
       kind: name,
       raw: raw,
       value_full: value_full,
       value_adjusted: value_adjusted
     }}
  end

  defp collateral(_kind, _value_full, _value_adjusted, path), do: invalid(path)

  # --- Debt ---

  defp debt(value, path) do
    with {:ok, attrs} <- map(value, path),
         {:ok, delegate} <- field(attrs, "debt", path, &delegate/2),
         {:ok, value} <- field(attrs, "value", path, &decimal/2) do
      {:ok, %Debt{delegate: delegate, value: value}}
    end
  end

  defp delegate(value, path) do
    with {:ok, attrs} <- map(value, path),
         {:ok, borrower} <- field(attrs, "borrower", path, &borrower/2),
         {:ok, address} <- field(attrs, "addr", path, &string/2),
         {:ok, current} <- field(attrs, "current", path, &uint/2),
         {:ok, shares} <- field(attrs, "shares", path, &decimal/2) do
      {:ok, %Delegate{borrower: borrower, address: address, current: current, shares: shares}}
    end
  end

  # `denom` and `available` are absent from the vault's older shapes - see
  # `Rujira.Ghost.Vault.Borrower` - so each is read only where it is sent.
  defp borrower(value, path) do
    with {:ok, attrs} <- map(value, path),
         {:ok, address} <- field(attrs, "addr", path, &string/2),
         {:ok, asset} <- optional(attrs, "denom", path, &asset/2),
         {:ok, limit} <- field(attrs, "limit", path, &uint/2),
         {:ok, current} <- field(attrs, "current", path, &uint/2),
         {:ok, shares} <- field(attrs, "shares", path, &decimal/2),
         {:ok, available} <- optional(attrs, "available", path, &uint/2) do
      {:ok,
       %Borrower{
         address: address,
         asset: asset,
         limit: limit,
         current: current,
         shares: shares,
         available: available
       }}
    end
  end

  # --- Liquidation preferences ---

  defp preferences(value, path) do
    with {:ok, attrs} <- map(value, path),
         {:ok, messages} <-
           field(attrs, "messages", path, &list(&1, &2, fn v, p -> step(v, p) end)),
         {:ok, order} <- field(attrs, "order", path, &order/2) do
      {:ok, %LiquidationPreferences{messages: messages, order: order}}
    end
  end

  defp step(%{"repay" => denom} = step, path) when map_size(step) == 1 do
    with {:ok, asset} <- asset(denom, path ++ ["repay"]), do: {:ok, %Repay{asset: asset}}
  end

  defp step(%{"execute" => execute} = step, path) when map_size(step) == 1 do
    path = path ++ ["execute"]

    with {:ok, attrs} <- map(execute, path),
         {:ok, contract} <- field(attrs, "contract_addr", path, &string/2),
         {:ok, msg} <- field(attrs, "msg", path, &base64/2),
         {:ok, funds} <- field(attrs, "funds", path, &list(&1, &2, fn v, p -> coin(v, p) end)) do
      {:ok, %Execute{contract: contract, msg: msg, funds: funds}}
    end
  end

  defp step(_step, path), do: invalid(path)

  defp order(value, path) do
    with {:ok, attrs} <- map(value, path),
         {:ok, entries} <- field(attrs, "map", path, &entries/2),
         {:ok, limit} <- field(attrs, "limit", path, &integer/2) do
      {:ok, %Order{entries: entries, limit: limit}}
    end
  end

  # A `BTreeMap<denom, denom>` on the wire, sorted by denom here as in the
  # default decode.
  defp entries(value, path) do
    with {:ok, map} <- map(value, path) do
      map
      |> Enum.sort_by(&elem(&1, 0))
      |> Rujira.Enum.reduce_while_ok([], &entry(&1, path))
    end
  end

  defp entry({denom, after_denom}, path) do
    with {:ok, asset} <- asset(denom, path ++ [denom]),
         {:ok, after_asset} <- asset(after_denom, path ++ [denom]) do
      {:ok, %Order.Entry{asset: asset, after: after_asset}}
    end
  end

  # --- Readers ---

  # Every reader takes the value and the path it sits at, and answers
  # `{:ok, value}` or the error naming that path.

  defp field(map, key, path, reader) do
    case Map.fetch(map, key) do
      {:ok, value} -> reader.(value, path ++ [key])
      :error -> invalid(path ++ [key])
    end
  end

  defp optional(map, key, path, reader) do
    case Map.fetch(map, key) do
      {:ok, value} -> reader.(value, path ++ [key])
      :error -> {:ok, nil}
    end
  end

  defp list(value, path, reader) when is_list(value) do
    value
    |> Enum.with_index()
    |> Rujira.Enum.reduce_while_ok([], fn {item, index} ->
      reader.(item, path ++ [Integer.to_string(index)])
    end)
  end

  defp list(_value, path, _reader), do: invalid(path)

  defp map(value, _path) when is_map(value) and not is_struct(value), do: {:ok, value}
  defp map(_value, path), do: invalid(path)

  defp string(value, _path) when is_binary(value), do: {:ok, value}
  defp string(_value, path), do: invalid(path)

  # A JSON number: a `u8` or `u64` the contract serialises unquoted.
  defp integer(value, _path) when is_integer(value) and value >= 0, do: {:ok, value}
  defp integer(_value, path), do: invalid(path)

  # A `Uint128`: a quoted string of digits.
  defp uint(value, path) when is_binary(value) do
    with true <- value =~ ~r/\A[0-9]{1,39}\z/,
         integer when integer <= @max_uint128 <- String.to_integer(value) do
      {:ok, integer}
    else
      _ -> invalid(path)
    end
  end

  defp uint(_value, path), do: invalid(path)

  # A CosmWasm `Decimal`, or the `Uint128` an older shape sends in its place:
  # a quoted string of digits with an optional fraction.
  defp decimal(value, path) when is_binary(value) do
    with true <- value =~ ~r/\A[0-9]+(?:\.[0-9]+)?\z/,
         {:ok, %Decimal{} = decimal} <- Math.to_decimal(value) do
      {:ok, decimal}
    else
      _ -> invalid(path)
    end
  end

  defp decimal(_value, path), do: invalid(path)

  defp base64(value, path) when is_binary(value) do
    case Base.decode64(value) do
      {:ok, bytes} -> {:ok, bytes}
      :error -> invalid(path)
    end
  end

  defp base64(_value, path), do: invalid(path)

  defp asset(denom, path) when is_binary(denom) do
    case Assets.from_denom(denom, metadata: false) do
      {:ok, asset} -> {:ok, asset}
      {:error, _} -> invalid(path)
    end
  end

  defp asset(_denom, path), do: invalid(path)

  defp coin(value, path) do
    with {:ok, attrs} <- map(value, path),
         {:ok, asset} <- field(attrs, "denom", path, &asset/2),
         {:ok, amount} <- field(attrs, "amount", path, &uint/2) do
      {:ok, Coin.new(asset, amount)}
    end
  end

  defp invalid(path), do: {:error, {:invalid_attrs, Enum.join(path, ".")}}
end
