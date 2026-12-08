defmodule Rujira.Thorchain.Events.RefundTest do
  use ExUnit.Case, async: true

  alias Rujira.Coin
  alias Rujira.Events
  alias Rujira.Events.Event
  alias Rujira.Thorchain.Events.Event, as: TcEvent
  alias Rujira.Thorchain.Events.Refund

  @in_id "00000000D31F4A5B6C7D8E9F0A1B2C3D4E5F60718293A4B5C6D7E8F9A0B1C2D3"
  @memo "=:TRON~USDT-TR7NHQJEKQXGTCI8Q8ZY4PL8OTSZGJLJ6T:thor1qxw5zdrkk7d3h4z0q6xk6gp3qcz2vyl9m5xr0a:49141825706"

  # refund (mainnet, end-block)
  defp attrs(extra \\ %{}) do
    Map.merge(
      %{
        "code" => "108",
        "reason" => "emit asset 49063536400 less than price limit 49141825706",
        "id" => @in_id,
        "chain" => "THOR",
        "from" => "thor1qxw5zdrkk7d3h4z0q6xk6gp3qcz2vyl9m5xr0a",
        "to" => "thor1g98cy3n9mmjrpn0sxmn63lztelera37n8n67c0",
        "coin" => "1028485 BTC~BTC",
        "memo" => @memo,
        "mode" => "EndBlock"
      },
      extra
    )
  end

  defp parse(attrs) do
    case Events.parse(Event.new("refund", attrs)) do
      {:ok, %TcEvent{data: data}} -> {:ok, data}
      error -> error
    end
  end

  test "parses a refund with every field, an integer code and the chain's casing" do
    assert {:ok,
            %Refund{
              id: @in_id,
              code: 108,
              reason: "emit asset 49063536400 less than price limit 49141825706",
              chain: "THOR",
              from: "thor1qxw5zdrkk7d3h4z0q6xk6gp3qcz2vyl9m5xr0a",
              to: "thor1g98cy3n9mmjrpn0sxmn63lztelera37n8n67c0",
              coins: [%Coin{amount: 1_028_485} = coin],
              memo: @memo
            }} = parse(attrs())

    assert coin.asset.chain == "BTC"
    assert coin.asset.ticker == "BTC"
  end

  test "keeps a fail to refund reason verbatim" do
    reason =
      "fail to refund (1028485 BTC~BTC): not enough asset to pay for fees; emit asset too low"

    assert {:ok, %Refund{reason: ^reason}} = parse(attrs(%{"reason" => reason}))
  end

  test "an empty memo is nil and an empty coin string is no coins" do
    assert {:ok, %Refund{memo: nil, coins: []}} = parse(attrs(%{"memo" => "", "coin" => ""}))
  end

  test "parses a secured (-) coin as a secured asset" do
    assert {:ok,
            %Refund{coins: [%Coin{amount: 1_028_485, asset: %{id: "BTC-BTC", type: :secured}}]}} =
             parse(attrs(%{"coin" => "1028485 BTC-BTC"}))
  end

  test "parses a multi-coin string" do
    assert {:ok, %Refund{coins: [%Coin{amount: 1}, %Coin{amount: 2}]}} =
             parse(attrs(%{"coin" => "1 BTC~BTC,2 THOR.RUNE"}))
  end

  test "a missing required attribute is invalid_attrs" do
    for key <- ~w(code reason id chain from to coin memo) do
      assert {:error, :invalid_attrs} = parse(Map.delete(attrs(), key))
    end
  end

  test "a bad code returns the number parser's error" do
    assert {:error, :invalid_integer} = parse(attrs(%{"code" => "x108"}))
  end

  test "an empty code is an error, never nil" do
    assert {:error, :invalid_integer} = parse(attrs(%{"code" => ""}))
  end

  test "a malformed coin string returns the coin parser's error" do
    assert {:error, :invalid_coin_format} = parse(attrs(%{"coin" => "BTC~BTC"}))
  end
end
