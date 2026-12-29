defmodule Rujira.Thorchain.Events.OutboundTest do
  use ExUnit.Case, async: true

  alias Rujira.Coin
  alias Rujira.Events
  alias Rujira.Events.Event
  alias Rujira.Thorchain.Events.Event, as: TcEvent
  alias Rujira.Thorchain.Events.Outbound

  @l1_in "090BB6A6C3E1F0A2D4B5C6D7E8F90A1B2C3D4E5F60718293A4B5C6D7E8F96F25"
  @l1_out "5C418381A2B3C4D5E6F708192A3B4C5D6E7F8091A2B3C4D5E6F708192A3B7850"
  @native_in "5A62A66D0E1F2A3B4C5D6E7F8091A2B3C4D5E6F708192A3B4C5D6E7F80917E6F"
  @blank_tx_id String.duplicate("0", 64)

  # outbound (L1, mainnet block 29005188)
  defp l1_attrs(extra \\ %{}) do
    Map.merge(
      %{
        "in_tx_id" => @l1_in,
        "id" => @l1_out,
        "chain" => "TRON",
        "from" => "TFcGRibuKz9qEoUZW4PqBX1jJpXRaHfV1C",
        "to" => "TKhhunRaGbUWYp1dW8QRS3hBUxmJMLEtvN",
        "coin" => "3542099600 TRON.TRX",
        "memo" => "OUT:#{@l1_in}",
        "mode" => "EndBlock"
      },
      extra
    )
  end

  # outbound (native THOR, end-block)
  defp native_attrs do
    %{
      "in_tx_id" => @native_in,
      "id" => @blank_tx_id,
      "chain" => "THOR",
      "from" => "thor1g98cy3n9mmjrpn0sxmn63lztelera37n8n67c0",
      "to" => "thor1qxw5zdrkk7d3h4z0q6xk6gp3qcz2vyl9m5xr0a",
      "coin" => "25159251900 TRON~USDT-TR7NHQJEKQXGTCI8Q8ZY4PL8OTSZGJLJ6T",
      "memo" => "OUT:#{@native_in}"
    }
  end

  defp parse(attrs) do
    case Events.parse(Event.new("outbound", attrs)) do
      {:ok, %TcEvent{data: data}} -> {:ok, data}
      error -> error
    end
  end

  # A mainnet outbound that moves RUJI. Parsing it used to read x/ruji's denom
  # metadata, so with no node it was `{:error, :invalid_coin_format}`.
  test "parses an outbound of THOR.RUJI with no node to ask" do
    attrs = Map.put(native_attrs(), "coin", "48902861118 THOR.RUJI")

    assert {:ok, %Outbound{coins: [%Coin{amount: 48_902_861_118, asset: asset}]}} = parse(attrs)
    assert %{id: "THOR.RUJI", symbol: "RUJI", metadata: nil} = asset
    refute_received {:mock_node, _, _}
  end

  test "parses an L1 outbound with every field, keeping the chain's casing" do
    assert {:ok,
            %Outbound{
              in_tx_id: @l1_in,
              id: @l1_out,
              chain: "TRON",
              from: "TFcGRibuKz9qEoUZW4PqBX1jJpXRaHfV1C",
              to: "TKhhunRaGbUWYp1dW8QRS3hBUxmJMLEtvN",
              coins: [%Coin{amount: 3_542_099_600} = coin],
              memo: "OUT:" <> @l1_in
            }} = parse(l1_attrs())

    assert coin.asset.chain == "TRON"
    assert coin.asset.ticker == "TRX"
  end

  test "a native THOR outbound with the blank tx id has no id but keeps in_tx_id" do
    assert {:ok, %Outbound{in_tx_id: @native_in, id: nil, chain: "THOR", coins: [coin]}} =
             parse(native_attrs())

    assert coin.amount == 25_159_251_900
    assert coin.asset.chain == "TRON"
    assert coin.asset.ticker == "USDT"
  end

  test "an empty memo is nil and an empty coin string is no coins" do
    assert {:ok, %Outbound{memo: nil, coins: []}} =
             parse(l1_attrs(%{"memo" => "", "coin" => ""}))
  end

  test "parses secured (-) and trade (~) coins with their asset type" do
    assert {:ok, %Outbound{coins: [secured, trade]}} =
             parse(l1_attrs(%{"coin" => "1028485 BTC-BTC, 5000000 ETH~ETH"}))

    assert %Coin{amount: 1_028_485, asset: %{id: "BTC-BTC", type: :secured}} = secured
    assert %Coin{amount: 5_000_000, asset: %{id: "ETH~ETH", type: :trade}} = trade
  end

  test "parses a multi-coin string with trade-asset tickers in order" do
    assert {:ok, %Outbound{coins: [btc, eth]}} =
             parse(l1_attrs(%{"coin" => "1028485 BTC~BTC, 5000000 ETH~ETH"}))

    assert %Coin{amount: 1_028_485} = btc
    assert btc.asset.ticker == "BTC"
    assert %Coin{amount: 5_000_000} = eth
    assert eth.asset.ticker == "ETH"
  end

  test "a missing required attribute is invalid_attrs" do
    for key <- ~w(in_tx_id id chain from to coin memo) do
      assert {:error, :invalid_attrs} = parse(Map.delete(l1_attrs(), key))
    end
  end

  test "a malformed coin string returns the coin parser's error" do
    assert {:error, :invalid_coin_format} = parse(l1_attrs(%{"coin" => "TRON.TRX"}))
  end
end
