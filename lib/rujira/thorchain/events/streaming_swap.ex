defmodule Rujira.Thorchain.Events.StreamingSwap do
  @moduledoc """
  A THORChain streaming-swap event (`streaming_swap`): the state of a
  streaming swap, emitted when it ends.

  `tx_id` is the swap's inbound. `quantity` is the number of sub-swaps the
  swap was split into, `interval` the blocks between two of them (`0` for one
  that may run several in a block) and `count` how many were attempted.
  `last_height` is the height of the last one.

  The three coins tell what happened to the funds:

  | Field | Chain attribute | Meaning |
  | --- | --- | --- |
  | `deposit` | `deposit` | the whole amount put up to be swapped |
  | `in_coin` | `in` | how much of it was swapped |
  | `out_coin` | `out` | what the swaps gave, in the target asset |

  `deposit` less `in_coin` was not swapped and is refunded. The chain's
  attributes are `in` and `out`; `in` is a reserved word in Elixir, hence the
  field names.

  `failed_swaps` are the indexes, from `0`, of the sub-swaps that failed, and
  `failed_swap_reasons` THORNode's messages for failures, verbatim and in the
  chain's order. Do not pair the two lists by position: on mainnet they
  usually have the same length and sometimes do not.
  """

  alias Rujira.Coin
  alias Rujira.Math

  defstruct tx_id: nil,
            interval: 0,
            quantity: 0,
            count: 0,
            last_height: 0,
            deposit: nil,
            in_coin: nil,
            out_coin: nil,
            failed_swaps: [],
            failed_swap_reasons: []

  @type t :: %__MODULE__{
          tx_id: String.t(),
          interval: non_neg_integer(),
          quantity: non_neg_integer(),
          count: non_neg_integer(),
          last_height: non_neg_integer(),
          deposit: Coin.t(),
          in_coin: Coin.t(),
          out_coin: Coin.t(),
          failed_swaps: [non_neg_integer()],
          failed_swap_reasons: [String.t()]
        }

  @spec new(map()) :: {:ok, t()} | {:error, term()}
  def new(%{
        "tx_id" => tx_id,
        "interval" => interval,
        "quantity" => quantity,
        "count" => count,
        "last_height" => last_height,
        "deposit" => deposit,
        "in" => in_coin,
        "out" => out_coin,
        "failed_swaps" => failed_swaps,
        "failed_swap_reasons" => failed_swap_reasons
      }) do
    with {:ok, interval} <- integer(interval),
         {:ok, quantity} <- integer(quantity),
         {:ok, count} <- integer(count),
         {:ok, last_height} <- integer(last_height),
         {:ok, deposit} <- coin(deposit),
         {:ok, in_coin} <- coin(in_coin),
         {:ok, out_coin} <- coin(out_coin),
         {:ok, failed_swaps} <- indexes(failed_swaps),
         {:ok, failed_swap_reasons} <- reasons(failed_swap_reasons) do
      {:ok,
       %__MODULE__{
         tx_id: tx_id,
         interval: interval,
         quantity: quantity,
         count: count,
         last_height: last_height,
         deposit: deposit,
         in_coin: in_coin,
         out_coin: out_coin,
         failed_swaps: failed_swaps,
         failed_swap_reasons: failed_swap_reasons
       }}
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

  # Exactly one coin, as `"<amount> <ASSET>"`.
  defp coin(value) when is_binary(value) do
    case Coin.from_asset_string(value) do
      {:ok, [coin]} -> {:ok, coin}
      {:ok, _} -> {:error, :invalid_coin_format}
      {:error, _} = error -> error
    end
  end

  defp coin(_value), do: {:error, :invalid_coin_format}

  # `"0, 1, 2"`, or empty when none failed.
  defp indexes(value) when is_binary(value) do
    value
    |> String.split(",", trim: true)
    |> Rujira.Enum.reduce_while_ok(fn index -> index |> String.trim() |> integer() end)
  end

  defp indexes(_value), do: {:error, :invalid_integer}

  # One message a line, or empty when none failed.
  defp reasons(value) when is_binary(value) do
    {:ok,
     value
     |> String.split("\n", trim: true)
     |> Enum.map(&String.trim/1)
     |> Enum.reject(&(&1 == ""))}
  end

  defp reasons(_value), do: {:error, :invalid_attrs}
end
