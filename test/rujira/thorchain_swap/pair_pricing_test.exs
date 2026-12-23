defmodule Rujira.ThorchainSwap.PairPricingTest do
  @moduledoc """
  Pair pricing is read through `Rujira.Cache`, whose stores and head are
  global, so this case runs sync and starts from an empty cache.
  """
  use Rujira.Test.CacheCase, async: false

  alias Rujira.Assets
  alias Rujira.Test.MockNode
  alias Rujira.ThorchainSwap
  alias Rujira.ThorchainSwap.PairPricing

  setup do
    {:ok, btc} = Assets.from_denom("btc-btc")
    {:ok, rune} = Assets.from_denom("rune")
    %{btc: btc, rune: rune}
  end

  defp attrs(overrides) do
    %{
      "denom_a" => "btc-btc",
      "denom_b" => "rune",
      "overrides" => Map.merge(%{"reserve_fee" => nil, "spread_bps" => nil}, overrides),
      "reserve_fee" => "0.007",
      "spread_bps" => 10
    }
  end

  describe "new/2" do
    test "a pair without overrides inherits both settings", %{btc: btc, rune: rune} do
      assert {:ok,
              %PairPricing{
                address: "thor1strategy",
                asset_a: ^btc,
                asset_b: ^rune,
                spread_bps: 10,
                reserve_fee_override: nil,
                spread_bps_override: nil
              } = pricing} = PairPricing.new("thor1strategy", attrs(%{}))

      assert Decimal.equal?(pricing.reserve_fee, Decimal.new("0.007"))
    end

    test "each override is kept on its own" do
      assert {:ok, %PairPricing{reserve_fee_override: fee, spread_bps_override: nil}} =
               PairPricing.new("thor1strategy", attrs(%{"reserve_fee" => "0.007"}))

      assert Decimal.equal?(fee, Decimal.new("0.007"))

      assert {:ok, %PairPricing{reserve_fee_override: nil, spread_bps_override: 10}} =
               PairPricing.new("thor1strategy", attrs(%{"spread_bps" => 10}))
    end

    test "errors on missing fields" do
      assert {:error, :invalid_attrs} = PairPricing.new("thor1strategy", %{})
    end
  end

  describe "query/4" do
    test "both orders of a pair are the one read", %{btc: btc, rune: rune} do
      MockNode.expect(fn %{"pair_pricing" => %{"denom_a" => "btc-btc", "denom_b" => "rune"}} ->
        MockNode.ok(attrs(%{}))
      end)

      assert {:ok, %PairPricing{} = pricing} =
               ThorchainSwap.pair_pricing("thor1strategy", rune, btc)

      assert {:ok, ^pricing} = ThorchainSwap.pair_pricing("thor1strategy", btc, rune)

      assert_received {:mock_node, _, _}
      refute_received {:mock_node, _, _}
    end

    test "the error of a strategy without the query is unchanged", %{btc: btc, rune: rune} do
      error = %GRPC.RPCError{status: 2, message: "unknown variant `pair_pricing`"}
      MockNode.expect(fn _ -> {:error, error} end)

      assert {:error, ^error} = ThorchainSwap.pair_pricing("thor1old", btc, rune)
    end
  end
end
