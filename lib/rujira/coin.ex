defmodule Rujira.Coin do
  @moduledoc """
  Canonical coin type for Rujira.

  Represents an asset + amount pair. Amount is always an integer
  in smallest units. Asset is always resolved at construction time.
  """

  alias Rujira.Amount
  alias Rujira.Assets
  alias Rujira.Assets.Asset

  defstruct asset: nil, amount: 0

  @type t :: %__MODULE__{
          asset: Asset.t(),
          amount: Amount.t()
        }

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
  `"1 THOR.RUNE"`), where the identifier is a THORChain asset id, not a bank
  denom. Use `parse/1` for coin strings that carry denoms instead.

  This never reads the node: each id is resolved with
  `Rujira.Assets.from_id/2` and `metadata: false`, so a string of archived
  event data parses the same with or without a node. `THOR.RUJI` is therefore
  the asset this library names, with `metadata: nil`; call
  `Rujira.Assets.load_metadata/2` on it for the chain's name, decimals and URI.

  A string that is not a list of such pairs - a bad amount or a bad id
  included - is `{:error, :invalid_coin_format}`. Any other error is returned
  unchanged rather than reported as the string's fault; none is expected, as
  nothing here reads.
  """
  @spec from_asset_string(String.t()) :: {:ok, [t()]} | {:error, term()}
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
        # An error is handed back as it is: `coin_error/1` reports an id the
        # string spoils as the string's format and passes anything else on.
        with {:ok, asset} <- Assets.from_id(id, metadata: false) do
          {:ok, new(asset, amount)}
        end

      _ ->
        {:error, :invalid_amount}
    end
  end
end
