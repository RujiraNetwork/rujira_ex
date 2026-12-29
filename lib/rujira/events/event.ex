defmodule Rujira.Events.Event do
  @moduledoc """
  Default event struct for unrecognized or not-yet-implemented events.

  `attributes` is a map, so it holds one value per key: where the chain's event
  repeats a key, the map keeps the **last** value and drops the earlier ones.
  `pairs` is the same event as the chain wrote it - every `{key, value}` pair,
  repeated keys included, in order - for a caller that cannot afford to lose
  one.

  `pairs` is filled when the event comes from a `BlockEvent`
  (`Rujira.Events.cast/1`, and so every event of a `Rujira.Thorchain.Block`).
  It is `[]` for an event built from a bare `%{type, attributes}` map, which
  carries no order to keep: an empty `pairs` beside non-empty `attributes`
  means "not given", never "no attributes".
  """

  defstruct type: nil, attributes: nil, pairs: []

  @typedoc "One attribute of an event as the chain wrote it."
  @type pair :: {String.t(), String.t()}

  @type t :: %__MODULE__{
          type: String.t() | nil,
          attributes: map(),
          pairs: [pair()]
        }

  @spec new(String.t() | nil, map()) :: t()
  def new(type, attributes), do: new(type, attributes, [])

  @doc "As `new/2`, keeping the event's ordered `pairs` beside the map."
  @spec new(String.t() | nil, map(), [pair()]) :: t()
  def new(type, attributes, pairs) when is_list(pairs) do
    %__MODULE__{type: type, attributes: attributes, pairs: pairs}
  end
end
