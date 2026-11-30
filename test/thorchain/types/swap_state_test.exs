defmodule Thorchain.Types.SwapStateTest do
  use ExUnit.Case, async: true

  alias Thorchain.Types.SwapState

  test "decoding bytes with field 12 yields intermediate_rune" do
    # field 1 (interval) = 5, field 12 (intermediate_rune) = "1234"
    bytes = <<0x08, 0x05, 0x62, 0x04, "1234">>

    assert %SwapState{interval: 5, intermediate_rune: "1234"} = SwapState.decode(bytes)
  end
end
