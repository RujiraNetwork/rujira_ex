defmodule Rujira.CosmWasm.DecimalTest do
  use ExUnit.Case, async: true

  alias Rujira.CosmWasm.Decimal, as: D128
  alias Rujira.CosmWasm.Decimal256, as: D256
  alias Rujira.CosmWasm.FixedPoint

  doctest Rujira.CosmWasm.Decimal
  doctest Rujira.CosmWasm.Decimal256

  @types [{D128, "decimal", 128}, {D256, "decimal256", 256}]
  @errors %{
    "overflow" => {:error, :overflow},
    "underflow" => {:error, :underflow},
    "divide_by_zero" => {:error, :divide_by_zero}
  }

  # test/fixtures/cosmwasm/decimal_vectors.json is the output of
  # decimal_vectors.rs beside it: cosmwasm-std 2.2.2's own results.
  defp vectors,
    do: "test/fixtures/cosmwasm/decimal_vectors.json" |> File.read!() |> JSON.decode!()

  defp int(string), do: String.to_integer(string)

  defp expected(result) when is_map_key(@errors, result), do: Map.fetch!(@errors, result)
  defp expected(atomics), do: {:ok, int(atomics)}

  describe "against cosmwasm-std 2.2.2" do
    test "the bound is the type's own" do
      for {module, key, bits} <- @types do
        assert module.max() == int(vectors()[key]["max"])
        assert module.max() == 2 ** bits - 1
        assert module.one() == 10 ** 18
        assert module.decimal_places() == 18
      end
    end

    test "mul, divide, add, sub and from_ratio: every result and every error" do
      for {module, key, _bits} <- @types do
        rows = vectors()[key]["binary"]
        assert length(rows) == 420

        for [a, b, mul, div, add, sub, from_ratio] <- rows do
          {a, b} = {int(a), int(b)}
          label = "#{key} a=#{a} b=#{b}"

          assert module.mul(a, b) == expected(mul), "mul #{label}"
          assert module.divide(a, b) == expected(div), "divide #{label}"
          assert module.add(a, b) == expected(add), "add #{label}"
          assert module.sub(a, b) == expected(sub), "sub #{label}"
          assert module.from_ratio(a, b) == expected(from_ratio), "from_ratio #{label}"
          assert module.saturating_sub(a, b) == max(a - b, 0), "saturating_sub #{label}"
        end
      end
    end

    test "the vectors reach every error of every operation" do
      for {_module, key, _bits} <- @types do
        rows = vectors()[key]["binary"]
        column = fn index -> rows |> Enum.map(&Enum.at(&1, index)) |> MapSet.new() end

        assert "overflow" in column.(2)
        assert "overflow" in column.(3) and "divide_by_zero" in column.(3)
        assert "overflow" in column.(4)
        assert "underflow" in column.(5)
        assert "overflow" in column.(6) and "divide_by_zero" in column.(6)
      end
    end

    test "to_string, sqrt, floor, ceil and whole units" do
      for {module, key, _bits} <- @types do
        rows = vectors()[key]["unary"]
        assert length(rows) == 184

        for [a, string, sqrt, floor, ceil, uint_floor, uint_ceil] <- rows do
          a = int(a)
          label = "#{key} a=#{a}"

          assert module.to_string(a) == string, "to_string #{label}"
          assert module.from_string(string) == {:ok, a}, "from_string #{label}"
          assert module.sqrt(a) == int(sqrt), "sqrt #{label}"
          assert module.floor(a) == int(floor), "floor #{label}"
          assert module.ceil(a) == expected(ceil), "ceil #{label}"
          assert module.to_uint_floor(a) == int(uint_floor), "to_uint_floor #{label}"
          assert module.to_uint_ceil(a) == int(uint_ceil), "to_uint_ceil #{label}"
        end

        assert Enum.any?(rows, fn row -> Enum.at(row, 4) == "overflow" end)
      end
    end

    test "from_string accepts what from_str accepts, except a plus sign" do
      for {module, key, _bits} <- @types do
        rows = vectors()[key]["from_str"]

        # CosmWasm's quirk is in the vectors: Rust's integer parser lets a
        # `+` through, in either part.
        assert ["+1", "1000000000000000000"] in rows
        assert ["1.+5", "1050000000000000000"] in rows

        for [string, atomics] <- rows do
          result = module.from_string(string)

          cond do
            String.contains?(string, "+") -> assert result == {:error, :invalid_decimal}, string
            is_nil(atomics) -> assert {:error, _} = result, string
            true -> assert result == {:ok, int(atomics)}, string
          end
        end
      end
    end
  end

  describe "against the deployed FIN contract" do
    test "Decimal256::sqrt, to the atomic" do
      # test/fixtures/cosmwasm/decimal256_sqrt_fin.json: from rujira-fin 2.2.2's
      # own code (code 196, rujira 3114257).
      %{"sqrt" => rows} =
        "test/fixtures/cosmwasm/decimal256_sqrt_fin.json" |> File.read!() |> JSON.decode!()

      assert length(rows) == 205

      for [value, root] <- rows do
        assert {:ok, atomics} = D256.from_string(value)
        assert D256.to_string(D256.sqrt(atomics)) == root, "sqrt(#{value})"
      end
    end
  end

  describe "from_string/1" do
    test "is :overflow above the bound and :invalid_decimal for anything not a decimal" do
      for {module, _key, _bits} <- @types do
        whole = div(module.max(), module.one())

        assert module.from_string(Integer.to_string(whole)) == {:ok, whole * module.one()}
        assert module.from_string(module.to_string(module.max())) == {:ok, module.max()}
        assert module.from_string(Integer.to_string(whole + 1)) == {:error, :overflow}
        assert module.from_string("#{whole}.999999999999999999") == {:error, :overflow}
        assert module.from_string(String.duplicate("9", 100_000)) == {:error, :overflow}
        assert module.from_string(String.duplicate("0", 200) <> "1") == {:ok, module.one()}

        for bad <- [
              "",
              ".",
              ".5",
              "1.",
              "+1",
              "-1",
              " 1",
              "1 ",
              "1\n",
              "1e3",
              "1_0",
              "1,5",
              "1.5.5",
              "0x1",
              "NaN",
              "0.0000000000000000001",
              nil,
              1,
              1.5,
              :one,
              Decimal.new(1)
            ] do
          assert module.from_string(bad) == {:error, :invalid_decimal}, inspect(bad)
        end
      end
    end

    test "round-trips with to_string/1 for random values" do
      :rand.seed(:exsss, {67, 1, 1})

      for {module, _key, bits} <- @types, _ <- 1..1_000 do
        a = :rand.uniform(2 ** :rand.uniform(bits)) - 1

        assert module.from_string(module.to_string(a)) == {:ok, a}
      end
    end
  end

  describe "from_atomics/1" do
    test "checks the bound, and is how a Decimal256 becomes a Decimal" do
      for {module, _key, _bits} <- @types do
        assert module.from_atomics(0) == {:ok, 0}
        assert module.from_atomics(module.max()) == {:ok, module.max()}
        assert module.from_atomics(module.max() + 1) == {:error, :overflow}
        assert module.from_atomics(-1) == {:error, :invalid_decimal}
        assert module.from_atomics("1") == {:error, :invalid_decimal}
        assert module.from_atomics(1.0) == {:error, :invalid_decimal}
        assert module.from_atomics(nil) == {:error, :invalid_decimal}
      end

      assert D128.from_atomics(D128.max()) == D256.from_atomics(D128.max())
      assert D128.from_atomics(D256.max()) == {:error, :overflow}
    end
  end

  describe "from_decimal/1 and to_decimal/1" do
    test "convert exactly, whatever the width" do
      for {module, _key, _bits} <- @types do
        assert module.from_decimal(Decimal.new("42.50")) == {:ok, 42_500_000_000_000_000_000}
        assert module.from_decimal(Decimal.new("0.000000000000000001")) == {:ok, 1}
        assert module.from_decimal(Decimal.new("1e3")) == {:ok, 1_000 * module.one()}
        assert module.from_decimal(Decimal.new("0")) == {:ok, 0}
        assert module.from_decimal(Decimal.new("-0")) == {:ok, 0}
        # trailing zeros beyond the 18th place lose nothing
        assert module.from_decimal(Decimal.new("1.50000000000000000000")) ==
                 {:ok, 1_500_000_000_000_000_000}

        assert module.to_decimal(0) == Decimal.new("0")
        assert module.to_decimal(module.one()) == Decimal.new("1")
        assert module.to_decimal(1) == Decimal.new("0.000000000000000001")

        max = module.to_decimal(module.max())
        assert Decimal.to_string(max, :normal) == module.to_string(module.max())
        assert module.from_decimal(max) == {:ok, module.max()}
      end
    end

    test "refuse what is not exactly a value" do
      for {module, _key, _bits} <- @types do
        for bad <- [
              Decimal.new("-1"),
              Decimal.new("0.0000000000000000001"),
              Decimal.new("NaN"),
              Decimal.new("Infinity"),
              Decimal.new("1e-200"),
              "1.5",
              1,
              nil
            ] do
          assert module.from_decimal(bad) == {:error, :invalid_decimal}, inspect(bad)
        end

        assert module.from_decimal(Decimal.new("1e90")) == {:error, :overflow}
        assert module.from_decimal(%Decimal{coef: 1, exp: 1_000_000_000}) == {:error, :overflow}

        assert module.from_decimal(%Decimal{coef: 1, exp: -1_000_000_000}) ==
                 {:error, :invalid_decimal}

        assert module.from_decimal(
                 module.to_decimal(module.max())
                 |> Map.update!(:coef, &(&1 + 1))
               ) ==
                 {:error, :overflow}
      end
    end

    test "round-trip for random values" do
      :rand.seed(:exsss, {67, 2, 2})

      for {module, _key, bits} <- @types, _ <- 1..1_000 do
        a = :rand.uniform(2 ** :rand.uniform(bits)) - 1
        decimal = module.to_decimal(a)

        assert module.from_decimal(decimal) == {:ok, a}
        assert Decimal.to_string(decimal, :normal) == module.to_string(a)
      end
    end
  end

  describe "arithmetic" do
    test "rounds down, never to nearest" do
      for {module, _key, _bits} <- @types do
        one = module.one()

        assert module.divide(one, 3 * one) == {:ok, 333_333_333_333_333_333}
        assert module.divide(2 * one, 3 * one) == {:ok, 666_666_666_666_666_666}
        assert module.mul(1, one - 1) == {:ok, 0}
        assert module.mul(3, div(one, 2)) == {:ok, 1}
        assert module.from_ratio(2, 3) == {:ok, 666_666_666_666_666_666}
        assert {module.floor(one + 1), module.ceil(one + 1)} == {one, {:ok, 2 * one}}
        assert {module.floor(one), module.ceil(one)} == {one, {:ok, one}}
        assert {module.to_uint_floor(one + 1), module.to_uint_ceil(one + 1)} == {1, 2}
        assert module.saturating_sub(5, 1) == 4
      end
    end

    test "a product wider than the type succeeds when its result fits" do
      # max * 1 = max: the product is max * 10^18, far over the bound
      for {module, _key, _bits} <- @types do
        assert module.mul(module.max(), module.one()) == {:ok, module.max()}
        assert module.divide(module.max(), module.one()) == {:ok, module.max()}
        assert module.mul(module.max(), module.one() + 1) == {:error, :overflow}
      end
    end

    test "what fits 256 bits and not 128" do
      assert D128.mul(D128.max(), 2 * D128.one()) == {:error, :overflow}
      assert D256.mul(D128.max(), 2 * D256.one()) == {:ok, 2 * D128.max()}
    end

    test "an argument that is not a value is :invalid_decimal, never a result" do
      for {module, _key, _bits} <- @types, bad <- [-1, module.max() + 1, 1.0, "1", nil] do
        for fun <- [:mul, :divide, :add, :sub, :from_ratio] do
          assert apply(module, fun, [bad, 1]) == {:error, :invalid_decimal},
                 "#{fun} #{inspect(bad)}"

          assert apply(module, fun, [1, bad]) == {:error, :invalid_decimal},
                 "#{fun} #{inspect(bad)}"
        end

        assert module.ceil(bad) == {:error, :invalid_decimal}

        for fun <- [:sqrt, :floor, :to_string, :to_decimal, :to_uint_floor, :to_uint_ceil] do
          assert_raise FunctionClauseError, fn -> apply(module, fun, [bad]) end
        end

        assert_raise FunctionClauseError, fn -> module.saturating_sub(bad, 1) end
      end
    end

    test "no float is ever involved: a result is an integer" do
      for {module, _key, _bits} <- @types do
        assert {:ok, result} = module.divide(module.one(), 7 * module.one())
        assert is_integer(result)
        assert is_integer(module.sqrt(3 * module.one()))
      end
    end
  end

  describe "sqrt/1" do
    test "steps its precision down as the value grows" do
      # 128 bits: the largest value still scaled by 100^9, and the first that is not
      edge = div(D128.max(), 100 ** 9)

      assert D128.sqrt(edge) == FixedPoint.isqrt(edge * 100 ** 9)
      assert D128.sqrt(edge + 1) == FixedPoint.isqrt((edge + 1) * 100 ** 8) * 10
      assert D128.sqrt(D128.max()) == FixedPoint.isqrt(D128.max()) * 10 ** 9
      assert D256.sqrt(D256.max()) == FixedPoint.isqrt(D256.max()) * 10 ** 9
      # the same value has more digits of root in the wider type
      assert D256.sqrt(edge + 1) == FixedPoint.isqrt((edge + 1) * 100 ** 9)
      assert D128.sqrt(0) == 0 and D128.sqrt(D128.one()) == D128.one()
    end

    test "its square never exceeds the value" do
      :rand.seed(:exsss, {67, 3, 3})

      for {module, _key, bits} <- @types, _ <- 1..500 do
        a = :rand.uniform(2 ** :rand.uniform(bits)) - 1
        root = module.sqrt(a)

        assert {:ok, square} = module.mul(root, root)
        assert square <= a
      end
    end
  end

  describe "the integer square root" do
    test "is the floor of the root, around every power of two up to 512 bits" do
      for k <- 1..520, n <- [2 ** k - 1, 2 ** k, 2 ** k + 1] do
        root = FixedPoint.isqrt(n)

        assert root * root <= n and (root + 1) * (root + 1) > n, "isqrt(2^#{k} +- 1)"
      end

      assert Enum.map(0..10, &FixedPoint.isqrt/1) == [0, 1, 1, 1, 2, 2, 2, 2, 2, 3, 3]
    end

    test "is the floor of the root for random numbers of every width" do
      :rand.seed(:exsss, {67, 4, 4})

      for _ <- 1..2_000 do
        bits = :rand.uniform(512)
        n = 2 ** (bits - 1) + :rand.uniform(2 ** (bits - 1)) - 1
        root = FixedPoint.isqrt(n)

        assert root * root <= n and (root + 1) * (root + 1) > n
      end
    end
  end
end
