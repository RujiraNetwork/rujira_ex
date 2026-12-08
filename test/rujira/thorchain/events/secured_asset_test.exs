defmodule Rujira.Thorchain.Events.SecuredAssetTest do
  use ExUnit.Case, async: true

  alias Rujira.Events
  alias Rujira.Events.Event
  alias Rujira.Thorchain.Events.Event, as: TcEvent
  alias Rujira.Thorchain.Events.SecuredAssetDeposit
  alias Rujira.Thorchain.Events.SecuredAssetWithdraw

  @tx_id "090BB6A6C3D3E1F0A1B2C3D4E5F60718293A4B5C6D7E8F9012345678ABCD6F25"

  defp deposit_attrs(extra \\ %{}) do
    Map.merge(
      %{
        "amount" => "1028485",
        "asset" => "BTC-BTC",
        "rune_address" => "thor1g98cy3n9mmjrpn0sxmn63lztelera37n8n67c0",
        "asset_address" => "bc1qhxq6dj6q3wrv8ylwx3ypztqyzrfz9y0h6fyp7s",
        "tx_id" => @tx_id,
        "mode" => "EndBlock",
        "msg_index" => "0"
      },
      extra
    )
  end

  test "parses secured_asset_deposit into a typed struct" do
    assert {:ok, %TcEvent{data: data}} =
             Events.parse(Event.new("secured_asset_deposit", deposit_attrs()))

    assert data == %SecuredAssetDeposit{
             tx_id: @tx_id,
             asset: "BTC-BTC",
             amount: 1_028_485,
             rune_address: "thor1g98cy3n9mmjrpn0sxmn63lztelera37n8n67c0",
             asset_address: "bc1qhxq6dj6q3wrv8ylwx3ypztqyzrfz9y0h6fyp7s"
           }
  end

  test "parses secured_asset_withdraw into a typed struct, keeping chain casing" do
    attrs =
      deposit_attrs(%{
        "amount" => "250000000",
        "asset" => "ETH-USDC-0XA0B86991C6218B36C1D19D4A2E9EB0CE3606EB48",
        "asset_address" => "0xAbC0000000000000000000000000000000dEaDbE",
        "tx_id" => "5a62a66dE0000000000000000000000000000000000000000000000000007e6f"
      })

    assert {:ok, %TcEvent{data: data}} =
             Events.parse(Event.new("secured_asset_withdraw", attrs))

    assert data == %SecuredAssetWithdraw{
             tx_id: "5a62a66dE0000000000000000000000000000000000000000000000000007e6f",
             asset: "ETH-USDC-0XA0B86991C6218B36C1D19D4A2E9EB0CE3606EB48",
             amount: 250_000_000,
             rune_address: "thor1g98cy3n9mmjrpn0sxmn63lztelera37n8n67c0",
             asset_address: "0xAbC0000000000000000000000000000000dEaDbE"
           }
  end

  for type <- ["secured_asset_deposit", "secured_asset_withdraw"] do
    test "#{type} with a missing required attribute returns :invalid_attrs" do
      for key <- ["tx_id", "asset", "amount", "rune_address", "asset_address"] do
        attrs = Map.delete(deposit_attrs(), key)

        assert {:error, :invalid_attrs} = Events.parse(Event.new(unquote(type), attrs)),
               "expected :invalid_attrs without #{key}"
      end
    end

    test "#{type} with an unparseable amount returns the amount parser's error" do
      attrs = deposit_attrs(%{"amount" => "12abc"})

      assert {:error, :invalid_amount} = Events.parse(Event.new(unquote(type), attrs))
    end

    test "#{type} with an empty amount is an error, never nil" do
      attrs = deposit_attrs(%{"amount" => ""})

      assert {:error, :invalid_amount} = Events.parse(Event.new(unquote(type), attrs))
    end
  end
end
