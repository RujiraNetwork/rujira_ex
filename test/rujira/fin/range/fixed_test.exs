defmodule Rujira.Fin.Range.FixedTest do
  use ExUnit.Case, async: true

  alias Rujira.Amount
  alias Rujira.Fin.Range.Fixed

  # Mainnet RUNE/BTC (FIN 2.2.2, code 196) at height 27,981,965: two ranges as
  # the contract answered them.
  @fixture "test/fixtures/fin/range_fixed_27981965.json"

  @amount_keys ~w(base quote)

  defp ranges, do: @fixture |> File.read!() |> JSON.decode!() |> Map.fetch!("ranges")

  defp mainnet(idx), do: Enum.find(ranges(), &(Map.get(&1, "idx") == idx))

  defp whole do
    %{
      "high" => "2.0",
      "low" => "1.0",
      "spread" => "0.01",
      "fee" => "0.003",
      "base" => "1000",
      "quote" => "2000",
      "price" => "1.5",
      "ask" => "1.52",
      "bid" => "1.48",
      "fees" => ["10", "20"]
    }
  end

  defp exact?(decimal, string), do: Decimal.equal?(decimal, Decimal.new(string))

  describe "new/1 on a mainnet range with fractional balances and fees" do
    test "keeps the integers rounded down and the exact values beside them" do
      assert {:ok, %Fixed{} = fixed} = Fixed.new(mainnet("22"))

      assert fixed.base == 535_347_072_254
      assert fixed.quote == 3_349_361
      assert fixed.fees_base == 1_039_707_819
      assert fixed.fees_quote == 8572

      assert exact?(fixed.base_exact, "535347072254.49460378865567668")
      assert exact?(fixed.quote_exact, "3349361.50814308354182898")
      assert exact?(fixed.fees_base_exact, "1039707819.276935874359195494")
      assert exact?(fixed.fees_quote_exact, "8572.537879445094642922")
    end

    test "fees below one base unit are not lost" do
      assert {:ok, %Fixed{} = fixed} = Fixed.new(mainnet("1"))

      assert {fixed.base, fixed.quote, fixed.fees_base, fixed.fees_quote} == {0, 0, 0, 0}

      assert exact?(fixed.base_exact, "0")
      assert exact?(fixed.quote_exact, "0")
      assert exact?(fixed.fees_base_exact, "0.387439168468072974")
      assert exact?(fixed.fees_quote_exact, "0.50168874030110057")
    end

    test "keeps all 18 fractional digits" do
      assert {:ok, %Fixed{fees_base_exact: fees}} = Fixed.new(mainnet("1"))

      assert Decimal.to_string(fees, :normal) == "0.387439168468072974"
    end

    test "summing the exact fields over ranges gives the exact total" do
      totals =
        for idx <- ["1", "22"], {:ok, fixed} = Fixed.new(mainnet(idx)), reduce: Decimal.new(0) do
          acc -> Rujira.Math.add(acc, fixed.fees_base_exact)
        end

      assert exact?(totals, "1039707819.664375042827268468")
    end
  end

  describe "new/1 integer fields" do
    test "are what Amount.new/1 gives, for every mainnet value" do
      for range <- ranges() do
        assert {:ok, %Fixed{} = fixed} = Fixed.new(range)
        [fees_base, fees_quote] = Map.fetch!(range, "fees")

        assert {:ok, fixed.base} == Amount.new(Map.fetch!(range, "base"))
        assert {:ok, fixed.quote} == Amount.new(Map.fetch!(range, "quote"))
        assert {:ok, fixed.fees_base} == Amount.new(fees_base)
        assert {:ok, fixed.fees_quote} == Amount.new(fees_quote)
      end
    end

    test "a whole-number answer has an exact value equal to the integer" do
      assert {:ok, %Fixed{} = fixed} = Fixed.new(whole())

      assert {fixed.base, fixed.quote, fixed.fees_base, fixed.fees_quote} == {1000, 2000, 10, 20}
      assert exact?(fixed.base_exact, "1000")
      assert exact?(fixed.quote_exact, "2000")
      assert exact?(fixed.fees_base_exact, "10")
      assert exact?(fixed.fees_quote_exact, "20")
    end

    test "totals/1 stays on the integers" do
      assert {:ok, %Fixed{} = fixed} = Fixed.new(mainnet("22"))

      assert Fixed.totals(fixed) == {535_347_072_254 + 1_039_707_819, 3_349_361 + 8572}
    end
  end

  describe "new/1 on values it cannot read" do
    test "an empty amount is nil in both fields" do
      for key <- @amount_keys do
        assert {:ok, %Fixed{} = fixed} = Fixed.new(Map.put(whole(), key, ""))

        assert Map.fetch!(fixed, String.to_existing_atom(key)) == nil
        assert Map.fetch!(fixed, String.to_existing_atom(key <> "_exact")) == nil
      end

      assert {:ok, %Fixed{fees_base: nil, fees_base_exact: nil, fees_quote: 20}} =
               Fixed.new(Map.put(whole(), "fees", ["", "20"]))
    end

    test "a malformed or negative amount is the error it always was" do
      for key <- @amount_keys, bad <- ["abc", "-1", "1.2.3"] do
        assert Fixed.new(Map.put(whole(), key, bad)) == {:error, :invalid_amount}
      end

      assert Fixed.new(Map.put(whole(), "fees", ["10", "x"])) == {:error, :invalid_amount}
      assert Fixed.new(Map.put(whole(), "fees", ["-0.5", "1"])) == {:error, :invalid_amount}
    end

    test "a missing key is invalid attrs" do
      assert Fixed.new(Map.delete(whole(), "base")) == {:error, :invalid_attrs}
      assert Fixed.new(Map.put(whole(), "fees", ["1"])) == {:error, :invalid_attrs}
    end
  end

  describe "the struct" do
    test "defaults the exact fields to zero, like the other decimals" do
      fixed = %Fixed{}

      for field <- [:base_exact, :quote_exact, :fees_base_exact, :fees_quote_exact] do
        assert exact?(Map.fetch!(fixed, field), "0")
      end
    end
  end
end
