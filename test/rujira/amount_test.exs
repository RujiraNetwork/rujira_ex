defmodule Rujira.AmountTest do
  use ExUnit.Case, async: true

  alias Rujira.Amount

  # The @moduledoc and @doc blocks in Rujira.Amount carry iex> examples that
  # nothing executed before this line existed. Running them keeps the published
  # documentation honest.
  doctest Rujira.Amount

  describe "decimals/0 and precision/0" do
    test "expose the 8-decimal convention" do
      assert Amount.decimals() == 8
      assert Amount.precision() == 100_000_000
    end

    test "precision is 10 raised to decimals" do
      assert Amount.precision() == 10 ** Amount.decimals()
    end
  end

  describe "new/1" do
    test "passes absent values through" do
      assert {:ok, nil} = Amount.new(nil)
      assert {:ok, nil} = Amount.new("")
    end

    test "accepts the widest value a CosmWasm Decimal can serialise" do
      assert {:ok, 340_282_366_920_938_463_463} =
               Amount.new("340282366920938463463.374607431768211455")
    end

    test "keeps a Uint128 and a Uint256 exactly, where it used to raise" do
      # `Decimal.round/3` raised from 35 digits on: the context holds 34.
      for digits <- [34, 35, 39, 40, 78, 96] do
        text = String.duplicate("9", digits)
        integer = String.to_integer(text)

        assert Amount.new(text) == {:ok, integer}, "#{digits} digits"
        assert Amount.new(Decimal.new(1, integer, 0)) == {:ok, integer}, "#{digits} digits"
      end

      assert Amount.new("340282366920938463463374607431768211455") == {:ok, 2 ** 128 - 1}
      assert Amount.new(Integer.to_string(2 ** 256 - 1)) == {:ok, 2 ** 256 - 1}
    end

    test "floors a wide value with a fraction" do
      wide = "340282366920938463463374607431768211455"

      assert Amount.new(wide <> ".999999999999999999") == {:ok, 2 ** 128 - 1}
      assert Amount.new(String.duplicate("9", 78) <> ".5") == {:ok, 10 ** 78 - 1}
      assert Amount.new("0." <> String.duplicate("9", 40)) == {:ok, 0}
    end

    test "reads an exponent without raising" do
      assert Amount.new("1e30") == {:ok, 10 ** 30}
      assert Amount.new("1e34") == {:ok, 10 ** 34}
      assert Amount.new("1e40") == {:ok, 10 ** 40}
      assert Amount.new("1.5e1") == {:ok, 15}
      assert Amount.new("15e-1") == {:ok, 1}
      assert Amount.new("1e-5") == {:ok, 0}
      assert Amount.new("1e-6000") == {:ok, 0}
      assert Amount.new(Decimal.new("1e40")) == {:ok, 10 ** 40}
      # a float is read from its shortest decimal form, as before
      assert Amount.new(1.0e40) == {:ok, 10 ** 40}
    end

    test "a value wider than Math.max_digits/0 is invalid, not built" do
      assert Amount.new("1e95") == {:ok, 10 ** 95}
      assert Amount.new("1e96") == {:error, :invalid_amount}
      assert Amount.new("1e6000") == {:error, :invalid_amount}
      assert Amount.new(Decimal.new("1e6000")) == {:error, :invalid_amount}
      assert Amount.new(String.duplicate("9", 97)) == {:error, :invalid_amount}
      assert Amount.new(%Decimal{coef: 1, exp: 1_000_000_000}) == {:error, :invalid_amount}
      assert Amount.new(%Decimal{coef: 1, exp: -1_000_000_000}) == {:ok, 0}
    end

    test "a Decimal that is not a number is invalid, where it used to raise" do
      assert Amount.new(Decimal.new("NaN")) == {:error, :invalid_amount}
      assert Amount.new(Decimal.new("Infinity")) == {:error, :invalid_amount}
      assert Amount.new(Decimal.new("-Infinity")) == {:error, :invalid_amount}
      assert Amount.new("NaN") == {:error, :invalid_amount}
      assert Amount.new("Infinity") == {:error, :invalid_amount}
    end

    test "below zero is invalid whatever the size, and a negative zero is zero" do
      assert Amount.new("-0.5") == {:error, :invalid_amount}
      assert Amount.new("-1e-5") == {:error, :invalid_amount}
      assert Amount.new("-1") == {:error, :invalid_amount}
      assert Amount.new("-" <> String.duplicate("9", 39)) == {:error, :invalid_amount}
      assert Amount.new("-0") == {:ok, 0}
      assert Amount.new("-0.0") == {:ok, 0}
      assert Amount.new("0.0") == {:ok, 0}
    end

    test "agrees with the former rounding wherever that did not raise" do
      :rand.seed(:exsss, {64, 64, 64})

      for _ <- 1..2_000 do
        whole = :rand.uniform(10 ** :rand.uniform(30)) - 1
        fraction = :rand.uniform(10 ** 18) - 1
        text = "#{Enum.random(["", "-"])}#{whole}.#{fraction}"
        {decimal, ""} = Decimal.parse(text, max_digits: 96)
        former = decimal |> Decimal.round(0, :floor) |> Decimal.to_integer()
        expected = if former >= 0, do: {:ok, former}, else: {:error, :invalid_amount}

        assert Amount.new(text) == expected, text
        assert Amount.new(decimal) == expected, text
      end
    end

    test "still rejects exponent-amplification payloads (CVE-2026-32686)" do
      assert {:error, :invalid_amount} = Amount.new("1e1000000000")
    end

    test "accepts non-negative integers" do
      assert {:ok, 0} = Amount.new(0)
      assert {:ok, 100} = Amount.new(100)
    end

    test "rejects negative integers" do
      assert {:error, :invalid_amount} = Amount.new(-1)
    end

    test "parses integer strings" do
      assert {:ok, 500} = Amount.new("500")
    end

    test "floors fractional strings rather than rounding" do
      assert {:ok, 1000} = Amount.new("1000.75")
      assert {:ok, 1000} = Amount.new("1000.99")
    end

    test "rejects negative strings" do
      assert {:error, :invalid_amount} = Amount.new("-5")
    end

    test "rejects unparseable strings" do
      assert {:error, :invalid_amount} = Amount.new("abc")
      assert {:error, :invalid_amount} = Amount.new("12abc")
    end

    test "accepts Decimals, flooring them" do
      assert {:ok, 1000} = Amount.new(Decimal.new("1000"))
      assert {:ok, 1000} = Amount.new(Decimal.new("1000.9"))
    end

    test "rejects negative Decimals" do
      assert {:error, :invalid_amount} = Amount.new(Decimal.new("-1"))
    end

    test "accepts non-negative floats, flooring them" do
      assert {:ok, 1} = Amount.new(1.9)
      assert {:ok, 0} = Amount.new(0.0)
    end

    test "rejects negative floats" do
      assert {:error, :invalid_amount} = Amount.new(-1.5)
    end

    test "rejects unsupported types" do
      assert {:error, :invalid_amount} = Amount.new(%{})
      assert {:error, :invalid_amount} = Amount.new(:atom)
      assert {:error, :invalid_amount} = Amount.new([1])
    end
  end

  describe "normalize/2" do
    test "scales 6-decimal amounts up to 8" do
      assert {:ok, 100_000_000} = Amount.normalize(1_000_000, 6)
    end

    test "scales 18-decimal amounts down to 8" do
      assert {:ok, 100_000_000} = Amount.normalize(1_000_000_000_000_000_000, 18)
    end

    test "is a no-op at 8 decimals" do
      assert {:ok, 12_345} = Amount.normalize(12_345, 8)
    end

    test "floors precision lost on the way down" do
      # 1 unit at 18 decimals is far below 1e-8, so it floors to zero.
      assert {:ok, 0} = Amount.normalize(1, 18)
    end

    test "rejects negative results" do
      assert {:error, :invalid_amount} = Amount.normalize(-1_000_000, 6)
    end

    test "rejects non-integer input" do
      assert {:error, :invalid_amount} = Amount.normalize("1000", 6)
      assert {:error, :invalid_amount} = Amount.normalize(1000, "6")
    end
  end

  describe "to_decimal/1" do
    test "converts an 8-decimal integer to its Decimal value" do
      assert Decimal.eq?(Amount.to_decimal(100_000_000), Decimal.new(1))
      assert Decimal.eq?(Amount.to_decimal(50_000), Decimal.new("0.0005"))
    end

    test "converts zero" do
      assert Decimal.eq?(Amount.to_decimal(0), Decimal.new(0))
    end
  end

  # These assert current behaviour, which is NOT the fixed-width 8-decimal output
  # the docs used to promise. Trailing zeros are stripped. Whether that is right
  # for a display helper is being decided in #12 — if it changes, these
  # assertions and the doctests in lib/rujira/amount.ex move together.
  describe "format/1" do
    test "strips trailing zeros rather than padding to 8 places" do
      assert Amount.format(100_000_000) == "1"
      assert Amount.format(50_000) == "0.0005"
    end

    test "renders zero" do
      assert Amount.format(0) == "0"
    end

    test "renders full precision when every place is significant" do
      assert Amount.format(123_456_789) == "1.23456789"
    end

    test "produces inconsistent widths for equivalent-precision amounts" do
      # Pinned deliberately: this is the behaviour under review.
      assert Amount.format(100_000_000) == "1"
      assert Amount.format(100_000_001) == "1.00000001"
    end

    test "round-trips a value parsed by new/1" do
      assert {:ok, amount} = Amount.new(100_000_000)
      assert Amount.format(amount) == "1"
    end
  end
end
