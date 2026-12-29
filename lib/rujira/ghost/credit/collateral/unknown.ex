defmodule Rujira.Ghost.Credit.Collateral.Unknown do
  @moduledoc """
  A collateral holding of a kind this library does not know.

  The contract's `Collateral` is an enum with one variant today, `coin`. A
  variant added later arrives as a map of one other key. It is kept here -
  `kind` is that key and `raw` its value, exactly as sent - beside the two
  values the contract reported for the holding, which do not depend on its
  kind. An account holding one still decodes, and so does the list it is in.

  There is no `coin`: match on the struct to tell the two apart.

      case collateral do
        %Rujira.Ghost.Credit.Collateral{coin: coin} -> ...
        %Rujira.Ghost.Credit.Collateral.Unknown{kind: kind} -> ...
      end
  """

  # --- Struct ---

  defstruct kind: nil, raw: nil, value_full: Decimal.new(0), value_adjusted: Decimal.new(0)

  @type t :: %__MODULE__{
          kind: String.t() | nil,
          raw: term(),
          value_full: Decimal.t(),
          value_adjusted: Decimal.t()
        }
end
