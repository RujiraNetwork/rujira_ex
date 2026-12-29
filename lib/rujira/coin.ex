defmodule Rujira.Coin do
  @moduledoc """
  Canonical coin type for Rujira.

  Represents an asset + amount pair. Amount is always an integer
  in smallest units. Asset is always resolved at construction time.
  """

  alias Rujira.Amount
  alias Rujira.Assets
  alias Rujira.Assets.Asset
  alias Thorchain.Common.Asset, as: CommonAsset
  alias Thorchain.Common.Coin, as: CommonCoin

  defstruct asset: nil, amount: 0

  @type t :: %__MODULE__{
          asset: Asset.t(),
          amount: Amount.t()
        }

  @typedoc "THORChain's `common.Coin` protobuf struct, as generated from its proto."
  @type common :: %CommonCoin{}

  @doc """
  The native bank denom for this coin's asset.

  Propagates `Rujira.Assets.to_native/1`, so a coin of an asset that has no bank
  denom — a layer-1 asset on another chain, a synth, a trade asset — returns
  `{:error, :no_native_denom}`.
  """
  @spec denom(t()) :: {:ok, String.t()} | {:error, term()}
  def denom(%__MODULE__{asset: asset}), do: Assets.to_native(asset)

  @coin_regex ~r/^(\d+)\s*([a-zA-Z][a-zA-Z0-9\/:._-]{2,127})$/

  @spec new(Asset.t(), non_neg_integer()) :: t()
  def new(%Asset{} = asset, amount) when is_integer(amount) do
    %__MODULE__{asset: asset, amount: amount}
  end

  @spec new(String.t(), non_neg_integer()) :: {:ok, t()} | {:error, term()}
  def new(denom, amount) when is_binary(denom) and is_integer(amount) do
    with {:ok, asset} <- Assets.from_denom(denom) do
      {:ok, new(asset, amount)}
    end
  end

  @spec new(String.t(), String.t()) :: {:ok, t()} | {:error, term()}
  def new(denom, amount) when is_binary(denom) and is_binary(amount) do
    with {:ok, parsed} <- Amount.new(amount) do
      new(denom, parsed)
    end
  end

  @doc """
  Builds a coin from a map naming its asset by THORChain id (`:asset`/`"asset"`)
  or by bank denom (`:denom`/`"denom"`), with amount as an integer or a string.

  Extra keys - a coin's `decimals` hint, say - are ignored. Anything else is
  `{:error, :invalid_attrs}`.
  """
  @spec new(map()) :: {:ok, t()} | {:error, term()}
  def new(%{asset: id, amount: amount}) when is_binary(id), do: new_from_map(:id, id, amount)

  def new(%{"asset" => id, "amount" => amount}) when is_binary(id),
    do: new_from_map(:id, id, amount)

  def new(%{denom: denom, amount: amount}) when is_binary(denom),
    do: new_from_map(:denom, denom, amount)

  def new(%{"denom" => denom, "amount" => amount}) when is_binary(denom),
    do: new_from_map(:denom, denom, amount)

  def new(_attrs), do: {:error, :invalid_attrs}

  defp new_from_map(kind, ref, amount) when is_binary(amount) or is_integer(amount) do
    case Amount.new(amount) do
      {:ok, parsed} when is_integer(parsed) and parsed >= 0 ->
        with {:ok, asset} <- resolve_ref(kind, ref) do
          {:ok, new(asset, parsed)}
        end

      {:ok, nil} ->
        {:error, :invalid_attrs}

      {:error, _} = error ->
        error
    end
  end

  defp new_from_map(_kind, _ref, _amount), do: {:error, :invalid_attrs}

  defp resolve_ref(:id, id), do: Assets.from_id(id)
  defp resolve_ref(:denom, denom), do: Assets.from_denom(denom)

  @doc """
  The coin as THORChain's `common.Coin` protobuf - what a `MsgDeposit` holds:
  the asset as `Rujira.Assets.to_common/1` gives it and the amount as a decimal
  string.

      iex> coin = Rujira.Coin.new(Rujira.Assets.from_string("BTC-BTC"), 1_000)
      iex> {:ok, common} = Rujira.Coin.to_common(coin)
      iex> {common.asset.symbol, common.asset.secured, common.amount}
      {"BTC", true, "1000"}

  `decimals` is left unset, as for any coin THORChain holds natively. A coin of
  an asset with no `common.Asset` form is `{:error, :not_supported}`, and one
  whose amount is not a non-negative integer `{:error, :invalid_amount}`.
  """
  @spec to_common(t()) :: {:ok, common()} | {:error, term()}
  def to_common(%__MODULE__{asset: %Asset{} = asset, amount: amount})
      when is_integer(amount) and amount >= 0 do
    with {:ok, asset} <- Assets.to_common(asset) do
      {:ok, %CommonCoin{asset: asset, amount: Integer.to_string(amount)}}
    end
  end

  def to_common(%__MODULE__{}), do: {:error, :invalid_amount}

  @doc """
  The `Coin` a `common.Coin` protobuf holds - the inverse of `to_common/1`.

  The asset is resolved with `Rujira.Assets.from_common/1` and the amount must
  be a whole number of base units, written as a decimal integer: a fraction, a
  sign or an empty string is `{:error, :invalid_amount}`. The protobuf's
  `decimals` is not kept. A coin with no asset is `{:error, :invalid_attrs}`.
  """
  @spec from_common(common()) :: {:ok, t()} | {:error, term()}
  def from_common(%CommonCoin{asset: %CommonAsset{} = asset, amount: amount})
      when is_binary(amount) do
    with {:ok, amount} <- whole_amount(amount),
         {:ok, asset} <- Assets.from_common(asset) do
      {:ok, new(asset, amount)}
    end
  end

  def from_common(_common), do: {:error, :invalid_attrs}

  defp whole_amount(amount) do
    if amount =~ ~r/\A[0-9]+\z/,
      do: {:ok, String.to_integer(amount)},
      else: {:error, :invalid_amount}
  end

  @doc """
  Parse a comma-separated coin string into a list of coins.
  Supports both `"1000rune"` and `"1000 rune"` formats.

  A string that is not a coin list is `{:error, :invalid_coin_format}`. Naming
  an `x/` denom reads its metadata from the node, and a read that fails is
  returned unchanged - it is not the string's fault, and a retry may succeed.
  """
  @spec parse(String.t()) :: {:ok, [t()]} | {:error, term()}
  def parse(str) when is_binary(str), do: parse_coins(str, &parse_one/1)

  @doc """
  As `parse/1`, for a string that must hold exactly one coin. Any other count
  is `{:error, :invalid_coin_format}`; a `parse/1` error is returned unchanged.
  """
  @spec parse_single(String.t()) :: {:ok, t()} | {:error, term()}
  def parse_single(str) do
    case parse(str) do
      {:ok, [coin]} -> {:ok, coin}
      {:ok, _} -> {:error, :invalid_coin_format}
      {:error, _} = err -> err
    end
  end

  defp parse_one(str) do
    trimmed = String.trim(str)

    case String.split(trimmed, " ", parts: 2) do
      [amount_str, denom] when denom != "" -> build(denom, amount_str)
      _ -> parse_unspaced(trimmed)
    end
  end

  defp parse_unspaced(trimmed) do
    case Regex.run(@coin_regex, trimmed) do
      [_, amount_str, denom] -> build(denom, amount_str)
      _ -> {:error, :invalid_coin_format}
    end
  end

  defp build(denom, amount_str) do
    case Amount.new(amount_str) do
      {:ok, amount} -> new(denom, amount)
      _ -> {:error, :invalid_amount}
    end
  end

  @doc """
  Parse a comma-separated THORChain asset-amount string into a list of coins.

  Supports `"<amount> <ASSET.ID>"` pairs (e.g. `"100000000 BTC.BTC"`,
  `"1 THOR.RUNE"`), where the identifier is a THORChain asset id resolved via
  `Rujira.Assets.from_string/1`, not a bank denom. Use `parse/1` for coin
  strings that carry denoms instead.
  """
  @spec from_asset_string(String.t()) :: {:ok, [t()]} | {:error, :invalid_coin_format}
  def from_asset_string(str) when is_binary(str), do: parse_coins(str, &parse_asset_one/1)

  defp parse_coins(str, build_fn) do
    str
    |> String.split(",", trim: true)
    |> Enum.reduce_while({:ok, []}, fn part, {:ok, acc} ->
      case build_fn.(part) do
        {:ok, coin} -> {:cont, {:ok, [coin | acc]}}
        {:error, reason} -> {:halt, {:error, coin_error(reason)}}
      end
    end)
    |> case do
      {:ok, coins} -> {:ok, Enum.reverse(coins)}
      error -> error
    end
  end

  # A leg the string itself spoils is reported as the string's format; a node
  # read that failed is passed through, so a caller can tell it apart.
  defp coin_error(reason), do: coin_error(Rujira.Events.data_error?(reason), reason)

  defp coin_error(true, _reason), do: :invalid_coin_format
  defp coin_error(false, reason), do: reason

  defp parse_asset_one(str) do
    case String.split(String.trim(str), " ", parts: 2) do
      [amount_str, id] when id != "" -> build_asset(id, amount_str)
      _ -> {:error, :invalid_coin_format}
    end
  end

  defp build_asset(id, amount_str) do
    case Amount.new(amount_str) do
      {:ok, amount} ->
        case Assets.from_id(id) do
          {:ok, asset} -> {:ok, new(asset, amount)}
          {:error, _} -> {:error, :invalid_coin_format}
        end

      _ ->
        {:error, :invalid_amount}
    end
  end
end
