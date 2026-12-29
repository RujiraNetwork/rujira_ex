defmodule Rujira.CoinTest do
  # x/ruji reads its denom metadata, which is cached globally, so this case
  # runs sync and starts from an empty cache.
  use Rujira.Test.CacheCase, async: false

  alias Cosmos.Bank.V1beta1.QueryDenomMetadataRequest
  alias Rujira.Assets
  alias Rujira.Assets.Asset
  alias Rujira.Coin
  alias Rujira.Test.MockNode

  defp stub_ruji_metadata do
    MockNode.expect(fn %QueryDenomMetadataRequest{denom: "x/ruji"} ->
      {:error, %GRPC.RPCError{status: 5, message: "client metadata for denom x/ruji"}}
    end)
  end

  describe "new/2 with Asset struct" do
    test "creates coin directly" do
      asset = %Asset{
        id: "THOR.RUNE",
        type: :native,
        chain: "THOR",
        symbol: "RUNE",
        ticker: "RUNE"
      }

      coin = Coin.new(asset, 1000)
      assert %Coin{asset: ^asset, amount: 1000} = coin
    end
  end

  describe "new/2 with denom string + integer" do
    test "resolves asset from denom" do
      assert {:ok, %Coin{amount: 1000, asset: %Asset{id: "THOR.RUNE"}}} = Coin.new("rune", 1000)
    end

    test "resolves x/ denoms" do
      stub_ruji_metadata()
      assert {:ok, %Coin{amount: 500, asset: %Asset{id: "THOR.RUJI"}}} = Coin.new("x/ruji", 500)
    end

    test "resolves secured denoms" do
      assert {:ok, %Coin{amount: 100, asset: %Asset{chain: "GAIA", type: :secured}}} =
               Coin.new("gaia-atom", 100)
    end

    test "rejects a dotted asset id, which is not a bank denom" do
      assert {:error, :invalid_denom} = Coin.new("gaia.atom", 100)
    end
  end

  describe "new/2 with denom string + string amount" do
    test "parses string amount" do
      assert {:ok, %Coin{amount: 42, asset: %Asset{id: "THOR.RUNE"}}} = Coin.new("rune", "42")
    end

    test "rejects non-integer string" do
      assert {:error, :invalid_amount} = Coin.new("rune", "abc")
    end
  end

  describe "new/1 from map" do
    test "accepts proto-style map" do
      assert {:ok, %Coin{amount: 99, asset: %Asset{id: "THOR.RUNE"}}} =
               Coin.new(%{denom: "rune", amount: "99"})
    end

    test "accepts a denom map with string keys" do
      assert {:ok, %Coin{amount: 99, asset: %Asset{id: "THOR.RUNE"}}} =
               Coin.new(%{"denom" => "rune", "amount" => "99"})
    end

    test "accepts an asset map with atom keys" do
      assert {:ok, %Coin{amount: 100_000_000, asset: %Asset{id: "BTC.BTC"}}} =
               Coin.new(%{asset: "BTC.BTC", amount: "100000000"})
    end

    test "accepts an asset map with string keys" do
      assert {:ok, %Coin{amount: 100_000_000, asset: %Asset{id: "BTC.BTC"}}} =
               Coin.new(%{"asset" => "BTC.BTC", "amount" => "100000000"})
    end

    test "accepts an integer amount" do
      assert {:ok, %Coin{amount: 5, asset: %Asset{id: "BTC.BTC"}}} =
               Coin.new(%{"asset" => "BTC.BTC", "amount" => 5})
    end

    test "ignores extra keys such as decimals" do
      assert {:ok, %Coin{amount: 5, asset: %Asset{id: "BTC.BTC"}}} =
               Coin.new(%{"asset" => "BTC.BTC", "amount" => "5", "decimals" => "8"})
    end

    test "rejects an invalid asset id" do
      assert {:error, _} = Coin.new(%{"asset" => "NOTANASSET", "amount" => "1"})
    end

    test "rejects anything that is not a recognized coin shape" do
      assert {:error, :invalid_attrs} = Coin.new(%{"foo" => "bar"})
    end

    test "rejects a nil denom instead of raising, with atom keys" do
      assert {:error, :invalid_attrs} = Coin.new(%{denom: nil, amount: "5"})
    end

    test "rejects a nil denom instead of raising, with string keys" do
      assert {:error, :invalid_attrs} = Coin.new(%{"denom" => nil, "amount" => "5"})
    end

    test "rejects a numeric denom instead of raising, with atom keys" do
      assert {:error, :invalid_attrs} = Coin.new(%{denom: 1, amount: "5"})
    end

    test "rejects a numeric denom instead of raising, with string keys" do
      assert {:error, :invalid_attrs} = Coin.new(%{"denom" => 1, "amount" => "5"})
    end

    test "rejects a nil amount instead of raising, with atom keys" do
      assert {:error, :invalid_attrs} = Coin.new(%{denom: "rune", amount: nil})
    end

    test "rejects a nil amount instead of raising, with string keys" do
      assert {:error, :invalid_attrs} = Coin.new(%{"denom" => "rune", "amount" => nil})
    end

    test "rejects an empty string amount instead of raising, with a denom map" do
      assert {:error, :invalid_attrs} = Coin.new(%{"denom" => "rune", "amount" => ""})
    end

    test "rejects an empty string amount instead of raising, with an asset map" do
      assert {:error, :invalid_attrs} = Coin.new(%{"asset" => "BTC.BTC", "amount" => ""})
    end

    test "rejects a negative integer amount, with a denom map" do
      assert {:error, :invalid_amount} = Coin.new(%{"denom" => "rune", "amount" => -1})
    end

    test "rejects a negative integer amount, with an asset map" do
      assert {:error, :invalid_amount} = Coin.new(%{"asset" => "BTC.BTC", "amount" => -1})
    end

    test "rejects a float amount, with a denom map" do
      assert {:error, :invalid_attrs} = Coin.new(%{"denom" => "rune", "amount" => 1.5})
    end

    test "rejects a float amount, with an asset map" do
      assert {:error, :invalid_attrs} = Coin.new(%{"asset" => "BTC.BTC", "amount" => 1.5})
    end
  end

  describe "parse/1" do
    test "a node read that fails while naming a denom is returned unchanged" do
      dropped = %GRPC.RPCError{status: 14, message: "upstream connect error"}

      MockNode.expect(fn %QueryDenomMetadataRequest{denom: "x/coin-parse-dropped"} ->
        {:error, dropped}
      end)

      assert {:error, ^dropped} = Coin.parse("1rune,5x/coin-parse-dropped")
    end

    test "parses single coin (no space)" do
      assert {:ok, [%Coin{amount: 1000, asset: %Asset{id: "THOR.RUNE"}}]} = Coin.parse("1000rune")
    end

    test "parses single coin (space-separated)" do
      assert {:ok, [%Coin{amount: 1000, asset: %Asset{id: "THOR.RUNE"}}]} =
               Coin.parse("1000 rune")
    end

    test "parses multiple coins" do
      assert {:ok, coins} = Coin.parse("1000rune,500tcy")
      assert length(coins) == 2
      assert Enum.any?(coins, &(&1.asset.id == "THOR.RUNE" and &1.amount == 1000))
      assert Enum.any?(coins, &(&1.asset.id == "THOR.TCY" and &1.amount == 500))
    end

    test "parses x/ denoms" do
      stub_ruji_metadata()

      assert {:ok, [%Coin{amount: 250, asset: %Asset{id: "THOR.RUJI"}}]} =
               Coin.parse("250x/ruji")
    end

    test "parses mixed formats" do
      assert {:ok, coins} = Coin.parse("1000 rune,500tcy")
      assert length(coins) == 2
    end

    test "returns error for invalid format" do
      assert {:error, :invalid_coin_format} = Coin.parse("notacoin")
    end
  end

  describe "parse_single/1" do
    test "parses a string holding exactly one coin" do
      assert {:ok, %Coin{amount: 1000, asset: %Asset{id: "THOR.RUNE"}}} =
               Coin.parse_single("1000rune")
    end

    test "a string holding several coins, or none, is invalid_coin_format" do
      assert {:error, :invalid_coin_format} = Coin.parse_single("1000rune,500tcy")
      assert {:error, :invalid_coin_format} = Coin.parse_single("")
    end

    test "a parse error is returned unchanged" do
      assert {:error, :invalid_coin_format} = Coin.parse_single("notacoin")

      dropped = %GRPC.RPCError{status: 14, message: "upstream connect error"}

      MockNode.expect(fn %QueryDenomMetadataRequest{denom: "x/coin-single-dropped"} ->
        {:error, dropped}
      end)

      assert {:error, ^dropped} = Coin.parse_single("5x/coin-single-dropped")
    end
  end

  describe "from_asset_string/1" do
    test "parses a single asset-amount pair" do
      assert {:ok, [%Coin{amount: 100_000_000, asset: %Asset{id: "BTC.BTC"}}]} =
               Coin.from_asset_string("100000000 BTC.BTC")
    end

    test "parses a comma-separated list" do
      assert {:ok, coins} = Coin.from_asset_string("100000000 BTC.BTC,300000000 THOR.RUNE")
      assert length(coins) == 2
      assert Enum.any?(coins, &(&1.asset.id == "BTC.BTC" and &1.amount == 100_000_000))
      assert Enum.any?(coins, &(&1.asset.id == "THOR.RUNE" and &1.amount == 300_000_000))
    end

    test "parses a secured asset id" do
      assert {:ok, [%Coin{amount: 1, asset: %Asset{id: "BTC-BTC", type: :secured}}]} =
               Coin.from_asset_string("1 BTC-BTC")
    end

    test "parses THOR.RUNE" do
      assert {:ok, [%Coin{amount: 1, asset: %Asset{id: "THOR.RUNE"}}]} =
               Coin.from_asset_string("1 THOR.RUNE")
    end

    test "returns error for a malformed string" do
      assert {:error, :invalid_coin_format} = Coin.from_asset_string("notacoin")
    end

    test "returns error for an amount paired with an invalid asset id, without raising" do
      assert {:error, :invalid_coin_format} = Coin.from_asset_string("100 NOTANASSET")
    end

    test "names THOR.RUJI without the node, so a node that is down cannot fail it" do
      MockNode.expect(fn _request ->
        {:error, %GRPC.RPCError{status: 14, message: "upstream connect error"}}
      end)

      assert {:ok, [%Coin{amount: 48_902_861_118, asset: asset}]} =
               Coin.from_asset_string("48902861118 THOR.RUJI")

      assert %Asset{id: "THOR.RUJI", symbol: "RUJI", ticker: "RUJI", metadata: nil} = asset
      assert Coin.denom(%Coin{asset: asset, amount: 1}) == {:ok, "x/ruji"}
      refute_received {:mock_node, _, _}
    end

    test "names a token-factory id without the node too" do
      MockNode.expect(fn _request -> {:error, :no_connection} end)

      assert {:ok, [%Coin{amount: 5, asset: %Asset{id: "x/brune", symbol: "bRUNE"}}]} =
               Coin.from_asset_string("5 x/brune")

      refute_received {:mock_node, _, _}
    end

    test "with no node configured at all, parses a list holding THOR.RUJI" do
      assert {:ok, [%Coin{asset: %Asset{id: "BTC.BTC"}}, %Coin{asset: %Asset{id: "THOR.RUJI"}}]} =
               Coin.from_asset_string("1 BTC.BTC,2 THOR.RUJI")
    end

    test "an id or an amount the string spoils is still the string's format" do
      assert {:error, :invalid_coin_format} = Coin.from_asset_string("100 THOR.RUJI!")
      assert {:error, :invalid_coin_format} = Coin.from_asset_string("100 x/")
      assert {:error, :invalid_coin_format} = Coin.from_asset_string("abc THOR.RUJI")
    end
  end

  describe "denom/1" do
    test "returns the native denom of the coin's asset" do
      assert {:ok, coin} = Coin.new("rune", 1000)
      assert {:ok, "rune"} = Coin.denom(coin)

      assert {:ok, secured} = Coin.new("btc-btc", 1)
      assert {:ok, "btc-btc"} = Coin.denom(secured)
    end

    test "propagates the error when the asset has no native denom" do
      coin = Coin.new(Assets.from_string("BTC.BTC"), 1)
      assert {:error, :no_native_denom} = Coin.denom(coin)
    end
  end
end
