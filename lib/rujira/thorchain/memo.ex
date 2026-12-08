defmodule Rujira.Thorchain.Memo do
  @moduledoc """
  Recognises THORChain transaction memos.

  Only secured-asset memos are recognised:

  - `secure+:<address>` deposits to a THOR address
  - `secure-:<address>` withdraws to an L1 address

  As in THORNode, anything after the first `|` is dropped, the rest is split
  on `:`, the tx type (part 0) is matched
  case-insensitively, the address (part 1) keeps its casing and later parts
  are ignored. The address is not validated: THORNode does that.
  """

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

  defp from_parts("secure+", fields), do: with_address(:secured_deposit, fields)
  defp from_parts("secure-", fields), do: with_address(:secured_withdraw, fields)
  defp from_parts(_, _), do: {:error, :unsupported}

  defp with_address(_, []), do: {:error, :invalid_memo}
  defp with_address(_, ["" | _]), do: {:error, :invalid_memo}
  defp with_address(kind, [address | _]), do: {:ok, {kind, address}}
end
