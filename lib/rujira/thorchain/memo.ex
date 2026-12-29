defmodule Rujira.Thorchain.Memo do
  @moduledoc """
  Recognises THORChain transaction memos.

  `parse/1` recognises secured-asset memos only:

  - `secure+:<address>` deposits to a THOR address
  - `secure-:<address>` withdraws to an L1 address

  As in THORNode, anything after the first `|` is dropped, the rest is split
  on `:`, the tx type (part 0) is matched
  case-insensitively, the address (part 1) keeps its casing and later parts
  are ignored. The address is not validated: THORNode does that.

  ## Swap memos

  `build_swap/1` writes a swap memo and `parse_swap/1` reads one back, as a
  `Rujira.Thorchain.Memo.Swap`. They are separate from `parse/1`, which still
  answers `{:error, :unsupported}` for a swap memo, and they are deliberately
  not lenient the way `parse/1` is: a swap memo decides where funds go and the
  least they return, so `parse_swap/1` accepts exactly the strings
  `build_swap/1` writes and nothing else.

      =:ASSET:DESTINATION:LIMIT[/INTERVAL/QUANTITY][:AFFILIATE:BPS]

  | Part          | Accepted                                                                                         |
  | ------------- | ------------------------------------------------------------------------------------------------ |
  | `=`           | only this alias of the swap type - not `SWAP` or `s`                                             |
  | `ASSET`       | a full asset id in upper case, as `Rujira.Assets` names it: `BTC.BTC`, `BTC-BTC`, `ETH~ETH`, `ETH/ETH`, `ETH-USDC-0XA0B8…`, `THOR.RUNE` - no shortened asset, no `x/…` denom |
  | `DESTINATION` | an alphanumeric address, 1 to 128 characters, casing kept                                        |
  | `LIMIT`       | a decimal integer of base units, no sign, no leading zero, no exponent, up to 78 digits; `0` sets no limit |
  | `INTERVAL`    | a decimal integer of blocks, written like `LIMIT`                                                |
  | `QUANTITY`    | a decimal integer of sub-swaps, written like `LIMIT`; `0` lets THORChain choose                  |
  | `AFFILIATE`   | a THOR address or THORName: letters, digits, `-`, `_` and `+`, 1 to 64 characters                |
  | `BPS`         | a decimal integer from `0` to `10000`                                                            |

  The streaming pair and the affiliate pair are each optional, and each all or
  nothing. Nothing may follow the last part: no further `:` field, no `|`
  suffix, no whitespace.

  What THORNode accepts beyond that - the other aliases, shortened assets,
  scientific notation, an empty limit, several affiliates, a refund address,
  THORNames as destination - is refused here. An address is checked for its
  characters only; whether it is valid on its chain is THORNode's to say.
  """

  alias Rujira.Assets
  alias Rujira.Assets.Asset
  alias Rujira.Thorchain.Memo.Swap

  # A full asset id, upper case: a chain, one delimiter, a symbol with at most
  # one `-<id>` suffix.
  @asset ~r/\A[A-Z]+[.\-\/~][A-Z0-9]+(?:-[A-Z0-9]+)?\z/
  @address ~r/\A[A-Za-z0-9]{1,128}\z/
  @affiliate ~r/\A[A-Za-z0-9+_\-]{1,64}\z/
  @integer ~r/\A(?:0|[1-9][0-9]{0,77})\z/
  @max_integer 10 ** 78 - 1
  @max_bps 10_000

  @type parsed ::
          {:secured_deposit, String.t()}
          | {:secured_withdraw, String.t()}

  @doc """
  Parses a memo.

  Returns `{:error, :unsupported}` for any memo that is not a secured memo,
  including `nil` and `""`, and `{:error, :invalid_memo}` for a secured memo
  with a missing or empty address.
  """
  @spec parse(String.t() | nil) ::
          {:ok, parsed()} | {:error, :unsupported | :invalid_memo}
  def parse(memo) when is_binary(memo) do
    [memo | _] = String.split(memo, "|", parts: 2)
    [type | fields] = String.split(memo, ":")
    from_parts(String.downcase(type), fields)
  end

  def parse(_), do: {:error, :unsupported}

  @doc """
  Writes a swap memo from typed values.

      iex> asset = Rujira.Assets.from_string("BTC-BTC")
      iex> swap = Rujira.Thorchain.Memo.Swap.new(asset, "thor1dest", 1_000)
      iex> Rujira.Thorchain.Memo.build_swap(swap)
      {:ok, "=:BTC-BTC:thor1dest:1000"}

      iex> asset = Rujira.Assets.from_string("ETH.ETH")
      iex> swap = Rujira.Thorchain.Memo.Swap.new(asset, "0xabc", 5, streaming: {10, 0}, affiliate: {"t", 30})
      iex> Rujira.Thorchain.Memo.build_swap(swap)
      {:ok, "=:ETH.ETH:0xabc:5/10/0:t:30"}

  Every value is checked against the grammar in the moduledoc, and the first
  that is outside it is the error:

  | Error                 | When                                                                    |
  | --------------------- | ----------------------------------------------------------------------- |
  | `:invalid_asset_id`   | `asset` is not an `Asset` whose id is a full upper-case asset id        |
  | `:invalid_address`    | `destination` is not an alphanumeric address                            |
  | `:invalid_limit`      | `limit` is not a non-negative integer of at most 78 digits              |
  | `:invalid_streaming`  | `interval` and `quantity` are not both `nil` or both such integers      |
  | `:invalid_affiliate`  | `affiliate` and `affiliate_bps` are not both `nil`, or a name and a fee from `0` to `10000` |
  | `:invalid_attrs`      | the argument is not a `Rujira.Thorchain.Memo.Swap`                      |
  """
  @spec build_swap(Swap.t()) :: {:ok, String.t()} | {:error, term()}
  def build_swap(%Swap{} = swap) do
    with {:ok, asset} <- asset_id(swap.asset),
         :ok <- text(swap.destination, @address, :invalid_address),
         :ok <- integer(swap.limit, :invalid_limit),
         {:ok, streaming} <- streaming(swap.interval, swap.quantity),
         {:ok, affiliate} <- affiliate(swap.affiliate, swap.affiliate_bps) do
      {:ok, "=:#{asset}:#{swap.destination}:#{swap.limit}#{streaming}#{affiliate}"}
    end
  end

  def build_swap(_swap), do: {:error, :invalid_attrs}

  @doc """
  Reads a swap memo back into a `Rujira.Thorchain.Memo.Swap`.

  It accepts a memo only if it is byte for byte the one `build_swap/1` writes
  from the values it read, so the two are inverses and no second spelling of
  the same swap gets through. Anything else, `nil` included, is
  `{:error, :invalid_memo}` - see the moduledoc for the grammar.

      iex> {:ok, swap} = Rujira.Thorchain.Memo.parse_swap("=:THOR.RUNE:thor1dest:0")
      iex> {swap.asset.id, swap.destination, swap.limit}
      {"THOR.RUNE", "thor1dest", 0}

      iex> Rujira.Thorchain.Memo.parse_swap("SWAP:THOR.RUNE:thor1dest:0")
      {:error, :invalid_memo}

  The asset is built with `Rujira.Assets.from_string/1`, so it never reads the
  node: `THOR.RUJI` is named, with no chain metadata.
  """
  @spec parse_swap(String.t() | nil) :: {:ok, Swap.t()} | {:error, :invalid_memo}
  def parse_swap(memo) when is_binary(memo) do
    with {:ok, swap} <- memo |> String.split(":") |> swap_parts(),
         {:ok, ^memo} <- build_swap(swap) do
      {:ok, swap}
    else
      _ -> {:error, :invalid_memo}
    end
  end

  def parse_swap(_memo), do: {:error, :invalid_memo}

  # --- Private ---

  defp swap_parts(["=", asset, destination, limit]),
    do: swap_parts(asset, destination, limit, nil, nil)

  defp swap_parts(["=", asset, destination, limit, affiliate, bps]),
    do: swap_parts(asset, destination, limit, affiliate, bps)

  defp swap_parts(_parts), do: :error

  defp swap_parts(asset, destination, limit, affiliate, bps) do
    with true <- asset =~ @asset,
         {:ok, {limit, interval, quantity}} <- limit |> String.split("/") |> limit_parts(),
         {:ok, bps} <- optional_integer(bps) do
      {:ok,
       %Swap{
         asset: Assets.from_string(asset),
         destination: destination,
         limit: limit,
         interval: interval,
         quantity: quantity,
         affiliate: affiliate,
         affiliate_bps: bps
       }}
    else
      _ -> :error
    end
  end

  defp limit_parts([limit]) do
    with {:ok, limit} <- parse_integer(limit), do: {:ok, {limit, nil, nil}}
  end

  defp limit_parts([limit, interval, quantity]) do
    with {:ok, limit} <- parse_integer(limit),
         {:ok, interval} <- parse_integer(interval),
         {:ok, quantity} <- parse_integer(quantity) do
      {:ok, {limit, interval, quantity}}
    end
  end

  defp limit_parts(_parts), do: :error

  defp optional_integer(nil), do: {:ok, nil}
  defp optional_integer(value), do: parse_integer(value)

  defp parse_integer(value) do
    if value =~ @integer, do: {:ok, String.to_integer(value)}, else: :error
  end

  # The id must be the asset's own, in full: `from_string/1` rebuilds the same
  # struct from it.
  defp asset_id(%Asset{id: id} = asset) when is_binary(id) do
    if id =~ @asset and Assets.from_string(id) == %{asset | metadata: nil},
      do: {:ok, id},
      else: {:error, :invalid_asset_id}
  end

  defp asset_id(_asset), do: {:error, :invalid_asset_id}

  defp text(value, regex, error) when is_binary(value) do
    if value =~ regex, do: :ok, else: {:error, error}
  end

  defp text(_value, _regex, error), do: {:error, error}

  defp integer(value, _error) when is_integer(value) and value >= 0 and value <= @max_integer,
    do: :ok

  defp integer(_value, error), do: {:error, error}

  defp streaming(nil, nil), do: {:ok, ""}

  defp streaming(interval, quantity) do
    with :ok <- integer(interval, :invalid_streaming),
         :ok <- integer(quantity, :invalid_streaming) do
      {:ok, "/#{interval}/#{quantity}"}
    end
  end

  defp affiliate(nil, nil), do: {:ok, ""}

  defp affiliate(affiliate, bps) when is_integer(bps) and bps >= 0 and bps <= @max_bps do
    with :ok <- text(affiliate, @affiliate, :invalid_affiliate), do: {:ok, ":#{affiliate}:#{bps}"}
  end

  defp affiliate(_affiliate, _bps), do: {:error, :invalid_affiliate}

  defp from_parts("secure+", fields), do: with_address(:secured_deposit, fields)
  defp from_parts("secure-", fields), do: with_address(:secured_withdraw, fields)
  defp from_parts(_, _), do: {:error, :unsupported}

  defp with_address(_, []), do: {:error, :invalid_memo}
  defp with_address(_, ["" | _]), do: {:error, :invalid_memo}
  defp with_address(kind, [address | _]), do: {:ok, {kind, address}}
end
