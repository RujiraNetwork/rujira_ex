defmodule Rujira.Thorchain.MemoSwapTest do
  use ExUnit.Case, async: true

  alias Rujira.Assets
  alias Rujira.Thorchain.Memo
  alias Rujira.Thorchain.Memo.Swap

  doctest Rujira.Thorchain.Memo.Swap
  doctest Rujira.Thorchain.Memo, only: [build_swap: 1, parse_swap: 1]

  @to "thor166n4w5039meulfa3p6ydg60ve6ueac7tlt0jws"
  @usdc "ETH-USDC-0XA0B86991C6218B36C1D19D4A2E9EB0CE3606EB48"

  # The memo of a mainnet `MsgDeposit` (height 27,976,460, tx
  # 00000000168BFF0AC22B20464475B0AC6A28B405E80C49A92392DDB6AA2E19B0, in
  # test/fixtures/block_txs.json): a streaming swap to a trade asset.
  @mainnet "=:ETH~USDT-0XDAC17F958D2EE523A2206206994597C13D831EC7:" <>
             "thor166n4w5039meulfa3p6ydg60ve6ueac7tlt0jws:233733251966/0/2"

  defp asset(id), do: Assets.from_string(id)

  defp swap(id \\ "BTC-BTC", limit \\ 1_000, opts \\ []),
    do: Swap.new(asset(id), @to, limit, opts)

  describe "build_swap/1" do
    test "the plain swap: the asset id, the destination, the limit in base units" do
      assert Memo.build_swap(swap()) == {:ok, "=:BTC-BTC:#{@to}:1000"}
      assert Memo.build_swap(swap(@usdc, 1)) == {:ok, "=:#{@usdc}:#{@to}:1"}
      assert Memo.build_swap(swap("THOR.RUNE", 1)) == {:ok, "=:THOR.RUNE:#{@to}:1"}
      assert Memo.build_swap(swap("THOR.TCY", 7)) == {:ok, "=:THOR.TCY:#{@to}:7"}
      assert Memo.build_swap(swap("THOR.RUJI", 7)) == {:ok, "=:THOR.RUJI:#{@to}:7"}
    end

    test "every kind of asset id, with its delimiter" do
      for id <- ["BTC.BTC", "BTC-BTC", "BTC/BTC", "BTC~BTC", "ETH.USDC-0XA0B8"] do
        assert Memo.build_swap(swap(id)) == {:ok, "=:#{id}:#{@to}:1000"}
      end
    end

    test "a limit of zero sets no limit, and a large one stays exact" do
      max = 340_282_366_920_938_463_463_374_607_431_768_211_455

      assert Memo.build_swap(swap("BTC-BTC", 0)) == {:ok, "=:BTC-BTC:#{@to}:0"}
      assert Memo.build_swap(swap("BTC-BTC", max)) == {:ok, "=:BTC-BTC:#{@to}:#{max}"}
    end

    test "a streaming swap adds the interval and the quantity to the limit" do
      assert Memo.build_swap(swap("BTC-BTC", 1_000, streaming: {1, 0})) ==
               {:ok, "=:BTC-BTC:#{@to}:1000/1/0"}

      assert Memo.build_swap(swap("BTC-BTC", 0, streaming: {10, 25})) ==
               {:ok, "=:BTC-BTC:#{@to}:0/10/25"}
    end

    test "an affiliate adds its name and its fee" do
      assert Memo.build_swap(swap("BTC-BTC", 1_000, affiliate: {"rj", 30})) ==
               {:ok, "=:BTC-BTC:#{@to}:1000:rj:30"}

      assert Memo.build_swap(swap("BTC-BTC", 1_000, affiliate: {@to, 0})) ==
               {:ok, "=:BTC-BTC:#{@to}:1000:#{@to}:0"}

      assert Memo.build_swap(swap("BTC-BTC", 1_000, streaming: {1, 0}, affiliate: {"t", 10_000})) ==
               {:ok, "=:BTC-BTC:#{@to}:1000/1/0:t:10000"}
    end

    test "a destination on another chain keeps its casing" do
      to = "0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48"

      assert Memo.build_swap(Swap.new(asset("ETH.ETH"), to, 5)) == {:ok, "=:ETH.ETH:#{to}:5"}
    end

    test "an asset that carries chain metadata builds like the bare one" do
      ruji = %{asset("THOR.RUJI") | metadata: %Rujira.Assets.Metadata{symbol: "RUJI"}}

      assert Memo.build_swap(Swap.new(ruji, @to, 1)) == {:ok, "=:THOR.RUJI:#{@to}:1"}
    end

    test "refuses an asset that is not a full asset id" do
      for bad <- [
            nil,
            "BTC-BTC",
            asset("x/ruji"),
            asset("x/brune"),
            %{asset("BTC-BTC") | id: "btc-btc"},
            %{asset("BTC-BTC") | id: "BTC"},
            %{asset("BTC-BTC") | id: "ETH-ETH"},
            %{asset("BTC-BTC") | id: nil}
          ] do
        assert Memo.build_swap(%Swap{asset: bad, destination: @to, limit: 1}) ==
                 {:error, :invalid_asset_id},
               inspect(bad)
      end
    end

    test "refuses a destination that is not an alphanumeric address" do
      for bad <- [nil, "", "thor1:abc", "thor1|abc", "thor1 abc", "thor1/abc", "a.thor", :thor] do
        assert Memo.build_swap(%Swap{asset: asset("BTC-BTC"), destination: bad, limit: 1}) ==
                 {:error, :invalid_address},
               inspect(bad)
      end

      assert Memo.build_swap(Swap.new(asset("BTC-BTC"), String.duplicate("a", 129), 1)) ==
               {:error, :invalid_address}
    end

    test "refuses a limit that is not a non-negative integer" do
      for bad <- [nil, -1, "5", 1.0, Decimal.new(1), 10 ** 78] do
        assert Memo.build_swap(swap("BTC-BTC", bad)) == {:error, :invalid_limit}, inspect(bad)
      end
    end

    test "refuses half a streaming pair, or one that is not two integers" do
      for bad <- [{1, nil}, {nil, 1}, {-1, 0}, {0, -1}, {"1", 0}, {1, 1.5}] do
        assert Memo.build_swap(swap("BTC-BTC", 1, streaming: bad)) ==
                 {:error, :invalid_streaming},
               inspect(bad)
      end
    end

    test "refuses half an affiliate pair, a name outside the grammar, a fee over 10000" do
      for bad <- [
            {"rj", nil},
            {nil, 10},
            {"", 10},
            {"r:j", 10},
            {"r j", 10},
            {"a/b", 10},
            {"rj", -1},
            {"rj", 10_001},
            {"rj", "10"},
            {String.duplicate("a", 65), 10}
          ] do
        assert Memo.build_swap(swap("BTC-BTC", 1, affiliate: bad)) ==
                 {:error, :invalid_affiliate},
               inspect(bad)
      end
    end

    test "refuses anything that is not a swap" do
      assert Memo.build_swap(%{asset: asset("BTC-BTC"), destination: @to, limit: 1}) ==
               {:error, :invalid_attrs}

      assert Memo.build_swap(nil) == {:error, :invalid_attrs}
    end
  end

  describe "parse_swap/1" do
    test "reads back what build_swap/1 writes, in every form" do
      for swap <- [
            swap(),
            swap(@usdc, 1),
            swap("THOR.RUNE", 0),
            swap("BTC.BTC", 5, streaming: {1, 0}),
            swap("ETH~ETH", 5, affiliate: {"rj", 30}),
            swap("ETH/ETH", 5, streaming: {10, 25}, affiliate: {"a-b_c+d", 0})
          ] do
        assert {:ok, memo} = Memo.build_swap(swap)
        assert Memo.parse_swap(memo) == {:ok, swap}
      end
    end

    test "reads a mainnet streaming swap to a trade asset" do
      assert {:ok, %Swap{} = swap} = Memo.parse_swap(@mainnet)

      assert swap.asset.id == "ETH~USDT-0XDAC17F958D2EE523A2206206994597C13D831EC7"
      assert swap.asset.type == :trade
      assert swap.asset.ticker == "USDT"
      assert swap.destination == "thor166n4w5039meulfa3p6ydg60ve6ueac7tlt0jws"
      assert {swap.limit, swap.interval, swap.quantity} == {233_733_251_966, 0, 2}
      assert {swap.affiliate, swap.affiliate_bps} == {nil, nil}

      assert Memo.build_swap(swap) == {:ok, @mainnet}
    end

    test "names THOR.RUJI without a node" do
      assert {:ok, %Swap{asset: %{id: "THOR.RUJI", symbol: "RUJI", metadata: nil}}} =
               Memo.parse_swap("=:THOR.RUJI:#{@to}:1")
    end

    test "refuses the rest of THORChain's wider grammar" do
      for other <- [
            # the other aliases of the type
            "SWAP:BTC-BTC:#{@to}:1000",
            "s:BTC-BTC:#{@to}:1000",
            "swap:BTC-BTC:#{@to}:1000",
            "=>:BTC-BTC:#{@to}:1000",
            # assets: lower case, shortened, token-factory, malformed
            "=:btc-btc:#{@to}:1000",
            "=:b:#{@to}:1000",
            "=:BTC:#{@to}:1000",
            "=:x/ruji:#{@to}:1000",
            "=:BTC-:#{@to}:1000",
            "=:-BTC:#{@to}:1000",
            "=::#{@to}:1000",
            # destinations
            "=:BTC-BTC::1000",
            "=:BTC-BTC:thor1 abc:1000",
            "=:BTC-BTC:name.thor:1000",
            # limits
            "=:BTC-BTC:#{@to}",
            "=:BTC-BTC:#{@to}:",
            "=:BTC-BTC:#{@to}:1e3",
            "=:BTC-BTC:#{@to}:01000",
            "=:BTC-BTC:#{@to}:00",
            "=:BTC-BTC:#{@to}:-1",
            "=:BTC-BTC:#{@to}:+1",
            "=:BTC-BTC:#{@to}:1.0",
            "=:BTC-BTC:#{@to}:1_000",
            "=:BTC-BTC:#{@to}:#{String.duplicate("9", 79)}",
            # streaming
            "=:BTC-BTC:#{@to}:1000/1",
            "=:BTC-BTC:#{@to}:1000/1/",
            "=:BTC-BTC:#{@to}:1000//0",
            "=:BTC-BTC:#{@to}:1000/01/0",
            "=:BTC-BTC:#{@to}:1000/1/0/5",
            "=:BTC-BTC:#{@to}:/1/0",
            # affiliates
            "=:BTC-BTC:#{@to}:1000:",
            "=:BTC-BTC:#{@to}:1000:rj",
            "=:BTC-BTC:#{@to}:1000:rj:",
            "=:BTC-BTC:#{@to}:1000::10",
            "=:BTC-BTC:#{@to}:1000:rj:010",
            "=:BTC-BTC:#{@to}:1000:rj:10001",
            "=:BTC-BTC:#{@to}:1000:rj/uws:10/20",
            "=:BTC-BTC:#{@to}:1000:rj:10:extra",
            # anything after it
            "=:BTC-BTC:#{@to}:1000 ",
            " =:BTC-BTC:#{@to}:1000",
            "=:BTC-BTC:#{@to}:1000\n",
            "=:BTC-BTC:#{@to}:1000|data",
            # not a swap at all
            "secure+:#{@to}",
            "OUT:ABC",
            "",
            nil,
            42
          ] do
        assert Memo.parse_swap(other) == {:error, :invalid_memo}, inspect(other)
      end
    end

    test "refuses the shortened and the wrapped swap memos seen on mainnet" do
      # test/fixtures/block_txs.json: a shortened asset, and a reference memo
      assert Memo.parse_swap(
               "=:b:bc1p2e3l03h5n0tkskg9hh2869wp0m7tjmlz7mvl8lk7zu34uzufhz0qlgfk2u:4978111"
             ) == {:error, :invalid_memo}

      assert Memo.parse_swap(
               "REFERENCE:BTC.BTC:=:e:sthor1v8ppstuf6e3x0r4glqc68d5jqcs2tf38v3kkv6:3091141304/0/20:sto/uws:0/1"
             ) == {:error, :invalid_memo}
    end

    test "a memo parses only if it is exactly the one build_swap/1 writes from what it parsed" do
      :rand.seed(:exsss, {68, 68, 68})

      {:ok, base} =
        Memo.build_swap(swap("BTC-BTC", 1_000, streaming: {1, 0}, affiliate: {"rj", 30}))

      alphabet = ~c"=:/|.-~+_ 01aZ\n"

      accepted =
        for _ <- 1..2_000, reduce: 0 do
          count ->
            at = :rand.uniform(byte_size(base) + 1) - 1
            noise = for _ <- 1..:rand.uniform(3), into: "", do: <<Enum.random(alphabet)>>
            {head, tail} = String.split_at(base, at)
            memo = head <> noise <> tail

            case Memo.parse_swap(memo) do
              {:ok, parsed} ->
                assert Memo.build_swap(parsed) == {:ok, memo}
                count + 1

              {:error, :invalid_memo} ->
                count
            end
        end

      # some mutations are other valid swaps (a digit added to the limit)
      assert accepted > 0
    end

    test "the destination parsed is the one written: never another address" do
      for seed <- 1..200 do
        to = "thor1" <> Base.encode32(<<seed::160>>, case: :lower, padding: false)
        {:ok, memo} = Memo.build_swap(Swap.new(asset("THOR.RUNE"), to, seed))

        assert {:ok, %Swap{destination: ^to, limit: ^seed, asset: %{id: "THOR.RUNE"}}} =
                 Memo.parse_swap(memo)
      end
    end
  end

  describe "parse/1" do
    test "still does not recognise a swap memo" do
      assert Memo.parse("=:BTC-BTC:#{@to}:1000") == {:error, :unsupported}
      assert Memo.parse(@mainnet) == {:error, :unsupported}
    end
  end
end
