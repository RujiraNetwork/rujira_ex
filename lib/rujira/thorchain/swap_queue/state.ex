defmodule Rujira.Thorchain.SwapQueue.State do
  @moduledoc """
  How far a queued swap has got: THORNode's `SwapState`.

  `quantity` is the number of sub-swaps the swap is split into, `interval` the
  blocks between two of them, `count` how many were attempted and
  `last_height` the height of the last one, `0` before the first. `ttl` is the
  number of blocks a limit swap stays in the queue, `0` for none of its own.

  The amounts are in base units (1e8):

  | Field | Node field | Meaning |
  | --- | --- | --- |
  | `deposit` | `deposit` | the whole amount put up |
  | `in_amount` | `in` | how much of it was swapped so far |
  | `out_amount` | `out` | what that gave so far, in the target asset |
  | `withdrawn` | `withdrawn` | how much of the deposit was taken back |
  | `intermediate_rune` | `intermediate_rune` | RUNE held between the two legs of a double swap |

  The node's fields are `in` and `out`; `in` is a reserved word in Elixir,
  hence the field names.

  `failed_swaps` are the indexes, from `0`, of the sub-swaps that failed and
  `failed_swap_reasons` THORNode's messages for them, verbatim.
  """

  alias Rujira.Amount
  alias Thorchain.Types.SwapState

  @typedoc "The node's swap state protobuf struct, as `new/1` consumes it."
  @type raw :: %SwapState{}

  # --- Struct ---

  defstruct interval: 0,
            quantity: 0,
            ttl: 0,
            count: 0,
            last_height: 0,
            deposit: 0,
            withdrawn: 0,
            in_amount: 0,
            out_amount: 0,
            intermediate_rune: 0,
            failed_swaps: [],
            failed_swap_reasons: []

  @type t :: %__MODULE__{
          interval: non_neg_integer(),
          quantity: non_neg_integer(),
          ttl: non_neg_integer(),
          count: non_neg_integer(),
          last_height: integer(),
          deposit: Amount.t(),
          withdrawn: Amount.t(),
          in_amount: Amount.t(),
          out_amount: Amount.t(),
          intermediate_rune: Amount.t(),
          failed_swaps: [non_neg_integer()],
          failed_swap_reasons: [String.t()]
        }

  # --- Construction ---

  @spec new(raw()) :: {:ok, t()} | {:error, term()}
  def new(%SwapState{} = state) do
    with {:ok, deposit} <- amount(state.deposit),
         {:ok, withdrawn} <- amount(state.withdrawn),
         {:ok, in_amount} <- amount(state.in),
         {:ok, out_amount} <- amount(state.out),
         {:ok, intermediate_rune} <- amount(state.intermediate_rune) do
      {:ok,
       %__MODULE__{
         interval: state.interval,
         quantity: state.quantity,
         ttl: state.ttl,
         count: state.count,
         last_height: state.last_height,
         deposit: deposit,
         withdrawn: withdrawn,
         in_amount: in_amount,
         out_amount: out_amount,
         intermediate_rune: intermediate_rune,
         failed_swaps: state.failed_swaps,
         failed_swap_reasons: state.failed_swap_reasons
       }}
    end
  end

  def new(_), do: {:error, :invalid_attrs}

  # A required amount: an empty one is an error, never nil.
  defp amount(value) do
    case Amount.new(value) do
      {:ok, nil} -> {:error, :invalid_amount}
      other -> other
    end
  end
end
