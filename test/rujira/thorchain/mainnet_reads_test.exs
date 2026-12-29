defmodule Rujira.Thorchain.MainnetReadsTest do
  @moduledoc """
  `StreamingSwap`, `SwapQueue`, `Oracle`, `Quote` and `SecuredAsset` against
  THORNode's answers on mainnet (test/fixtures/thorchain/queries.json).

  Every query here reads through `Rujira.Cache`, whose stores and head are
  global, so this case runs sync and starts from an empty cache.
  """
  use Rujira.Test.CacheCase, async: false

  alias Rujira.Assets
  alias Rujira.Coin
  alias Rujira.Test.MockNode
  alias Rujira.Thorchain.Oracle
  alias Rujira.Thorchain.Quote
  alias Rujira.Thorchain.SecuredAsset
  alias Rujira.Thorchain.StreamingSwap
  alias Rujira.Thorchain.SwapQueue
  alias Thorchain.Common.Asset, as: CommonAsset
  alias Thorchain.Types.MsgSwap
  alias Thorchain.Types.OraclePrice
  alias Thorchain.Types.QueryOraclePriceRequest
  alias Thorchain.Types.QueryOraclePriceResponse
  alias Thorchain.Types.QueryOraclePricesRequest
  alias Thorchain.Types.QueryOraclePricesResponse
  alias Thorchain.Types.QueryQuoteSwapRequest
  alias Thorchain.Types.QueryQuoteSwapResponse
  alias Thorchain.Types.QuerySecuredAssetResponse
  alias Thorchain.Types.QuerySecuredAssetsRequest
  alias Thorchain.Types.QuerySecuredAssetsResponse
  alias Thorchain.Types.QueryStreamingSwapResponse
  alias Thorchain.Types.QueryStreamingSwapsRequest
  alias Thorchain.Types.QueryStreamingSwapsResponse
  alias Thorchain.Types.QuerySwapQueueRequest
  alias Thorchain.Types.QuerySwapQueueResponse
  alias Thorchain.Types.QuoteFees
  alias Thorchain.Types.SwapState

  # The height the fixture was read at.
  @height 29_308_600
  @metadata %{"x-cosmos-block-height" => "29308600"}
  @to "thor166n4w5039meulfa3p6ydg60ve6ueac7tlt0jws"
  @usdc "ETH-USDC-0XA0B86991C6218B36C1D19D4A2E9EB0CE3606EB48"

  defp fixture, do: "test/fixtures/thorchain/queries.json" |> File.read!() |> JSON.decode!()

  defp response(name, module) do
    fixture()
    |> get_in(["queries", name, "response"])
    |> Protobuf.JSON.from_decoded(module)
    |> then(fn {:ok, response} -> response end)
  end

  defp quote_response(name) do
    fixture()
    |> get_in(["queries", "quotes", name, "response"])
    |> Protobuf.JSON.from_decoded(QueryQuoteSwapResponse)
    |> then(fn {:ok, response} -> response end)
  end

  defp quote_error(name) do
    %{"status" => status, "message" => message} =
      get_in(fixture(), ["queries", "quotes", name, "error"])

    %GRPC.RPCError{status: status, message: message}
  end

  defp asset(id), do: Assets.from_string(id)

  test "the fixture is mainnet's, at one height" do
    fixture = fixture()

    assert fixture["network"] == "thorchain-1"
    assert fixture["height"] == @height
    assert fixture["queries"]["streaming_swaps"]["total"] == 69
    assert fixture["queries"]["swap_queue"]["total"] == 1026
  end

  describe "StreamingSwap" do
    setup do
      MockNode.expect(fn %QueryStreamingSwapsRequest{} ->
        {:ok, response("streaming_swaps", QueryStreamingSwapsResponse)}
      end)

      :ok
    end

    test "list/1 reads the swaps at the height" do
      assert {:ok, swaps} = StreamingSwap.list(height: @height)
      assert length(swaps) == 5

      assert_received {:mock_node, %QueryStreamingSwapsRequest{}, opts}
      assert Keyword.get(opts, :metadata) == @metadata
    end

    test "a swap whose first two sub-swaps failed" do
      assert {:ok, [swap | _]} = StreamingSwap.list(height: @height)

      assert swap == %StreamingSwap{
               id: "000000007A7522BF4A682D8CC5532603117037724D12A39D661107A1338B141C",
               tx_id: "000000007A7522BF4A682D8CC5532603117037724D12A39D661107A1338B141C",
               source_asset: asset("ZEC~ZEC"),
               target_asset: asset("BTC~BTC"),
               destination: "thor1ly5jnfp50u6pjtreu33svaj5sukrfdh9q6gvuq",
               interval: 0,
               quantity: 3,
               count: 2,
               initial_height: 29_307_982,
               last_height: 29_307_983,
               deposit: 55_806_963,
               in_amount: 0,
               out_amount: 0,
               trade_target: 942_018,
               failed_swaps: [0, 1],
               failed_swap_reasons: [
                 "emit asset 313494 less than price limit 314006",
                 "emit asset 313264 less than price limit 314006"
               ]
             }
    end

    test "a swap part of the way through, between secured assets" do
      assert {:ok, swaps} = StreamingSwap.list(height: @height)
      swap = Enum.find(swaps, &String.starts_with?(&1.id, "600A3B41"))

      assert swap.source_asset.type == :secured
      assert swap.source_asset.ticker == "USDC"
      assert swap.target_asset == asset(@usdc)
      assert {swap.interval, swap.quantity, swap.count} == {14_400, 7, 2}
      assert swap.deposit == 60_786_983_800
      assert swap.in_amount == 17_367_709_658
      assert swap.out_amount == 17_391_206_100
      assert swap.trade_target == 60_847_770_783
      assert swap.failed_swaps == []
    end

    test "a swap not yet started, and one between layer-1 assets" do
      assert {:ok, swaps} = StreamingSwap.list(height: @height)

      waiting = Enum.find(swaps, &(&1.source_asset.id == "THOR.RUNE"))
      assert {waiting.count, waiting.last_height, waiting.in_amount} == {0, 0, 0}
      assert waiting.target_asset.id == "THOR.TCY"

      layer_1 = Enum.find(swaps, &(&1.source_asset.id == "ETH.ETH"))
      assert layer_1.target_asset.id == "BTC.BTC"
      assert layer_1.failed_swaps == [1]
    end

    test "a second read at the same height is served from the cache" do
      assert {:ok, _} = StreamingSwap.list(height: @height)
      assert {:ok, _} = StreamingSwap.list(height: @height)

      assert_received {:mock_node, %QueryStreamingSwapsRequest{}, _}
      refute_received {:mock_node, %QueryStreamingSwapsRequest{}, _}
    end

    test "the Rujira.Thorchain facade exposes the opts arity" do
      assert {:ok, [%StreamingSwap{} | _]} = Rujira.Thorchain.streaming_swaps(height: @height)
    end

    test "new/1 refuses an empty or a malformed amount, and anything else" do
      [raw | _] = response("streaming_swaps", QueryStreamingSwapsResponse).streaming_swaps

      for field <- [:deposit, :in, :out, :trade_target], bad <- ["", "x", "-1"] do
        assert StreamingSwap.new(%{raw | field => bad}) == {:error, :invalid_amount},
               "#{field}=#{inspect(bad)}"
      end

      assert StreamingSwap.new(%{raw | tx_id: nil}) == {:error, :invalid_attrs}
      assert StreamingSwap.new(%QueryStreamingSwapsResponse{}) == {:error, :invalid_attrs}
      assert StreamingSwap.new(nil) == {:error, :invalid_attrs}
    end

    test "one malformed swap fails the list" do
      MockNode.expect(fn %QueryStreamingSwapsRequest{} ->
        {:ok,
         %QueryStreamingSwapsResponse{
           streaming_swaps: [
             %QueryStreamingSwapResponse{
               tx_id: "AB",
               source_asset: "BTC.BTC",
               target_asset: "ETH.ETH",
               deposit: "lots"
             }
           ]
         }}
      end)

      assert StreamingSwap.list(height: @height + 1) == {:error, :invalid_amount}
    end
  end

  describe "SwapQueue" do
    setup do
      MockNode.expect(fn %QuerySwapQueueRequest{} ->
        {:ok, response("swap_queue", QuerySwapQueueResponse)}
      end)

      :ok
    end

    test "list/1 reads the queue at the height" do
      assert {:ok, swaps} = SwapQueue.list(height: @height)
      assert length(swaps) == 6
      assert Enum.frequencies_by(swaps, & &1.type) == %{market: 2, limit: 4}

      assert_received {:mock_node, %QuerySwapQueueRequest{}, opts}
      assert Keyword.get(opts, :metadata) == @metadata
    end

    test "a market swap that is streaming, with its state" do
      assert {:ok, [swap | _]} = SwapQueue.list(height: @height)

      assert swap == %SwapQueue{
               id: "000000007A7522BF4A682D8CC5532603117037724D12A39D661107A1338B141C",
               tx_id: "000000007A7522BF4A682D8CC5532603117037724D12A39D661107A1338B141C",
               index: 0,
               type: :market,
               version: :v2,
               from: "thor1ly5jnfp50u6pjtreu33svaj5sukrfdh9q6gvuq",
               coin: Coin.new(asset("ZEC~ZEC"), 55_806_963),
               target_asset: asset("BTC~BTC"),
               destination: "thor1ly5jnfp50u6pjtreu33svaj5sukrfdh9q6gvuq",
               trade_target: 942_018,
               memo: "=:BTC~BTC:thor1ly5jnfp50u6pjtreu33svaj5sukrfdh9q6gvuq:942018/0/3",
               affiliate_address: nil,
               affiliate_basis_points: 0,
               aggregator: nil,
               aggregator_target_address: nil,
               aggregator_target_limit: nil,
               stream_quantity: 3,
               stream_interval: 0,
               initial_block_height: 29_307_982,
               state: %SwapQueue.State{
                 interval: 0,
                 quantity: 3,
                 ttl: 0,
                 count: 2,
                 last_height: 29_307_983,
                 deposit: 55_806_963,
                 withdrawn: 0,
                 in_amount: 0,
                 out_amount: 0,
                 intermediate_rune: 0,
                 failed_swaps: [0, 1],
                 failed_swap_reasons: [
                   "emit asset 313494 less than price limit 314006",
                   "emit asset 313264 less than price limit 314006"
                 ]
               }
             }
    end

    test "a limit swap between trade assets, not yet touched" do
      assert {:ok, swaps} = SwapQueue.list(height: @height)
      swap = Enum.find(swaps, &String.starts_with?(&1.id, "00012DC3"))

      assert swap.type == :limit

      assert swap.coin ==
               Coin.new(
                 asset("ETH~USDC-0XA0B86991C6218B36C1D19D4A2E9EB0CE3606EB48"),
                 5_065_634_400
               )

      assert swap.target_asset == asset("BASE~USDC-0X833589FCD6EDB6E08F4C7C32D4F71B54BDA02913")
      assert swap.target_asset.type == :trade
      assert swap.trade_target == 5_083_870_683
      assert {swap.stream_quantity, swap.stream_interval} == {0, 14_400}
      assert {swap.state.count, swap.state.in_amount, swap.state.last_height} == {0, 0, 0}
      assert String.starts_with?(swap.memo, "=<:BASE~USDC-")
    end

    test "a swap from a layer-1 inbound, with an affiliate" do
      assert {:ok, swaps} = SwapQueue.list(height: @height)
      swap = Enum.find(swaps, &String.starts_with?(&1.id, "2CF59B87"))

      assert swap.coin ==
               Coin.new(asset("TRON.USDT-TR7NHQJEKQXGTCI8Q8ZY4PL8OTSZGJLJ6T"), 100_000_000_000)

      assert swap.target_asset.id == "BTC.BTC"
      assert swap.affiliate_address == "thor1awn7l5a8u9a7mlypcsgevrjfe2gtyhjwnsng25"
      assert swap.affiliate_basis_points == 125
    end

    test "a market swap well under way" do
      assert {:ok, swaps} = SwapQueue.list(height: @height)
      swap = Enum.find(swaps, &String.starts_with?(&1.id, "6164E710"))

      assert swap.type == :market
      assert swap.stream_quantity == 720
      assert swap.state.count == 351
      assert swap.state.in_amount == 2_255_522_780
      assert swap.state.out_amount == 69_945_617_825
      assert swap.state.in_amount < swap.state.deposit
    end

    test "a swap to a secured asset" do
      assert {:ok, swaps} = SwapQueue.list(height: @height)

      assert Enum.any?(swaps, &(&1.target_asset.type == :secured))
    end

    test "a second read at the same height is served from the cache, also through the facade" do
      assert {:ok, _} = SwapQueue.list(height: @height)
      assert {:ok, [%SwapQueue{} | _]} = Rujira.Thorchain.swap_queue(height: @height)

      assert_received {:mock_node, %QuerySwapQueueRequest{}, _}
      refute_received {:mock_node, %QuerySwapQueueRequest{}, _}
    end

    test "new/1: a swap without state, as an older THORNode sends it" do
      [raw | _] = response("swap_queue", QuerySwapQueueResponse).swap_queue

      assert {:ok, %SwapQueue{state: nil, version: :v1}} =
               SwapQueue.new(%{raw | state: nil, version: :v1})
    end

    test "new/1 refuses what it cannot name" do
      [raw | _] = response("swap_queue", QuerySwapQueueResponse).swap_queue
      [coin] = raw.tx.coins

      for bad <- [
            %{raw | tx: nil},
            %{raw | tx: %{raw.tx | coins: []}},
            %{raw | tx: %{raw.tx | coins: [coin, coin]}},
            %{raw | tx: %{raw.tx | coins: [%{coin | asset: nil}]}},
            %{raw | target_asset: nil},
            %{raw | target_asset: %CommonAsset{chain: "", symbol: "BTC"}},
            %{
              raw
              | target_asset: %CommonAsset{chain: "BTC", symbol: "BTC", trade: true, synth: true}
            },
            %{raw | swap_type: 7},
            %MsgSwap{},
            nil
          ] do
        assert SwapQueue.new(bad) == {:error, :invalid_attrs}, inspect(bad, limit: 6)
      end

      assert SwapQueue.new(%{raw | trade_target: "x"}) == {:error, :invalid_amount}
      assert SwapQueue.new(%{raw | trade_target: ""}) == {:error, :invalid_amount}

      assert SwapQueue.new(%{raw | tx: %{raw.tx | coins: [%{coin | amount: "1.x"}]}}) ==
               {:error, :invalid_amount}

      assert SwapQueue.new(%{raw | state: %{raw.state | deposit: ""}}) ==
               {:error, :invalid_amount}

      assert SwapQueue.State.new(nil) == {:error, :invalid_attrs}

      assert {:ok, %SwapQueue.State{}} =
               SwapQueue.State.new(%SwapState{
                 deposit: "0",
                 withdrawn: "0",
                 in: "0",
                 out: "0",
                 intermediate_rune: "0"
               })
    end
  end

  describe "Oracle" do
    test "list/1 reads every price at the height" do
      MockNode.expect(fn %QueryOraclePricesRequest{} ->
        {:ok, response("oracle_prices", QueryOraclePricesResponse)}
      end)

      assert {:ok, prices} = Oracle.list(height: @height)
      assert length(prices) == 15

      assert Enum.find(prices, &(&1.id == "BTC")) ==
               %Oracle{id: "BTC", ticker: "BTC", asset: nil, price: Decimal.new("48319.58735")}

      assert Enum.find(prices, &(&1.id == "RUNE")).price == Decimal.new("0.4825")
      assert Enum.find(prices, &(&1.id == "DOGE")).price == Decimal.new("0.04621")

      assert_received {:mock_node, %QueryOraclePricesRequest{}, opts}
      assert Keyword.get(opts, :metadata) == @metadata

      assert {:ok, ^prices} = Rujira.Thorchain.oracle_prices(height: @height)
      refute_received {:mock_node, %QueryOraclePricesRequest{}, _}
    end

    test "get/2 reads one price at the height" do
      MockNode.expect(fn %QueryOraclePriceRequest{symbol: "BTC"} ->
        {:ok, response("oracle_price", QueryOraclePriceResponse)}
      end)

      assert {:ok, %Oracle{id: "BTC", ticker: "BTC", price: price}} =
               Oracle.get("BTC", height: @height)

      assert price == Decimal.new("48319.58735")

      assert_received {:mock_node, %QueryOraclePriceRequest{symbol: "BTC"}, opts}
      assert Keyword.get(opts, :metadata) == @metadata

      assert {:ok, %Oracle{id: "BTC"}} = Rujira.Thorchain.oracle_price("BTC", height: @height)
      refute_received {:mock_node, %QueryOraclePriceRequest{}, _}
    end

    test "a symbol the oracle does not price is not_found" do
      %{"status" => status, "message" => message} =
        get_in(fixture(), ["queries", "oracle_price_unknown", "error"])

      MockNode.expect(fn %QueryOraclePriceRequest{symbol: "NOPE"} ->
        {:error, %GRPC.RPCError{status: status, message: message}}
      end)

      assert Oracle.get("NOPE", height: @height) == {:error, :not_found}
    end

    test "any other node error is handed back unchanged" do
      error = %GRPC.RPCError{status: 14, message: "unavailable"}
      MockNode.expect(fn %QueryOraclePriceRequest{} -> {:error, error} end)

      assert Oracle.get("BTC", height: @height) == {:error, error}

      MockNode.expect(fn %QueryOraclePriceRequest{} -> {:error, :timeout} end)
      assert Oracle.get("ETH", height: @height) == {:error, :timeout}
    end

    test "an answer without a price is not_found, and a symbol that is not a string invalid" do
      MockNode.expect(fn %QueryOraclePriceRequest{} -> {:ok, %QueryOraclePriceResponse{}} end)

      assert Oracle.get("BTC", height: @height) == {:error, :not_found}
      assert Oracle.get(nil, height: @height) == {:error, :invalid_id}
    end

    test "new/1 refuses an empty or a malformed price, and a price without a symbol" do
      assert Oracle.new(%OraclePrice{symbol: "BTC", price: ""}) == {:error, :invalid_decimal}
      assert Oracle.new(%OraclePrice{symbol: "BTC", price: "high"}) == {:error, :invalid_decimal}
      assert Oracle.new(%OraclePrice{symbol: "", price: "1"}) == {:error, :invalid_attrs}
      assert Oracle.new(nil) == {:error, :invalid_attrs}
    end
  end

  describe "SecuredAsset" do
    setup do
      MockNode.expect(fn %QuerySecuredAssetsRequest{} ->
        {:ok, response("secured_assets", QuerySecuredAssetsResponse)}
      end)

      :ok
    end

    test "list/1 reads every secured asset at the height" do
      assert {:ok, assets} = SecuredAsset.list(height: @height)
      assert length(assets) == 41
      assert Enum.all?(assets, &(&1.asset.type == :secured))

      assert Enum.find(assets, &(&1.id == "BTC-BTC")) == %SecuredAsset{
               id: "BTC-BTC",
               asset: asset("BTC-BTC"),
               supply: 3_075_508_312,
               depth: 3_075_508_312
             }

      assert_received {:mock_node, %QuerySecuredAssetsRequest{}, opts}
      assert Keyword.get(opts, :metadata) == @metadata
    end

    test "from_id/2 finds one in the list it reads, through the facade too" do
      assert {:ok, %SecuredAsset{id: "ETH-ETH", supply: 28_279_506_526}} =
               SecuredAsset.from_id("ETH-ETH", height: @height)

      assert {:ok, %SecuredAsset{id: "ETH-ETH"}} =
               Rujira.Thorchain.secured_asset_from_id("ETH-ETH", height: @height)

      assert {:ok, [%SecuredAsset{} | _]} = Rujira.Thorchain.secured_assets(height: @height)
      assert SecuredAsset.from_id("NOPE-NOPE", height: @height) == {:error, :not_found}

      assert_received {:mock_node, %QuerySecuredAssetsRequest{}, _}
      refute_received {:mock_node, %QuerySecuredAssetsRequest{}, _}
    end

    test "new/1 refuses an empty or a malformed amount" do
      raw = %QuerySecuredAssetResponse{asset: "BTC-BTC", supply: "1", depth: "1"}

      assert {:ok, %SecuredAsset{supply: 1, depth: 1}} = SecuredAsset.new(raw)
      assert SecuredAsset.new(%{raw | supply: ""}) == {:error, :invalid_amount}
      assert SecuredAsset.new(%{raw | depth: "x"}) == {:error, :invalid_amount}
      assert SecuredAsset.new(%{raw | asset: nil}) == {:error, :invalid_attrs}
      assert SecuredAsset.new(nil) == {:error, :invalid_attrs}
    end
  end

  describe "Quote" do
    test "a layer-1 swap to RUNE: the request sent and the quote read" do
      MockNode.expect(fn %QueryQuoteSwapRequest{} -> {:ok, quote_response("l1_to_rune")} end)

      assert {:ok, %Quote{} = quote} =
               Quote.swap(
                 [
                   from_asset: "ETH.ETH",
                   to_asset: asset("THOR.RUNE"),
                   amount: 100_000_000,
                   destination: @to
                 ],
                 height: @height
               )

      assert_received {:mock_node, request, opts}
      assert Keyword.get(opts, :metadata) == @metadata

      assert request == %QueryQuoteSwapRequest{
               from_asset: "ETH.ETH",
               to_asset: "THOR.RUNE",
               amount: "100000000",
               destination: @to
             }

      assert quote.expected_amount_out == 320_126_114_962
      assert quote.memo == "=:r:#{@to}"

      assert quote.fees == %Quote.Fees{
               asset: asset("THOR.RUNE"),
               affiliate: 0,
               outbound: 0,
               liquidity: 320_446_561,
               total: 320_446_561,
               slippage_bps: 9,
               total_bps: 9
             }

      assert quote.expiry == DateTime.from_unix!(1_798_548_063)
      assert quote.max_streaming_quantity == 1
      assert quote.warning =~ "Do not cache this response"
      assert quote.notes =~ "inbound_address"
      # a layer-1 inbound is sent to a vault, through a router for a token
      assert is_binary(quote.inbound_address)
      assert quote.gas_rate_units == "gwei"
      assert is_integer(quote.recommended_gas_rate)
    end

    test "a streaming swap between secured assets, sent as a MsgDeposit" do
      MockNode.expect(fn %QueryQuoteSwapRequest{} ->
        {:ok, quote_response("secured_streaming")}
      end)

      params = %{
        from_asset: "ETH-ETH",
        to_asset: @usdc,
        amount: 1_000_000_000,
        destination: @to,
        streaming_interval: 1,
        streaming_quantity: 0
      }

      assert {:ok, quote} = Quote.swap(params, height: @height)

      assert_received {:mock_node,
                       %QueryQuoteSwapRequest{streaming_interval: "1", streaming_quantity: "0"},
                       _}

      assert quote.expected_amount_out == 1_541_073_144_100
      assert quote.fees.asset == asset(@usdc)
      assert quote.fees.liquidity == 3_237_054_800
      assert quote.fees.slippage_bps == 20
      assert quote.memo == "=:ETH-USDC:#{@to}:0/1/0"
      assert {quote.inbound_address, quote.router} == {nil, nil}
      assert quote.max_streaming_quantity == 7
      assert {quote.streaming_swap_blocks, quote.streaming_swap_seconds} == {6, 36}
      assert {quote.outbound_delay_blocks, quote.outbound_delay_seconds} == {31, 186}
      assert quote.dust_threshold == 1_000
      assert quote.recommended_min_amount_in == 0
      assert quote.recommended_gas_rate == 15
    end

    test "an affiliate and a tolerance: the affiliate's fee and the limit in the memo" do
      MockNode.expect(fn %QueryQuoteSwapRequest{} ->
        {:ok, quote_response("with_affiliate_and_tolerance")}
      end)

      assert {:ok, quote} =
               Rujira.Thorchain.quote_swap(
                 [
                   from_asset: "ETH-ETH",
                   to_asset: @usdc,
                   amount: 100_000_000,
                   destination: @to,
                   affiliate: "rj",
                   affiliate_bps: 10,
                   liquidity_tolerance_bps: 100
                 ],
                 height: @height
               )

      assert_received {:mock_node,
                       %QueryQuoteSwapRequest{
                         affiliate: "rj",
                         affiliate_bps: "10",
                         liquidity_tolerance_bps: "100"
                       }, _}

      assert quote.fees.affiliate == 154_205_223
      assert quote.fees.total == 463_433_923
      assert quote.fees.total_bps == 29
      assert quote.memo == "=:ETH-USDC:#{@to}:152510507500:rj:10"
    end

    test "RUNE to a layer-1 asset has an outbound fee, and no gas rate to recommend" do
      MockNode.expect(fn %QueryQuoteSwapRequest{} -> {:ok, quote_response("rune_to_l1")} end)

      assert {:ok, quote} =
               Quote.swap(
                 [from_asset: "THOR.RUNE", to_asset: "ETH.ETH", amount: 100_000_000_000],
                 height: @height
               )

      assert quote.expected_amount_out == 31_138_745
      assert quote.fees.outbound == 16_144
      assert quote.fees.total == 47_340
      assert quote.recommended_min_amount_in == 164_942_235

      assert {quote.dust_threshold, quote.recommended_gas_rate, quote.gas_rate_units} ==
               {nil, nil, nil}
    end

    test "without a destination the quote has no memo" do
      MockNode.expect(fn %QueryQuoteSwapRequest{} -> {:ok, quote_response("no_destination")} end)

      assert {:ok, %Quote{memo: nil, expected_amount_out: 320_126_114_962}} =
               Quote.swap([from_asset: "ETH.ETH", to_asset: "THOR.RUNE", amount: 100_000_000],
                 height: @height
               )

      assert_received {:mock_node, %QueryQuoteSwapRequest{destination: ""}, _}
    end

    test "a swap THORNode will not quote is the node's own error" do
      for name <- ~w(trading_halted too_small unknown_asset at_past_height) do
        Rujira.Cache.invalidate_all()
        error = quote_error(name)
        MockNode.expect(fn %QueryQuoteSwapRequest{} -> {:error, error} end)

        assert Quote.swap([from_asset: "BTC.BTC", to_asset: "THOR.RUNE", amount: 1],
                 height: @height
               ) ==
                 {:error, error},
               name
      end

      assert quote_error("at_past_height").message =~ "stale state"
      assert quote_error("trading_halted").message =~ "trading is halted"
      assert quote_error("too_small").message =~ "dust threshold"
    end

    test "the same quote at the same height is read once; another amount is another read" do
      MockNode.expect(fn %QueryQuoteSwapRequest{} -> {:ok, quote_response("l1_to_rune")} end)
      params = [from_asset: "ETH.ETH", to_asset: "THOR.RUNE", amount: 100_000_000]

      assert {:ok, quote} = Quote.swap(params, height: @height)
      assert {:ok, ^quote} = Quote.swap(Map.new(params), height: @height)
      assert_received {:mock_node, %QueryQuoteSwapRequest{}, _}
      refute_received {:mock_node, %QueryQuoteSwapRequest{}, _}

      assert {:ok, _} = Quote.swap(Keyword.put(params, :amount, 2), height: @height)
      assert_received {:mock_node, %QueryQuoteSwapRequest{amount: "2"}, _}
    end

    test "params that name no swap never reach the node" do
      good = [from_asset: "ETH.ETH", to_asset: "THOR.RUNE", amount: 1]

      for bad <- [
            Keyword.delete(good, :from_asset),
            Keyword.delete(good, :to_asset),
            Keyword.delete(good, :amount),
            Keyword.put(good, :amount, "1"),
            Keyword.put(good, :amount, 1.5),
            Keyword.put(good, :amount, -1),
            Keyword.put(good, :from_asset, ""),
            Keyword.put(good, :to_asset, :rune),
            Keyword.put(good, :streaming_interval, -1),
            Keyword.put(good, :affiliate_bps, 1.5),
            Keyword.put(good, :destination, :me),
            nil,
            "ETH.ETH",
            %Quote{}
          ] do
        assert Quote.swap(bad, height: @height) == {:error, :invalid_attrs}, inspect(bad)
      end

      refute_received {:mock_node, _, _}
    end

    test "new/1 refuses a quote without its amount or its fees" do
      raw = quote_response("l1_to_rune")

      assert {:ok, %Quote{}} = Quote.new(raw)
      assert Quote.new(%{raw | expected_amount_out: ""}) == {:error, :invalid_amount}
      assert Quote.new(%{raw | expected_amount_out: "x"}) == {:error, :invalid_amount}
      assert Quote.new(%{raw | fees: nil}) == {:error, :invalid_attrs}
      assert Quote.new(%{raw | fees: %QuoteFees{asset: ""}}) == {:error, :invalid_attrs}
      assert Quote.new(%{raw | fees: %{raw.fees | total: ""}}) == {:error, :invalid_amount}
      assert Quote.new(%{raw | fees: %{raw.fees | liquidity: "x"}}) == {:error, :invalid_amount}
      assert Quote.new(%{raw | recommended_gas_rate: "fast"}) == {:error, :invalid_integer}
      assert Quote.new(%{raw | dust_threshold: "x"}) == {:error, :invalid_amount}
      assert Quote.new(%{raw | expiry: 10 ** 30}) == {:error, :invalid_time}
      assert Quote.new(nil) == {:error, :invalid_attrs}

      # THORNode leaves the affiliate and outbound fee out of a quote with none
      assert {:ok, %Quote{fees: %Quote.Fees{affiliate: 0, outbound: 0}}} =
               Quote.new(%{raw | fees: %{raw.fees | affiliate: "", outbound: ""}})
    end
  end
end
