defmodule Rujira.Thorchain.Events.LimitSwapClose do
  @moduledoc """
  A THORChain limit-swap close event (`limit_swap_close`): a limit swap left
  the swap queue.

  `tx_id` is the swap's inbound, from the chain's `txid` attribute and in the
  chain's casing. It is kept whole: the chain appends an index to some
  (`DEBC…B1D6-1`), which tells apart the swaps one inbound started. `reason` is THORNode's message, kept verbatim: it is free
  text and has changed between versions (`swap has been completed` and
  `swap has been completed.` are both on mainnet), so match on it loosely.
  Seen on mainnet: the two above, `limit swap expired`, `limit swap cancelled`
  and `insufficient trade/secured asset balance`.

  `block_height` is the height the swap was closed at.
  """

  alias Rujira.Math

  defstruct tx_id: nil, reason: nil, block_height: 0

  @type t :: %__MODULE__{
          tx_id: String.t(),
          reason: String.t(),
          block_height: non_neg_integer()
        }

  @spec new(map()) :: {:ok, t()} | {:error, term()}
  def new(%{"txid" => tx_id, "reason" => reason, "block_height" => block_height}) do
    with {:ok, block_height} <- integer(block_height) do
      {:ok, %__MODULE__{tx_id: tx_id, reason: reason, block_height: block_height}}
    end
  end

  def new(_), do: {:error, :invalid_attrs}

  # A required count or height: an empty or a negative one is an error,
  # never nil.
  defp integer(value) do
    case Math.to_integer(value) do
      {:ok, integer} when is_integer(integer) and integer >= 0 -> {:ok, integer}
      _ -> {:error, :invalid_integer}
    end
  end
end
