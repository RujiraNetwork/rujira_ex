defmodule Rujira.Ghost.Credit.LiquidateMsgTest do
  # A token-factory denom reads its metadata unless told not to, and that is
  # cached globally, so this case runs sync and starts from an empty cache.
  use Rujira.Test.CacheCase, async: false

  alias Rujira.Assets
  alias Rujira.Coin
  alias Rujira.Ghost
  alias Rujira.Ghost.Credit
  alias Rujira.Ghost.Credit.LiquidateMsg
  alias Rujira.Ghost.Credit.LiquidateMsg.Execute
  alias Rujira.Ghost.Credit.LiquidateMsg.Repay
  alias Rujira.Test.MockNode

  doctest Rujira.Ghost.Credit, only: [liquidate: 2]
  doctest Rujira.Ghost.Credit.LiquidateMsg.Execute

  @usdc "eth-usdc-0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48"
  @fin "thor1dwsnlqw3lfhamc5dz3r57hlsppx3a2n2d7kppccxfdhfazjh06rs5077sz"
  @swap %{"swap" => %{"min_return" => "990"}}

  defp coin(denom, amount) do
    {:ok, asset} = Assets.from_denom(denom, metadata: false)
    Coin.new(asset, amount)
  end

  defp node_down do
    MockNode.expect(fn _request ->
      {:error, %GRPC.RPCError{status: 14, message: "upstream connect error"}}
    end)
  end

  describe "Credit.liquidate/2" do
    test "has the registry's wire shape" do
      {:ok, execute} = Execute.from_term(@fin, @swap, [coin("btc-btc", 1_000)])
      {:ok, repay} = Repay.new(@usdc)

      assert Credit.liquidate("thor1account", [execute, repay]) ==
               {:ok,
                %{
                  "liquidate" => %{
                    "addr" => "thor1account",
                    "msgs" => [
                      %{
                        "execute" => %{
                          "contract_addr" => @fin,
                          "msg" => @swap |> JSON.encode!() |> Base.encode64(),
                          "funds" => [%{"denom" => "btc-btc", "amount" => "1000"}]
                        }
                      },
                      %{"repay" => @usdc}
                    ]
                  }
                }}
    end

    # The bytes our own builder for the registry produces for the same route
    # (string keys, `JSON.encode!/1`), pinned.
    test "encodes to the bytes of the builder it was ported from" do
      {:ok, execute} = Execute.from_term(@fin, @swap, [coin("btc-btc", 1_000)])
      {:ok, repay} = Repay.new(@usdc)
      {:ok, msg} = Credit.liquidate("thor1account", [execute, repay])

      assert JSON.encode!(msg) ==
               ~s({"liquidate":{"addr":"thor1account","msgs":[{"execute":{"contract_addr":"#{@fin}",) <>
                 ~s("funds":[{"amount":"1000","denom":"btc-btc"}],) <>
                 ~s("msg":"eyJzd2FwIjp7Im1pbl9yZXR1cm4iOiI5OTAifX0="}},{"repay":"#{@usdc}"}]}})
    end

    test "keeps the steps in order, and takes none" do
      {:ok, a} = Repay.new("btc-btc")
      {:ok, b} = Repay.new("eth-eth")
      {:ok, c} = Repay.new("rune")

      assert {:ok, %{"liquidate" => %{"msgs" => msgs}}} = Credit.liquidate("thor1a", [a, b, c])
      assert msgs == [%{"repay" => "btc-btc"}, %{"repay" => "eth-eth"}, %{"repay" => "rune"}]

      assert Credit.liquidate("thor1a", []) ==
               {:ok, %{"liquidate" => %{"addr" => "thor1a", "msgs" => []}}}
    end

    test "fails on the first step it cannot write" do
      {:ok, good} = Repay.new("btc-btc")
      no_denom = %Repay{asset: Assets.from_string("BTC.BTC")}

      assert Credit.liquidate("thor1a", [good, no_denom]) == {:error, :no_native_denom}

      assert Credit.liquidate("thor1a", [good, %{"repay" => "btc-btc"}]) ==
               {:error, :invalid_attrs}
    end

    test "rejects anything but an address and a list" do
      assert Credit.liquidate(nil, []) == {:error, :invalid_attrs}
      assert Credit.liquidate("thor1a", nil) == {:error, :invalid_attrs}
    end

    test "is delegated from the facade" do
      {:ok, repay} = Repay.new("rune")

      assert Ghost.credit_liquidate("thor1a", [repay]) == Credit.liquidate("thor1a", [repay])
    end
  end

  describe "to_msg/1" do
    test "repay carries no amount: the contract takes the whole balance" do
      {:ok, repay} = Repay.new(@usdc)

      assert LiquidateMsg.to_msg(repay) == {:ok, %{"repay" => @usdc}}
      assert Repay.to_msg(repay) == {:ok, %{"repay" => @usdc}}
    end

    test "repay names a THOR-native asset by its bank denom" do
      for denom <- ["rune", "tcy", "btc-btc"] do
        {:ok, repay} = Repay.new(denom)
        assert LiquidateMsg.to_msg(repay) == {:ok, %{"repay" => denom}}
      end
    end

    test "execute writes base64 of its bytes and integer-string amounts" do
      step = %Execute{
        contract: @fin,
        msg: ~s({"swap":{}}),
        funds: [coin("btc-btc", 5), coin("rune", 0)]
      }

      assert LiquidateMsg.to_msg(step) ==
               {:ok,
                %{
                  "execute" => %{
                    "contract_addr" => @fin,
                    "msg" => "eyJzd2FwIjp7fX0=",
                    "funds" => [
                      %{"denom" => "btc-btc", "amount" => "5"},
                      %{"denom" => "rune", "amount" => "0"}
                    ]
                  }
                }}
    end

    test "execute keeps an amount of 39 digits exact" do
      max = 340_282_366_920_938_463_463_374_607_431_768_211_455
      step = %Execute{contract: @fin, msg: "{}", funds: [coin("btc-btc", max)]}

      assert {:ok, %{"execute" => %{"funds" => [%{"amount" => amount}]}}} = Execute.to_msg(step)
      assert amount == "340282366920938463463374607431768211455"
    end

    test "an incomplete or foreign step is an error, never a partial message" do
      assert Execute.to_msg(%Execute{}) == {:error, :invalid_attrs}
      assert Execute.to_msg(%Execute{contract: @fin}) == {:error, :invalid_attrs}

      assert Execute.to_msg(%Execute{contract: @fin, msg: "{}", funds: [:x]}) ==
               {:error, :invalid_attrs}

      assert Repay.to_msg(%Repay{}) == {:error, :invalid_attrs}
      assert LiquidateMsg.to_msg(%{"repay" => "rune"}) == {:error, :invalid_attrs}
      assert LiquidateMsg.to_msg(nil) == {:error, :invalid_attrs}

      layer1 = Coin.new(Assets.from_string("BTC.BTC"), 1)

      assert Execute.to_msg(%Execute{contract: @fin, msg: "{}", funds: [layer1]}) ==
               {:error, :no_native_denom}
    end
  end

  describe "to_msg/1 and new/2 are inverses" do
    test "a stored step writes back to what was stored" do
      stored = [
        %{"repay" => @usdc},
        %{"repay" => "rune"},
        %{
          "execute" => %{
            "contract_addr" => @fin,
            "msg" => Base.encode64(~s({"swap":{"min_return":"990","to":null}})),
            "funds" => [
              %{"denom" => "btc-btc", "amount" => "1000"},
              %{"denom" => @usdc, "amount" => "7"}
            ]
          }
        },
        %{
          "execute" => %{
            "contract_addr" => @fin,
            "msg" => Base.encode64("not json"),
            "funds" => []
          }
        }
      ]

      for wire <- stored do
        assert {:ok, step} = LiquidateMsg.new(wire)
        assert LiquidateMsg.to_msg(step) == {:ok, wire}
      end
    end

    test "a built step reads back as itself" do
      {:ok, execute} = Execute.from_term(@fin, @swap, [coin("btc-btc", 1_000)])
      {:ok, repay} = Repay.new("btc-btc")

      for step <- [execute, repay] do
        {:ok, wire} = LiquidateMsg.to_msg(step)
        assert LiquidateMsg.new(wire) == {:ok, step}
      end
    end

    test "a token-factory denom goes out as the caller gave it, with no node to ask" do
      node_down()

      assert {:error, %GRPC.RPCError{status: 14}} = Repay.new("x/ghost-vault/btc-btc")

      assert {:ok, repay} = Repay.new("x/ghost-vault/btc-btc", metadata: false)
      assert Repay.to_msg(repay) == {:ok, %{"repay" => "x/ghost-vault/btc-btc"}}

      wire = %{
        "execute" => %{
          "contract_addr" => @fin,
          "msg" => Base.encode64("{}"),
          "funds" => [
            %{"denom" => "x/ruji", "amount" => "3"},
            %{"denom" => "x/brune", "amount" => "4"}
          ]
        }
      }

      assert {:error, %GRPC.RPCError{status: 14}} = LiquidateMsg.new(wire)
      assert {:ok, execute} = LiquidateMsg.new(wire, metadata: false)
      assert LiquidateMsg.to_msg(execute) == {:ok, wire}

      assert {:ok, %{"liquidate" => %{"msgs" => [%{"repay" => "x/ghost-vault/btc-btc"}, ^wire]}}} =
               Credit.liquidate("thor1account", [repay, execute])
    end
  end

  describe "Execute.from_term/3" do
    test "encodes the term as JSON and holds the bytes" do
      assert {:ok, %Execute{contract: @fin, msg: msg, funds: []}} = Execute.from_term(@fin, @swap)
      assert msg == ~s({"swap":{"min_return":"990"}})
      assert JSON.decode!(msg) == @swap
    end

    test "gives the step new/2 reads from the same message, base64-wrapped" do
      {:ok, built} = Execute.from_term(@fin, @swap, [coin("btc-btc", 1_000)])

      assert Execute.new(%{
               "contract_addr" => @fin,
               "msg" => @swap |> JSON.encode!() |> Base.encode64(),
               "funds" => [%{"denom" => "btc-btc", "amount" => "1000"}]
             }) == {:ok, built}
    end

    test "a term JSON cannot encode is an invalid message" do
      assert Execute.from_term(@fin, %{"pid" => self()}) == {:error, :invalid_msg}
      assert Execute.from_term(@fin, {:a, :tuple}) == {:error, :invalid_msg}
    end

    test "rejects a contract that is not a string and funds that are not coins" do
      assert Execute.from_term(nil, @swap) == {:error, :invalid_attrs}
      assert Execute.from_term(@fin, @swap, [{"btc-btc", 1}]) == {:error, :invalid_attrs}
      assert Execute.from_term(@fin, @swap, :none) == {:error, :invalid_attrs}
    end
  end

  describe "new/1 as before" do
    test "decodes both variants and refuses the rest" do
      assert {:ok, %Repay{asset: %{id: "BTC-BTC"}}} = LiquidateMsg.new(%{"repay" => "btc-btc"})

      assert {:ok, %Execute{contract: "thor1fin", msg: "{}", funds: [%Coin{amount: 2}]}} =
               LiquidateMsg.new(%{
                 "execute" => %{
                   "contract_addr" => "thor1fin",
                   "msg" => Base.encode64("{}"),
                   "funds" => [%{"denom" => "rune", "amount" => "2"}]
                 }
               })

      assert LiquidateMsg.new(%{"borrow" => %{}}) == {:error, :invalid_attrs}
      assert Repay.new(42) == {:error, :invalid_attrs}
      assert Execute.new(%{"contract_addr" => "thor1fin"}) == {:error, :invalid_attrs}
    end

    test "a malformed execute is the error it was" do
      base = %{"contract_addr" => @fin, "msg" => Base.encode64("{}"), "funds" => []}

      assert Execute.new(%{base | "msg" => "not base64!"}) == {:error, :invalid_msg}
      assert Execute.new(%{base | "msg" => 1}) == {:error, :invalid_msg}

      assert Execute.new(%{base | "funds" => [%{"denom" => "rune", "amount" => "-1"}]}) ==
               {:error, :invalid_amount}

      assert Execute.new(%{base | "funds" => [%{"denom" => "nope", "amount" => "1"}]}) ==
               {:error, :invalid_denom}

      assert Execute.new(%{base | "funds" => [%{"denom" => "rune"}]}) == {:error, :invalid_attrs}
    end
  end
end
