defmodule Rujira.Thorchain.EventsTest do
  use ExUnit.Case, async: true

  alias Rujira.Coin
  alias Rujira.Events.Event
  alias Rujira.Thorchain.Events
  alias Rujira.Thorchain.Events.Event, as: TcEvent
  alias Rujira.Thorchain.Events.PoolReward

  defp event(type, attrs), do: Event.new(type, attrs)

  defp swap_attrs(extra \\ %{}) do
    Map.merge(
      %{
        "pool" => "BTC.BTC",
        "id" => "ABC",
        "chain" => "BTC",
        "from" => "bc1from",
        "to" => "thorto",
        "memo" => "=:THOR.RUNE",
        "coin" => "100000000 BTC.BTC",
        "emit_asset" => "300000000 THOR.RUNE",
        "swap_target" => "300000000",
        "swap_slip" => "150",
        "liquidity_fee" => "1000",
        "liquidity_fee_in_rune" => "2000",
        "pool_slip" => "150",
        "streaming_swap_quantity" => "3",
        "streaming_swap_count" => "1"
      },
      extra
    )
  end

  test "parses swap with single in/out coins and numeric fields" do
    assert {:ok, %TcEvent{data: data}} = Events.parse(event("swap", swap_attrs()))

    assert %Events.Swap{
             pool: "BTC.BTC",
             id: "ABC",
             chain: "BTC",
             swap_target: 300_000_000,
             swap_slip: 150,
             liquidity_fee: 1000,
             liquidity_fee_in_rune: 2000,
             pool_slip: 150,
             streaming_swap_quantity: 3,
             streaming_swap_count: 1,
             synth_units: nil
           } = data

    assert %Coin{amount: 100_000_000} = data.coin
    assert data.coin.asset.ticker == "BTC"
    assert %Coin{amount: 300_000_000} = data.emit_asset
  end

  test "parses swap synth_units only when present" do
    assert {:ok, %TcEvent{data: %Events.Swap{synth_units: 500}}} =
             Events.parse(event("swap", swap_attrs(%{"synth_units" => "500"})))
  end

  test "fails swap when a compulsory attribute is missing" do
    attrs = Map.delete(swap_attrs(), "swap_target")
    assert {:error, _} = Events.parse(event("swap", attrs))
  end

  test "parses transfer into a list of coins" do
    assert {:ok, %TcEvent{data: %Events.Transfer{sender: "a", recipient: "b", coins: coins}}} =
             Events.parse(
               event("transfer", %{
                 "sender" => "a",
                 "recipient" => "b",
                 "amount" => "100rune,2000000tcy"
               })
             )

    assert [%Coin{amount: 100}, %Coin{amount: 2_000_000}] = coins
  end

  test "parses add_liquidity" do
    assert {:ok,
            %TcEvent{
              data: %Events.AddLiquidity{
                pool: "BTC.BTC",
                rune_address: "thor1r",
                asset_address: "bc1a",
                liquidity_provider_units: 5000,
                rune_amount: 100,
                asset_amount: 200
              }
            }} =
             Events.parse(
               event("add_liquidity", %{
                 "pool" => "BTC.BTC",
                 "rune_address" => "thor1r",
                 "asset_address" => "bc1a",
                 "liquidity_provider_units" => "5000",
                 "rune_amount" => "100",
                 "asset_amount" => "200"
               })
             )
  end

  test "parses withdraw" do
    assert {:ok, %TcEvent{data: data}} =
             Events.parse(
               event("withdraw", %{
                 "pool" => "ETH.ETH",
                 "id" => "DEF",
                 "chain" => "THOR",
                 "from" => "thor1f",
                 "to" => "thor1t",
                 "memo" => "-:ETH.ETH:10000",
                 "coin" => "1 THOR.RUNE",
                 "liquidity_provider_units" => "5000",
                 "basis_points" => "10000",
                 "asymmetry" => "0.5",
                 "emit_asset" => "100",
                 "emit_rune" => "200"
               })
             )

    assert %Events.Withdraw{
             pool: "ETH.ETH",
             basis_points: 10_000,
             liquidity_provider_units: 5000,
             emit_asset: 100,
             emit_rune: 200
           } = data

    assert Decimal.equal?(data.asymmetry, Decimal.new("0.5"))
    assert %Coin{amount: 1} = data.coin
  end

  test "parses pending_liquidity" do
    assert {:ok,
            %TcEvent{
              data: %Events.PendingLiquidity{
                pool: "BTC.BTC",
                type: "add",
                rune_amount: 100,
                asset_amount: 200
              }
            }} =
             Events.parse(
               event("pending_liquidity", %{
                 "pool" => "BTC.BTC",
                 "type" => "add",
                 "rune_address" => "thor1r",
                 "asset_address" => "bc1a",
                 "rune_amount" => "100",
                 "asset_amount" => "200"
               })
             )
  end

  test "parses oracle_price" do
    assert {:ok, %TcEvent{data: %Events.OraclePrice{symbol: "ETH.ETH", price: price}}} =
             Events.parse(event("oracle_price", %{"symbol" => "ETH.ETH", "price" => "3800"}))

    assert Decimal.equal?(price, Decimal.new("3800"))
  end

  test "parses bond" do
    assert {:ok,
            %TcEvent{
              data: %Events.Bond{
                amount: 100,
                bond_type: "bond_paid",
                node_address: "thor1node",
                bond_address: "thor1bond"
              }
            }} =
             Events.parse(
               event("bond", %{
                 "amount" => "100",
                 "bond_type" => "bond_paid",
                 "node_address" => "thor1node",
                 "bond_address" => "thor1bond",
                 "id" => "TX1",
                 "chain" => "THOR",
                 "from" => "thor1from",
                 "to" => "thor1to",
                 "memo" => "BOND:thor1node",
                 "coin" => "100 THOR.RUNE"
               })
             )
  end

  test "parses rebond" do
    assert {:ok,
            %TcEvent{
              data: %Events.Rebond{
                amount: 100,
                node_address: "thor1node",
                old_bond_address: "thor1old",
                new_bond_address: "thor1new"
              }
            }} =
             Events.parse(
               event("rebond", %{
                 "amount" => "100",
                 "node_address" => "thor1node",
                 "old_bond_address" => "thor1old",
                 "new_bond_address" => "thor1new",
                 "id" => "TX2",
                 "chain" => "THOR",
                 "from" => "thor1from",
                 "to" => "thor1to",
                 "memo" => "REBOND:thor1node",
                 "coin" => "100 THOR.RUNE"
               })
             )
  end

  test "parses rewards with signed pool rewards, ignoring non-asset keys" do
    assert {:ok, %TcEvent{data: data}} =
             Events.parse(
               event("rewards", %{
                 "bond_reward" => "1000",
                 "dev_fund_reward" => "10",
                 "income_burn" => "5",
                 "tcy_stake_reward" => "20",
                 "marketing_fund_reward" => "30",
                 "pol_reserve_reward" => "40",
                 "BTC.BTC" => "12345",
                 "ETH.ETH" => "-500",
                 "mode" => "BeginBlock"
               })
             )

    assert %Events.Rewards{bond_reward: 1000, dev_fund_reward: 10, income_burn: 5} = data

    assert [
             %PoolReward{amount: 12_345} = btc,
             %PoolReward{amount: -500} = eth
           ] = data.pool_rewards

    assert btc.asset.id == "BTC.BTC"
    assert eth.asset.id == "ETH.ETH"
  end

  test "parses rewards with no pool rewards" do
    assert {:ok, %TcEvent{data: %Events.Rewards{pool_rewards: []}}} =
             Events.parse(
               event("rewards", %{
                 "bond_reward" => "1000",
                 "dev_fund_reward" => "10",
                 "income_burn" => "5",
                 "tcy_stake_reward" => "20",
                 "marketing_fund_reward" => "30",
                 "pol_reserve_reward" => "40"
               })
             )
  end

  test "parses affiliate_fee" do
    assert {:ok,
            %TcEvent{
              data: %Events.AffiliateFee{
                tx_id: "TX1",
                thorname: "t",
                rune_address: "thor1r",
                asset: "BTC.BTC",
                gross_amount: 1000,
                fee_bps: 50,
                fee_amount: 5
              }
            }} =
             Events.parse(
               event("affiliate_fee", %{
                 "tx_id" => "TX1",
                 "memo" => "=:BTC.BTC",
                 "thorname" => "t",
                 "rune_address" => "thor1r",
                 "asset" => "BTC.BTC",
                 "gross_amount" => "1000",
                 "fee_bps" => "50",
                 "fee_amount" => "5"
               })
             )
  end

  test "parses set_mimir" do
    assert {:ok, %TcEvent{data: %Events.SetMimir{key: "Halt", value: "1"}}} =
             Events.parse(event("set_mimir", %{"key" => "Halt", "value" => "1"}))
  end

  test "wraps unknown type in envelope" do
    assert {:ok, %TcEvent{data: %Event{type: "unknown"}}} =
             Events.parse(event("unknown", %{}))
  end

  describe "scheduled_outbound" do
    @in_hash "090BB6A6E1Cf0000000000000000000000000000000000000000000000006F25"

    defp scheduled_outbound_attrs(extra \\ %{}) do
      Map.merge(
        %{
          "chain" => "ETH",
          "to_address" => "0xAbC0000000000000000000000000000000dEf123",
          "vault_pub_key" =>
            "thorpub1addwnpepqvk7wkr7ltj5f2mqkmcz0h8ef4h7ytsqz4m4xls4e0e8v7aqaz6q5rkxsz4",
          "coin_asset" => "ETH.USDT-0XDAC17F958D2EE523A2206206994597C13D831EC7",
          "coin_amount" => "2500000000",
          "coin_decimals" => "6",
          "memo" => "OUT:" <> @in_hash,
          "gas_rate" => "1200",
          "in_hash" => @in_hash,
          "out_hash" => "5C418381AA00000000000000000000000000000000000000000000000000007850",
          "module_name" => "asgard",
          "max_gas_asset_0" => "ETH.ETH",
          "max_gas_amount_0" => "96000",
          "max_gas_decimals_0" => "8",
          "mode" => "EndBlock"
        },
        extra
      )
    end

    defp parse_scheduled_outbound(attrs),
      do: Rujira.Events.parse(event("scheduled_outbound", attrs))

    test "parses every field, numbers as integers" do
      assert {:ok, %TcEvent{data: %Events.ScheduledOutbound{} = data}} =
               parse_scheduled_outbound(scheduled_outbound_attrs())

      assert data.in_hash == @in_hash
      assert data.out_hash == "5C418381AA00000000000000000000000000000000000000000000000000007850"
      assert data.chain == "ETH"
      assert data.to == "0xAbC0000000000000000000000000000000dEf123"
      assert %Coin{amount: 2_500_000_000} = data.coin
      assert data.coin.asset.id == "ETH.USDT-0XDAC17F958D2EE523A2206206994597C13D831EC7"
      assert data.coin_decimals == 6
      assert data.memo == "OUT:" <> @in_hash

      assert data.vault_pub_key ==
               "thorpub1addwnpepqvk7wkr7ltj5f2mqkmcz0h8ef4h7ytsqz4m4xls4e0e8v7aqaz6q5rkxsz4"

      assert data.gas_rate == 1200
      assert data.module_name == "asgard"
      assert [%Coin{amount: 96_000} = gas] = data.max_gas
      assert gas.asset.id == "ETH.ETH"
    end

    test "an empty out_hash or memo is nil, and in_hash stays set" do
      assert {:ok, %TcEvent{data: data}} =
               parse_scheduled_outbound(
                 scheduled_outbound_attrs(%{"out_hash" => "", "memo" => ""})
               )

      assert %Events.ScheduledOutbound{out_hash: nil, memo: nil, in_hash: @in_hash} = data
    end

    test "max_gas is empty when no indexed entries are present" do
      attrs =
        Map.drop(scheduled_outbound_attrs(), [
          "max_gas_asset_0",
          "max_gas_amount_0",
          "max_gas_decimals_0"
        ])

      assert {:ok, %TcEvent{data: %Events.ScheduledOutbound{max_gas: []}}} =
               parse_scheduled_outbound(attrs)
    end

    test "max_gas keeps several entries in numeric index order" do
      extra =
        Map.new(
          Enum.flat_map(1..10, fn i ->
            [{"max_gas_asset_#{i}", "BTC~BTC"}, {"max_gas_amount_#{i}", "#{i}"}]
          end)
        )

      assert {:ok, %TcEvent{data: %Events.ScheduledOutbound{max_gas: max_gas}}} =
               parse_scheduled_outbound(scheduled_outbound_attrs(extra))

      assert Enum.map(max_gas, & &1.amount) == [96_000, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
      assert Enum.at(max_gas, 1).asset.id == "BTC~BTC"
    end

    test "a missing required attribute is invalid_attrs" do
      for key <- ~w(chain to_address coin_asset coin_amount in_hash out_hash memo gas_rate) do
        assert {:error, :invalid_attrs} =
                 parse_scheduled_outbound(Map.delete(scheduled_outbound_attrs(), key)),
               "expected #{key} to be required"
      end
    end

    test "a max_gas asset without its amount is invalid_attrs" do
      attrs = Map.delete(scheduled_outbound_attrs(), "max_gas_amount_0")
      assert {:error, :invalid_attrs} = parse_scheduled_outbound(attrs)
    end

    test "a zero gas_rate is 0, as on a tx voter's outbound" do
      assert {:ok, %TcEvent{data: %Events.ScheduledOutbound{gas_rate: 0}}} =
               parse_scheduled_outbound(scheduled_outbound_attrs(%{"gas_rate" => "0"}))
    end

    test "an empty required number is an error, never nil" do
      assert {:error, :invalid_integer} =
               parse_scheduled_outbound(scheduled_outbound_attrs(%{"coin_decimals" => ""}))

      assert {:error, :invalid_integer} =
               parse_scheduled_outbound(scheduled_outbound_attrs(%{"gas_rate" => ""}))

      assert {:error, _} =
               parse_scheduled_outbound(scheduled_outbound_attrs(%{"coin_amount" => ""}))
    end

    test "a bad number or coin returns the parser's error" do
      assert {:error, :invalid_integer} =
               parse_scheduled_outbound(scheduled_outbound_attrs(%{"gas_rate" => "fast"}))

      assert {:error, :invalid_integer} =
               parse_scheduled_outbound(scheduled_outbound_attrs(%{"coin_decimals" => "x"}))

      assert {:error, :invalid_amount} =
               parse_scheduled_outbound(scheduled_outbound_attrs(%{"coin_amount" => "-5"}))

      assert {:error, :invalid_amount} =
               parse_scheduled_outbound(scheduled_outbound_attrs(%{"max_gas_amount_0" => "lots"}))

      assert {:error, _} =
               parse_scheduled_outbound(
                 scheduled_outbound_attrs(%{"coin_asset" => "not an asset"})
               )
    end
  end
end
