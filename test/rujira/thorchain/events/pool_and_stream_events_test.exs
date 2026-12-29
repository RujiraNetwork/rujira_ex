defmodule Rujira.Thorchain.Events.PoolAndStreamEventsTest do
  @moduledoc """
  `fee`, `limit_swap_close`, `streaming_swap` and `trade_account_deposit`,
  against events read from mainnet (test/fixtures/thorchain/pool_and_stream_events.json).
  """
  use ExUnit.Case, async: true

  alias Rujira.Assets
  alias Rujira.Coin
  alias Rujira.Events
  alias Rujira.Events.Event
  alias Rujira.Thorchain.Events.Event, as: TcEvent
  alias Rujira.Thorchain.Events.Fee
  alias Rujira.Thorchain.Events.LimitSwapClose
  alias Rujira.Thorchain.Events.StreamingSwap
  alias Rujira.Thorchain.Events.TradeAccountDeposit

  @types ~w(fee limit_swap_close streaming_swap trade_account_deposit)

  defp samples do
    "test/fixtures/thorchain/pool_and_stream_events.json"
    |> File.read!()
    |> JSON.decode!()
    |> Map.fetch!("events")
  end

  defp sample(type, height) do
    Enum.find(samples(), &(&1["type"] == type and &1["height"] == height)) ||
      flunk("no #{type} at #{height} in the fixture")
  end

  defp attrs(sample), do: Map.new(sample["attributes"], fn [key, value] -> {key, value} end)

  defp parse(type, attrs), do: Events.parse(Event.new(type, attrs))

  defp data(type, height) do
    assert {:ok, %TcEvent{data: data}} = parse(type, attrs(sample(type, height)))
    data
  end

  defp coin(id, amount), do: Coin.new(Assets.from_string(id), amount)

  describe "the mainnet samples" do
    test "cover the four types, from end-block and from transaction events" do
      samples = samples()

      assert samples |> Enum.map(& &1["type"]) |> Enum.uniq() |> Enum.sort() == @types
      assert samples |> Enum.map(& &1["where"]) |> Enum.uniq() |> Enum.sort() == ~w(end_block tx)
      assert length(samples) == 15
    end

    test "every one parses to its typed struct" do
      modules = %{
        "fee" => Fee,
        "limit_swap_close" => LimitSwapClose,
        "streaming_swap" => StreamingSwap,
        "trade_account_deposit" => TradeAccountDeposit
      }

      for %{"type" => type, "height" => height} = sample <- samples() do
        module = Map.fetch!(modules, type)

        assert {:ok, %TcEvent{data: %^module{}}} = parse(type, attrs(sample)),
               "#{type} at #{height}"
      end
    end

    test "none of them is the generic event any more" do
      for %{"type" => type} = sample <- samples() do
        refute match?({:ok, %Event{}}, parse(type, attrs(sample)))
      end
    end
  end

  describe "fee" do
    test "an end-block fee: the coin withheld and the RUNE the pool gave up" do
      assert data("fee", 29_308_563) == %Fee{
               tx_id: "8C5333DBF0FE8B3E2E309F113DDEA092BDE6656CB902F1AB811BD67A3E1A73CA",
               coins: [coin("TRON.TRX", 123_046_200)],
               pool_deduct: 73_231_918
             }
    end

    test "a fee in a token, and one emitted from a transaction" do
      assert %Fee{coins: [token], pool_deduct: 614_571_092} = data("fee", 29_308_554)
      assert token == coin("TRON.USDT-TR7NHQJEKQXGTCI8Q8ZY4PL8OTSZGJLJ6T", 297_093_100)

      assert %Fee{coins: [btc], pool_deduct: 92_595_204} = data("fee", 29_249_837)
      assert btc == coin("BTC.BTC", 927)
    end

    test "several coins, as THORNode joins them" do
      attrs = %{"tx_id" => "AB", "coins" => "1 BTC.BTC, 2 ETH.ETH", "pool_deduct" => "0"}

      assert {:ok, %TcEvent{data: %Fee{coins: coins, pool_deduct: 0}}} = parse("fee", attrs)
      assert coins == [coin("BTC.BTC", 1), coin("ETH.ETH", 2)]
    end

    test "a missing attribute, an empty or a malformed value is an error" do
      attrs = attrs(sample("fee", 29_308_563))

      for key <- ~w(tx_id coins pool_deduct) do
        assert parse("fee", Map.delete(attrs, key)) == {:error, :invalid_attrs}, key
      end

      assert parse("fee", %{attrs | "pool_deduct" => ""}) == {:error, :invalid_amount}
      assert parse("fee", %{attrs | "pool_deduct" => "lots"}) == {:error, :invalid_amount}
      assert parse("fee", %{attrs | "pool_deduct" => "-1"}) == {:error, :invalid_amount}
      assert parse("fee", %{attrs | "coins" => ""}) == {:error, :invalid_coin_format}
      assert parse("fee", %{attrs | "coins" => "TRON.TRX"}) == {:error, :invalid_coin_format}

      assert parse("fee", %{attrs | "coins" => "1 not an asset"}) ==
               {:error, :invalid_coin_format}

      assert parse("fee", %{attrs | "coins" => nil}) == {:error, :invalid_coin_format}
    end
  end

  describe "trade_account_deposit" do
    test "a credit from a swap has no layer-1 sender" do
      assert data("trade_account_deposit", 29_308_560) == %TradeAccountDeposit{
               tx_id: "F75F7229263F523ADD1E49B458484FC0931B51B7A45465687BD181F864C45149",
               asset: "TRON~USDT-TR7NHQJEKQXGTCI8Q8ZY4PL8OTSZGJLJ6T",
               amount: 4_697_448_200,
               rune_address: "thor166n4w5039meulfa3p6ydg60ve6ueac7tlt0jws",
               asset_address: nil
             }
    end

    test "a trade+ inbound keeps its layer-1 sender" do
      assert data("trade_account_deposit", 28_899_934) == %TradeAccountDeposit{
               tx_id: "3710690B50CB341968CCA5D0CBAD7C2117CE7307693363425CC52388966C661A",
               asset: "BTC~BTC",
               amount: 6_036_272,
               rune_address: "thor1exq8zlszgmswjdse04ru2nc0pj79scdv3997qm",
               asset_address: "bc1qxg09vwruhly4q4m0hhhe2gng33x397en7tczu8"
             }
    end

    test "a missing attribute, an empty or a malformed amount is an error" do
      attrs = attrs(sample("trade_account_deposit", 28_899_934))

      for key <- ~w(tx_id asset amount rune_address asset_address) do
        assert parse("trade_account_deposit", Map.delete(attrs, key)) == {:error, :invalid_attrs},
               key
      end

      for bad <- ["", "x", "-1"] do
        assert parse("trade_account_deposit", %{attrs | "amount" => bad}) ==
                 {:error, :invalid_amount},
               bad
      end

      assert parse("trade_account_deposit", %{attrs | "asset_address" => nil}) ==
               {:error, :invalid_attrs}
    end
  end

  describe "limit_swap_close" do
    test "an expired limit swap" do
      assert data("limit_swap_close", 29_308_546) == %LimitSwapClose{
               tx_id: "8E0FB03C8ED152FC2F23A1CA73945A773E71272C0A198E45E75E70CAC95F1BD2",
               reason: "limit swap expired",
               block_height: 29_308_546
             }
    end

    test "every reason seen on mainnet, verbatim" do
      reasons =
        for %{"type" => "limit_swap_close", "height" => height} <- samples() do
          data("limit_swap_close", height).reason
        end

      assert Enum.sort(Enum.uniq(reasons)) == [
               "insufficient trade/secured asset balance",
               "limit swap cancelled",
               "limit swap expired",
               "swap has been completed",
               "swap has been completed."
             ]
    end

    test "a tx id with the chain's index suffix is kept whole" do
      assert %LimitSwapClose{tx_id: tx_id} = data("limit_swap_close", 29_308_519)
      assert tx_id == "DEBCB0928146C4311E090C467BE34D43101438A815EDCF5D1AF8AB712E36B1D6-1"
    end

    test "a missing attribute, an empty or a malformed height is an error" do
      attrs = attrs(sample("limit_swap_close", 29_308_546))

      for key <- ~w(txid reason block_height) do
        assert parse("limit_swap_close", Map.delete(attrs, key)) == {:error, :invalid_attrs}, key
      end

      for bad <- ["", "soon", "-1", "1.5"] do
        assert parse("limit_swap_close", %{attrs | "block_height" => bad}) ==
                 {:error, :invalid_integer},
               bad
      end
    end
  end

  describe "streaming_swap" do
    test "a swap that ran through: everything deposited was swapped" do
      assert data("streaming_swap", 28_899_958) == %StreamingSwap{
               tx_id: "0000000000215D7CD137147B46DB24F9A861D0943DCD2AD5773B475DA0DC20EF",
               interval: 0,
               quantity: 2,
               count: 2,
               last_height: 28_899_958,
               deposit: coin("BTC~BTC", 12_319_106),
               in_coin: coin("BTC~BTC", 12_319_106),
               out_coin: coin("ETH~ETH", 441_731_799),
               failed_swaps: [],
               failed_swap_reasons: []
             }
    end

    test "a swap with an interval, between layer-1 assets" do
      assert %StreamingSwap{interval: 1, quantity: 3, count: 3} =
               swap = data("streaming_swap", 28_899_796)

      assert swap.deposit == coin("BSC.BNB", 901_505_228)
      assert swap.out_coin == coin("BTC.BTC", 8_354_857)
    end

    test "a swap whose sub-swaps all failed: nothing in, nothing out" do
      swap = data("streaming_swap", 28_899_930)

      assert swap.deposit == coin("ZEC~ZEC", 21_535_156)
      assert swap.in_coin == coin("ZEC~ZEC", 0)
      assert swap.out_coin == coin("ETH~ETH", 0)
      assert swap.failed_swaps == [0, 1]
      assert [first, second] = swap.failed_swap_reasons
      assert first == "emit asset 5439137 less than price limit 5458812"
      # the chain puts a space after its line break; it is not kept
      assert String.starts_with?(second, "emit asset ")
    end

    test "a partly failed swap, whose reasons do not pair with its failed indexes" do
      swap = data("streaming_swap", 28_899_875)

      assert swap.deposit == coin("TRON-USDT-TR7NHQJEKQXGTCI8Q8ZY4PL8OTSZGJLJ6T", 500_000_000_000)
      assert swap.in_coin.amount == 200_000_000_000
      assert swap.out_coin == coin("TRON.TRX", 682_570_770_300)
      assert swap.failed_swaps == [0, 5, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19]
      assert length(swap.failed_swaps) == 12
      refute length(swap.failed_swap_reasons) == 12
      assert Enum.all?(swap.failed_swap_reasons, &String.starts_with?(&1, "emit asset "))
    end

    test "a missing attribute is an error" do
      attrs = attrs(sample("streaming_swap", 28_899_958))

      for key <- ~w(tx_id interval quantity count last_height deposit in out failed_swaps
                    failed_swap_reasons) do
        assert parse("streaming_swap", Map.delete(attrs, key)) == {:error, :invalid_attrs}, key
      end
    end

    test "an empty or a malformed number is an error" do
      attrs = attrs(sample("streaming_swap", 28_899_958))

      for key <- ~w(interval quantity count last_height), bad <- ["", "x", "-1"] do
        assert parse("streaming_swap", %{attrs | key => bad}) == {:error, :invalid_integer},
               "#{key}=#{inspect(bad)}"
      end

      for bad <- ["0, x", "0; 1", "-1"] do
        assert parse("streaming_swap", %{attrs | "failed_swaps" => bad}) ==
                 {:error, :invalid_integer},
               bad
      end

      assert parse("streaming_swap", %{attrs | "failed_swaps" => nil}) ==
               {:error, :invalid_integer}

      assert parse("streaming_swap", %{attrs | "failed_swap_reasons" => nil}) ==
               {:error, :invalid_attrs}
    end

    test "an empty, a malformed or a second coin is an error" do
      attrs = attrs(sample("streaming_swap", 28_899_958))

      for key <- ~w(deposit in out),
          bad <- ["", "BTC~BTC", "1 nope", "1 BTC.BTC, 2 ETH.ETH", nil] do
        assert parse("streaming_swap", %{attrs | key => bad}) == {:error, :invalid_coin_format},
               "#{key}=#{inspect(bad)}"
      end
    end
  end

  describe "errors" do
    test "are data errors, so a block keeps the event's slot as the generic event" do
      for reason <- [:invalid_attrs, :invalid_amount, :invalid_integer, :invalid_coin_format] do
        assert Events.data_error?(reason)
      end
    end

    test "attributes that are not a map are invalid attrs" do
      for type <- @types do
        assert parse(type, nil) == {:error, :invalid_attrs}
        assert parse(type, %{}) == {:error, :invalid_attrs}
      end
    end
  end
end
