defmodule Rujira.CommonTest do
  @moduledoc "`Rujira.Assets` and `Rujira.Coin` to and from THORChain's `common` protobufs."
  use ExUnit.Case, async: true

  alias Rujira.Assets
  alias Rujira.Assets.Asset
  alias Rujira.Coin
  alias Thorchain.Common.Asset, as: CommonAsset
  alias Thorchain.Common.Coin, as: CommonCoin
  alias Thorchain.Types.MsgDeposit

  doctest Rujira.Assets, only: [to_common: 1, from_common: 1]
  doctest Rujira.Coin, only: [to_common: 1]

  @usdc "ETH-USDC-0XA0B86991C6218B36C1D19D4A2E9EB0CE3606EB48"

  defp common(chain, symbol, ticker, flags \\ []),
    do: struct(%CommonAsset{chain: chain, symbol: symbol, ticker: ticker}, flags)

  describe "Assets.to_common/1" do
    test "a secured asset: its parts, the symbol with its contract suffix, the flag" do
      assert Assets.to_common(Assets.from_string("BTC-BTC")) ==
               {:ok, common("BTC", "BTC", "BTC", secured: true)}

      assert Assets.to_common(Assets.from_string(@usdc)) ==
               {:ok,
                common("ETH", "USDC-0XA0B86991C6218B36C1D19D4A2E9EB0CE3606EB48", "USDC",
                  secured: true
                )}
    end

    test "THOR's own assets carry no flag" do
      assert Assets.to_common(Assets.from_string("THOR.RUNE")) ==
               {:ok, common("THOR", "RUNE", "RUNE")}

      assert Assets.to_common(Assets.from_string("THOR.TCY")) ==
               {:ok, common("THOR", "TCY", "TCY")}

      # x/ruji is THOR.RUJI, as the chain shows a deposit of it
      assert Assets.to_common(Assets.from_string("THOR.RUJI")) ==
               {:ok, common("THOR", "RUJI", "RUJI")}
    end

    test "a layer-1, a synth and a trade asset" do
      assert Assets.to_common(Assets.from_string("BTC.BTC")) == {:ok, common("BTC", "BTC", "BTC")}

      assert Assets.to_common(Assets.from_string("BTC/BTC")) ==
               {:ok, common("BTC", "BTC", "BTC", synth: true)}

      assert Assets.to_common(Assets.from_string("BTC~BTC")) ==
               {:ok, common("BTC", "BTC", "BTC", trade: true)}
    end

    test "an asset from a bank denom converts like the one from its id" do
      {:ok, from_denom} = Assets.from_denom("btc-btc")

      assert Assets.to_common(from_denom) == Assets.to_common(Assets.from_string("BTC-BTC"))
    end

    test "a token-factory denom has no such form" do
      assert Assets.to_common(Assets.from_string("x/brune")) == {:error, :not_supported}
      assert Assets.to_common(Assets.from_string("x/ruji")) == {:error, :not_supported}
      assert Assets.to_common(%Asset{}) == {:error, :not_supported}
    end
  end

  describe "Assets.from_common/1" do
    test "is the inverse of to_common/1 for every kind of asset" do
      for id <- [
            "BTC.BTC",
            "BTC-BTC",
            "BTC/BTC",
            "BTC~BTC",
            "THOR.RUNE",
            "THOR.TCY",
            "THOR.RUJI",
            @usdc,
            "ETH.USDC-0XA0B8",
            "ETH~USDT-0XDAC17F958D2EE523A2206206994597C13D831EC7"
          ] do
        asset = Assets.from_string(id)

        assert {:ok, common} = Assets.to_common(asset)
        assert Assets.from_common(common) == {:ok, asset}
      end
    end

    test "upcases, and takes the ticker from the symbol rather than from the protobuf" do
      assert {:ok, %Asset{id: "ETH-USDC-0XA0B8", ticker: "USDC", type: :secured}} =
               Assets.from_common(common("eth", "usdc-0xa0b8", "nonsense", secured: true))
    end

    test "names THOR.RUJI without the node" do
      assert Assets.from_common(common("THOR", "RUJI", "RUJI")) ==
               {:ok, Assets.from_string("THOR.RUJI")}
    end

    test "more than one flag, or parts that make no asset id, is an invalid asset id" do
      for bad <- [
            common("BTC", "BTC", "BTC", secured: true, synth: true),
            common("BTC", "BTC", "BTC", synth: true, trade: true),
            common("BTC", "BTC", "BTC", secured: true, synth: true, trade: true),
            common("", "BTC", "BTC"),
            common("BTC", "", "BTC"),
            common("BTC", "B TC", "BTC"),
            common("B1C", "BTC", "BTC"),
            %CommonAsset{},
            nil,
            %{chain: "BTC", symbol: "BTC"}
          ] do
        assert Assets.from_common(bad) == {:error, :invalid_asset_id}, inspect(bad)
      end
    end
  end

  describe "Coin.to_common/1" do
    test "the asset and the amount as a decimal string, decimals unset" do
      coin = Coin.new(Assets.from_string(@usdc), 1)

      assert {:ok, %CommonCoin{asset: asset, amount: "1", decimals: 0}} = Coin.to_common(coin)

      assert asset ==
               common("ETH", "USDC-0XA0B86991C6218B36C1D19D4A2E9EB0CE3606EB48", "USDC",
                 secured: true
               )
    end

    test "keeps a 39-digit amount exact" do
      max = 340_282_366_920_938_463_463_374_607_431_768_211_455

      assert {:ok, %CommonCoin{amount: "340282366920938463463374607431768211455"}} =
               Coin.to_common(Coin.new(Assets.from_string("THOR.RUNE"), max))
    end

    test "encodes to the coin of a mainnet MsgDeposit" do
      # height 27,976,460, tx 00000000168BFF0AC22B20464475B0AC6A28B405E80C49A92392DDB6AA2E19B0
      # (test/fixtures/block_txs.json): 2758084 BTC~BTC.
      {:ok, coin} = Coin.to_common(Coin.new(Assets.from_string("BTC~BTC"), 2_758_084))

      assert coin == %CommonCoin{
               asset: %CommonAsset{chain: "BTC", symbol: "BTC", ticker: "BTC", trade: true},
               amount: "2758084",
               decimals: 0
             }

      deposit = %MsgDeposit{coins: [coin], memo: "=:THOR.RUNE:thor1dest:0", signer: <<0::160>>}

      assert %MsgDeposit{coins: [^coin]} = deposit |> MsgDeposit.encode() |> MsgDeposit.decode()
    end

    test "a coin with no common form or no whole amount is an error" do
      assert Coin.to_common(Coin.new(Assets.from_string("x/brune"), 1)) ==
               {:error, :not_supported}

      assert Coin.to_common(%Coin{asset: Assets.from_string("BTC-BTC"), amount: -1}) ==
               {:error, :invalid_amount}

      assert Coin.to_common(%Coin{asset: Assets.from_string("BTC-BTC"), amount: nil}) ==
               {:error, :invalid_amount}

      assert Coin.to_common(%Coin{asset: nil, amount: 1}) == {:error, :invalid_amount}
    end
  end

  describe "Coin.from_common/1" do
    test "is the inverse of to_common/1" do
      for {id, amount} <- [
            {"BTC-BTC", 0},
            {"THOR.RUNE", 1},
            {"BTC~BTC", 2_758_084},
            {@usdc, 10 ** 38}
          ] do
        coin = Coin.new(Assets.from_string(id), amount)

        assert {:ok, common} = Coin.to_common(coin)
        assert Coin.from_common(common) == {:ok, coin}
      end
    end

    test "drops the protobuf's decimals" do
      common = %CommonCoin{asset: common("ETH", "ETH", "ETH"), amount: "5", decimals: 18}

      assert Coin.from_common(common) == {:ok, Coin.new(Assets.from_string("ETH.ETH"), 5)}
    end

    test "an amount that is not a whole number of base units is an invalid amount" do
      for bad <- ["", "1.5", "-1", "+1", "1e3", " 1", "abc"] do
        assert Coin.from_common(%CommonCoin{asset: common("BTC", "BTC", "BTC"), amount: bad}) ==
                 {:error, :invalid_amount},
               inspect(bad)
      end
    end

    test "a bad asset is its own error, and a coin without one invalid attrs" do
      assert Coin.from_common(%CommonCoin{asset: common("", "BTC", "BTC"), amount: "1"}) ==
               {:error, :invalid_asset_id}

      assert Coin.from_common(%CommonCoin{asset: nil, amount: "1"}) == {:error, :invalid_attrs}
      assert Coin.from_common(nil) == {:error, :invalid_attrs}
    end
  end
end
