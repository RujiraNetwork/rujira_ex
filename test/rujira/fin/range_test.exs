defmodule Rujira.Fin.RangeTest do
  @moduledoc """
  Every range read goes through `Rujira.Cache`, whose stores and head are
  global, so this case runs sync and starts from an empty cache.
  """
  use Rujira.Test.CacheCase, async: false

  alias Rujira.Fin.Range
  alias Rujira.Fin.Range.Dynamic
  alias Rujira.Fin.Range.Dynamic.Params
  alias Rujira.Fin.Range.Fixed
  alias Rujira.Test.MockNode

  @height 500
  @metadata %{"x-cosmos-block-height" => "500"}

  @pair %{
    address: "thor1pair",
    token_quote: "eth-usdc-0xabc",
    token_base: "gaia-atom"
  }

  describe "new/2" do
    test "parses a fixed range from an upgraded contract, which sends no skew" do
      attrs = %{
        "idx" => "5",
        "owner" => "thor1owner",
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

      assert {:ok, %Range{range: %Fixed{skew: nil, base: 1000, fees_quote: 20} = fixed}} =
               Range.new(@pair, attrs)

      assert Decimal.equal?(fixed.spread, Decimal.new("0.01"))
    end

    test "parses the fixed arm of the response union" do
      attrs = %{
        "idx" => "5",
        "owner" => "thor1owner",
        "high" => "2.0",
        "low" => "1.0",
        "skew" => "-0.1",
        "spread" => "0.01",
        "fee" => "0.003",
        "base" => "1000",
        "quote" => "2000",
        "price" => "1.5",
        "ask" => "1.52",
        "bid" => "1.48",
        "fees" => ["10", "20"]
      }

      assert {:ok, %Range{} = range} = Range.new(@pair, attrs)
      assert range.id == "thor1pair/5"
      assert range.idx == 5
      assert range.pair == "thor1pair"
      assert range.owner == "thor1owner"

      assert %Fixed{base: 1000, quote: 2000, fees_base: 10, fees_quote: 20} = range.range
      assert Decimal.equal?(range.range.high, Decimal.new("2.0"))
      assert Decimal.equal?(range.range.skew, Decimal.new("-0.1"))
      assert Decimal.equal?(range.range.price, Decimal.new("1.5"))
    end

    test "parses the dynamic arm, whose params arrive flattened" do
      attrs = %{
        "idx" => "9",
        "owner" => "thor1owner",
        "min_profit" => "0.01",
        "claimable_share" => "0.5",
        "bid_depth" => "0.1",
        "ask_depth" => "0.2",
        "skew" => "1.5",
        "reanchor_aep_on_sellout" => true,
        "base" => "1000",
        "quote" => "2000",
        "claimable_base" => "10",
        "claimable_quote" => "20",
        "cost_basis" => "100000",
        "aep" => "100"
      }

      assert {:ok, %Range{} = range} = Range.new(@pair, attrs)
      assert range.id == "thor1pair/dynamic/9"
      assert range.idx == 9
      assert range.owner == "thor1owner"

      assert %Dynamic{base: 1000, quote: 2000, claimable_base: 10, claimable_quote: 20} =
               range.range

      assert Decimal.equal?(range.range.aep, Decimal.new("100"))
      assert Decimal.equal?(range.range.cost_basis, Decimal.new("100000"))

      assert %Params{reanchor_aep_on_sellout: true} = range.range.params
      assert Decimal.equal?(range.range.params.min_profit, Decimal.new("0.01"))
      assert Decimal.equal?(range.range.params.skew, Decimal.new("1.5"))
    end

    test "accepts reanchor_aep_on_sellout as a string, as events encode it" do
      assert {:ok, %Params{reanchor_aep_on_sellout: false}} =
               Params.new(%{
                 "min_profit" => "0",
                 "claimable_share" => "0",
                 "bid_depth" => "0",
                 "ask_depth" => "0",
                 "skew" => "1",
                 "reanchor_aep_on_sellout" => "false"
               })
    end

    test "an unrecognised response shape is an error, not a raise" do
      assert {:error, :invalid_attrs} = Range.new(@pair, %{"idx" => "1", "owner" => "thor1owner"})
    end
  end

  describe "list/3" do
    test "returns both kinds when the contract has both" do
      MockNode.expect(fn
        %{"ranges" => %{"dynamic" => _}} -> MockNode.ok(%{"ranges" => [dynamic_response()]})
        %{"ranges" => _} -> MockNode.ok(%{"ranges" => [fixed_response()]})
      end)

      assert {:ok, [%Range{idx: 5, range: %Fixed{}}, %Range{idx: 9, range: %Dynamic{}}]} =
               Range.list(@pair)
    end

    test "counts a fixed range once when the contract has no dynamic ranges" do
      # A build without dynamic ranges ignores the `dynamic` selector and answers
      # with fixed ranges, which the fixed arm has already returned.
      MockNode.expect(fn _ -> MockNode.ok(%{"ranges" => [fixed_response()]}) end)

      assert {:ok, [%Range{idx: 5, range: %Fixed{}}]} = Range.list(@pair)
    end

    test "does not attribute those fixed ranges to the owner filter" do
      # That answer ignores `owner` too, so it carries ranges the filter excludes.
      MockNode.expect(fn
        %{"ranges" => %{"dynamic" => _}} -> MockNode.ok(%{"ranges" => [fixed_response()]})
        %{"ranges" => _} -> MockNode.ok(%{"ranges" => []})
      end)

      assert {:ok, []} = Range.list(@pair, "thor1other")
    end

    test "a genuine failure on the dynamic arm still propagates" do
      MockNode.expect(fn
        %{"ranges" => %{"dynamic" => _}} -> {:error, not_found()}
        %{"ranges" => _} -> MockNode.ok(%{"ranges" => [fixed_response()]})
      end)

      assert {:error, %GRPC.RPCError{message: "NotFound: query wasm contract failed"}} =
               Range.list(@pair)
    end
  end

  describe "list_all/3" do
    test "the named pairs' configs are fetched concurrently, not one at a time" do
      counter = :atomics.new(1, signed: false)

      MockNode.expect(fn
        %{"config" => _} ->
          :atomics.add(counter, 1, 1)
          # A sequential fetch would deadlock here forever, since the second
          # leg only starts once the first one returns.
          await_both_legs(counter)
          MockNode.ok(pair_config())

        %{"ranges" => _} ->
          MockNode.ok(%{"ranges" => []})
      end)

      assert {:ok, []} = Range.list_all(nil, ["thor1paira", "thor1pairb"], height: @height)
    end
  end

  describe "load/2" do
    test "a bare index asks only the fixed query" do
      MockNode.expect(fn
        %{"range" => %{"dynamic" => _}} -> flunk("the dynamic query was issued for a bare index")
        %{"range" => "5"} -> MockNode.ok(fixed_response())
      end)

      assert {:ok, %Range{id: "thor1pair/5", idx: 5, range: %Fixed{}}} = Range.load(@pair, 5)
    end

    test "a dynamic index asks only the dynamic query" do
      MockNode.expect(fn
        %{"range" => %{"dynamic" => "9"}} -> MockNode.ok(dynamic_response())
        %{"range" => _} -> flunk("the fixed query was issued for a dynamic index")
      end)

      assert {:ok, %Range{id: "thor1pair/dynamic/9", idx: 9, range: %Dynamic{}}} =
               Range.load(@pair, {:dynamic, 9})
    end

    test "an index the named kind does not hold is :not_found, not a placeholder" do
      MockNode.expect(fn _ -> {:error, not_found()} end)

      assert {:error, :not_found} = Range.load(@pair, 5)
      assert {:error, :not_found} = Range.load(@pair, {:dynamic, 5})
    end

    test "a missing index is cached, so a second read does not re-ask the node" do
      MockNode.expect(fn _ -> {:error, not_found()} end)

      assert {:error, :not_found} = Range.load(@pair, 5)
      assert {:error, :not_found} = Range.load(@pair, 5)
      assert {:error, :not_found} = Range.load(@pair, {:dynamic, 5})
      assert {:error, :not_found} = Range.load(@pair, {:dynamic, 5})

      # One read per kind - the fixed and the dynamic query are separate keys.
      assert_received {:mock_node, _, _}
      assert_received {:mock_node, _, _}
      refute_received {:mock_node, _, _}
    end

    test "asking a contract without dynamic ranges for one is an error, not a miss" do
      # It reads `{"range": {"dynamic": "5"}}` as a bare index and cannot parse
      # it. Nothing constructs such an id for that contract, so this surfaces
      # rather than being folded into a placeholder.
      MockNode.expect(fn _ -> {:error, parse_error()} end)

      assert {:error, %GRPC.RPCError{status: 2}} = Range.load(@pair, {:dynamic, 5})
    end

    test "a genuine failure propagates" do
      MockNode.expect(fn _ -> {:error, vm_error()} end)

      assert {:error, %GRPC.RPCError{status: 2}} = Range.load(@pair, 5)
    end
  end

  describe "from_id/1" do
    test "a dynamic id round-trips to the dynamic query, reading the pair's config for nothing" do
      MockNode.expect(fn
        %{"config" => _} -> flunk("the pair's config was read to resolve a range id")
        %{"range" => %{"dynamic" => "9"}} -> MockNode.ok(dynamic_response())
      end)

      assert {:ok, %Range{id: "thor1dynid/dynamic/9", idx: 9, range: %Dynamic{}}} =
               Range.from_id("thor1dynid/dynamic/9")
    end

    test "a bare id round-trips to the fixed query" do
      MockNode.expect(fn
        %{"config" => _} -> flunk("the pair's config was read to resolve a range id")
        %{"range" => "5"} -> MockNode.ok(fixed_response())
      end)

      assert {:ok, %Range{id: "thor1fixid/5", idx: 5, range: %Fixed{}}} =
               Range.from_id("thor1fixid/5")
    end

    test "an id the contract does not hold is :not_found" do
      MockNode.expect(fn _ -> {:error, not_found()} end)

      assert {:error, :not_found} = Range.from_id("thor1missing/5")
    end

    test "any other shape is invalid" do
      for id <- ["thor1pair", "thor1pair/5/9", "thor1pair/fixed/5", "thor1pair/x"] do
        assert {:error, _} = Range.from_id(id)
      end
    end
  end

  describe "query_ranges/3" do
    test "a height read carries the block-height metadata into the ranges query" do
      MockNode.expect(fn %{"ranges" => _} -> MockNode.ok(%{"ranges" => []}) end)

      assert {:ok, []} = Range.query_ranges("thor1pair", nil, height: @height)
      assert_received {:mock_node, _request, opts}
      assert Keyword.get(opts, :metadata) == @metadata
    end

    test "a second read at the same height is served from the cache" do
      MockNode.expect(fn %{"ranges" => _} -> MockNode.ok(%{"ranges" => []}) end)

      assert {:ok, []} = Range.query_ranges("thor1pair", nil, height: @height)
      assert {:ok, []} = Range.query_ranges("thor1pair", nil, height: @height)

      assert_received {:mock_node, _, _}
      refute_received {:mock_node, _, _}
    end

    test "another height is another fact, so it reaches the node again" do
      MockNode.expect(fn %{"ranges" => _} -> MockNode.ok(%{"ranges" => []}) end)

      assert {:ok, []} = Range.query_ranges("thor1pair", nil, height: @height)
      assert {:ok, []} = Range.query_ranges("thor1pair", nil, height: @height - 1)

      assert_received {:mock_node, _, _}
      assert_received {:mock_node, _, _}
    end

    test "the owner filter is part of the key, not of the answer" do
      MockNode.expect(fn %{"ranges" => _} -> MockNode.ok(%{"ranges" => []}) end)

      assert {:ok, []} = Range.query_ranges("thor1pair", nil, height: @height)
      assert {:ok, []} = Range.query_ranges("thor1pair", "thor1owner", height: @height)

      assert_received {:mock_node, _, _}
      assert_received {:mock_node, _, _}
    end

    test "an error is never cached, so the next read retries it" do
      MockNode.expect(fn %{"ranges" => _} -> {:error, vm_error()} end)

      assert {:error, %GRPC.RPCError{}} = Range.query_ranges("thor1pair", nil, height: @height)

      MockNode.expect(fn %{"ranges" => _} -> MockNode.ok(%{"ranges" => []}) end)

      assert {:ok, []} = Range.query_ranges("thor1pair", nil, height: @height)
    end

    test "a heightless read is at the head, and has none before the first advance" do
      MockNode.expect(fn %{"ranges" => _} -> MockNode.ok(%{"ranges" => []}) end)

      assert {:ok, []} = Range.query_ranges("thor1pair", nil)

      reset_cache()
      assert {:error, :no_head} = Range.query_ranges("thor1pair", nil)
    end
  end

  describe "query/3" do
    test "a single range is served from the cache on a second read" do
      MockNode.expect(fn %{"range" => "5"} -> MockNode.ok(fixed_response()) end)

      assert {:ok, _} = Range.query("thor1pair", 5, height: @height)
      assert {:ok, _} = Range.query("thor1pair", 5, height: @height)

      assert_received {:mock_node, _, _}
      refute_received {:mock_node, _, _}
    end

    test "a dynamic range is a key of its own" do
      MockNode.expect(fn
        %{"range" => %{"dynamic" => "5"}} -> MockNode.ok(dynamic_response())
        %{"range" => "5"} -> MockNode.ok(fixed_response())
      end)

      assert {:ok, _} = Range.query("thor1pair", 5, height: @height)
      assert {:ok, _} = Range.query_dynamic("thor1pair", 5, height: @height)

      assert_received {:mock_node, _, _}
      assert_received {:mock_node, _, _}
    end
  end

  describe "totals/1" do
    test "a fixed range counts uncollected fees" do
      assert {1010, 2020} =
               Fixed.totals(%Fixed{base: 1000, quote: 2000, fees_base: 10, fees_quote: 20})
    end

    test "a dynamic range counts segregated profit" do
      assert {1010, 2020} =
               Dynamic.totals(%Dynamic{
                 base: 1000,
                 quote: 2000,
                 claimable_base: 10,
                 claimable_quote: 20
               })
    end
  end

  defp await_both_legs(counter, attempts \\ 100)

  defp await_both_legs(_counter, 0),
    do: flunk("second config leg never started - fetch is not concurrent")

  defp await_both_legs(counter, attempts) do
    if :atomics.get(counter, 1) >= 2 do
      :ok
    else
      Process.sleep(5)
      await_both_legs(counter, attempts - 1)
    end
  end

  # --- Fixtures ---

  # The pair's own address is filled in by `Rujira.Contracts.get/2`, so one
  # config serves every pair the test names.
  defp pair_config do
    %{
      "address" => "thor1pair",
      "market_makers" => [],
      "denoms" => ["gaia-atom", "eth-usdc-0xabc"],
      "oracles" => [],
      "tick" => 6,
      "fee_taker" => "0.0015",
      "fee_maker" => "0.00075",
      "fee_address" => "thor1fee"
    }
  end

  # What a build without dynamic ranges answers for `{"range": {"dynamic": "5"}}`,
  # which it reads as a bare index: its own `StdError::ParseErr`, carrying the
  # node's `: query wasm contract failed` suffix. serde_json_wasm keeps it terse.
  defp parse_error do
    %GRPC.RPCError{
      status: 2,
      message:
        "Error parsing into type rujira_fin::msg::QueryMsg: Invalid type: " <>
          "query wasm contract failed"
    }
  end

  defp vm_error do
    %GRPC.RPCError{
      status: 2,
      message: "codespace wasm code 29: wasmvm error: Error calling the VM"
    }
  end

  defp not_found do
    %GRPC.RPCError{status: 2, message: "NotFound: query wasm contract failed"}
  end

  defp fixed_response do
    %{
      "idx" => "5",
      "owner" => "thor1owner",
      "high" => "2.0",
      "low" => "1.0",
      "skew" => "-0.1",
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

  defp dynamic_response do
    %{
      "idx" => "9",
      "owner" => "thor1owner",
      "min_profit" => "0.01",
      "claimable_share" => "0.5",
      "bid_depth" => "0.1",
      "ask_depth" => "0.2",
      "skew" => "1.5",
      "reanchor_aep_on_sellout" => true,
      "base" => "1000",
      "quote" => "2000",
      "claimable_base" => "10",
      "claimable_quote" => "20",
      "cost_basis" => "100000",
      "aep" => "100"
    }
  end
end
