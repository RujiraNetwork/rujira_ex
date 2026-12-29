defmodule Rujira.EventsTest do
  use ExUnit.Case, async: true

  doctest Rujira.Events, only: [data_error?: 1, cast: 1]

  alias Rujira.Brune.Events.Event, as: BruneEvent
  alias Rujira.Brune.Events.NodeBond, as: BruneNodeBond
  alias Rujira.Events
  alias Rujira.Fin.Events.Event, as: FinEvent
  alias Rujira.Fin.Events.RangeCreate
  alias Rujira.Fin.Events.Swap, as: FinSwap
  alias Rujira.Fin.Events.Trade
  alias Rujira.Ghost.Credit.Events.AccountCreate, as: GhostCreditAccountCreate
  alias Rujira.Ghost.Credit.Events.Event, as: GhostCreditEvent
  alias Rujira.Ghost.Vault.Events.Deposit, as: GhostVaultDeposit
  alias Rujira.Ghost.Vault.Events.Event, as: GhostVaultEvent
  alias Rujira.Revenue.Events.Event, as: RevenueEvent
  alias Rujira.Revenue.Events.Run
  alias Rujira.Staking.Events.AccountBond, as: StakingAccountBond
  alias Rujira.Staking.Events.Event, as: StakingEvent
  alias Rujira.Thorchain.Events.AffiliateFee
  alias Rujira.Thorchain.Events.Bond
  alias Rujira.Thorchain.Events.Event, as: TcEvent
  alias Rujira.Thorchain.Events.OraclePrice
  alias Rujira.Thorchain.Events.Rewards
  alias Rujira.Thorchain.Events.SetMimir
  alias Rujira.Thorchain.Events.Swap
  alias Rujira.Thorchain.Events.Transfer
  alias Rujira.ThorchainSwap.Events.Event, as: ThorchainSwapEvent
  alias Rujira.ThorchainSwap.Events.Swap, as: ThorchainSwapSwap

  describe "parse/1 — FIN routing" do
    test "routes wasm-rujira-fin/* to Fin envelope" do
      event = %{
        type: "wasm-rujira-fin/trade",
        attributes: %{
          "_contract_address" => "thor1abc",
          "side" => "Base",
          "price" => "fixed:100",
          "rate" => "100",
          "offer" => "1",
          "bid" => "100"
        }
      }

      assert {:ok, %FinEvent{address: "thor1abc", data: %Trade{side: :base}}} =
               Events.parse(event)
    end

    test "routes the FIN taker swap event to a typed Swap" do
      event = %{
        type: "wasm-rujira-fin/swap",
        attributes: %{
          "_contract_address" => "thor1abc",
          "owner" => "thor1taker",
          "side" => "Quote",
          "sent" => "1000",
          "received" => "497",
          "fee" => "3",
          "price" => "2.0"
        }
      }

      assert {:ok, %FinEvent{address: "thor1abc", data: %FinSwap{} = swap}} = Events.parse(event)

      assert %FinSwap{owner: "thor1taker", side: :quote, sent: 1000, received: 497, fee: 3} =
               swap

      assert Decimal.equal?(swap.price, Decimal.new("2.0"))
    end

    test "decodes a historical FIN order event with an empty amount as nil" do
      event = %{
        type: "wasm-rujira-fin/order.withdraw",
        attributes: %{
          "_contract_address" => "thor1abc",
          "owner" => "thor1maker",
          "side" => "Base",
          "price" => "fixed:1.5",
          "amount" => ""
        }
      }

      assert {:ok,
              %FinEvent{
                data: %Rujira.Fin.Events.OrderWithdraw{amount: nil, amount_exact: nil}
              }} = Events.parse(event)
    end

    test "routes range events to Fin envelope" do
      event = %{
        type: "wasm-rujira-fin/range.create",
        attributes: %{
          "_contract_address" => "thor1abc",
          "idx" => "1",
          "owner" => "thor1x",
          "high" => "2.0",
          "low" => "1.0",
          "skew" => "0",
          "spread" => "0.01",
          "fee" => "0.003",
          "base" => "1000",
          "quote" => "2000"
        }
      }

      assert {:ok, %FinEvent{address: "thor1abc", data: %RangeCreate{idx: 1}}} =
               Events.parse(event)
    end

    test "matches all FIN events at protocol level" do
      event = %{
        type: "wasm-rujira-fin/trade",
        attributes: %{
          "_contract_address" => "thor1abc",
          "side" => "Base",
          "price" => "fixed:100",
          "rate" => "100",
          "offer" => "1",
          "bid" => "100"
        }
      }

      assert {:ok, %FinEvent{}} = Events.parse(event)
    end
  end

  describe "parse/1 — Thorchain native routing" do
    test "routes swap" do
      attrs = %{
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
      }

      assert {:ok, %TcEvent{data: %Swap{pool: "BTC.BTC"}}} =
               Events.parse(%{type: "swap", attributes: attrs})
    end

    test "routes transfer" do
      assert {:ok, %TcEvent{data: %Transfer{sender: "a", recipient: "b", coins: [_]}}} =
               Events.parse(%{
                 type: "transfer",
                 attributes: %{"sender" => "a", "recipient" => "b", "amount" => "1rune"}
               })
    end

    test "routes oracle_price" do
      assert {:ok, %TcEvent{data: %OraclePrice{symbol: "ETH.ETH"}}} =
               Events.parse(%{
                 type: "oracle_price",
                 attributes: %{"symbol" => "ETH.ETH", "price" => "3800"}
               })
    end

    test "routes set_mimir" do
      assert {:ok, %TcEvent{data: %SetMimir{key: "Halt"}}} =
               Events.parse(%{type: "set_mimir", attributes: %{"key" => "Halt", "value" => "1"}})
    end

    test "routes bond" do
      assert {:ok, %TcEvent{data: %Bond{node_address: "thor1node"}}} =
               Events.parse(%{
                 type: "bond",
                 attributes: %{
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
                 }
               })
    end

    test "routes rewards" do
      assert {:ok, %TcEvent{data: %Rewards{bond_reward: 1000}}} =
               Events.parse(%{
                 type: "rewards",
                 attributes: %{
                   "bond_reward" => "1000",
                   "dev_fund_reward" => "10",
                   "income_burn" => "5",
                   "tcy_stake_reward" => "20",
                   "marketing_fund_reward" => "30",
                   "pol_reserve_reward" => "40"
                 }
               })
    end

    test "routes affiliate_fee" do
      assert {:ok, %TcEvent{data: %AffiliateFee{thorname: "t"}}} =
               Events.parse(%{
                 type: "affiliate_fee",
                 attributes: %{
                   "tx_id" => "TX1",
                   "memo" => "=:BTC.BTC",
                   "thorname" => "t",
                   "rune_address" => "thor1r",
                   "asset" => "BTC.BTC",
                   "gross_amount" => "1000",
                   "fee_bps" => "50",
                   "fee_amount" => "5"
                 }
               })
    end

    test "matches all Thorchain events at protocol level" do
      assert {:ok, %TcEvent{}} =
               Events.parse(%{type: "set_mimir", attributes: %{"key" => "Halt", "value" => "1"}})
    end
  end

  describe "parse/1 — ThorchainSwap routing" do
    test "routes wasm-rujira-thorchain-swap/* to ThorchainSwap envelope" do
      attrs = %{
        "_contract_address" => "thor1abc",
        "amount" => "58btc-btc",
        "quote_return" => "991226rune",
        "min_return" => "900000rune",
        "reserve_fee" => "199rune",
        "amm_fee" => "14868rune",
        "returned" => "900000rune",
        "memo" => "dummy"
      }

      assert {:ok,
              %ThorchainSwapEvent{address: "thor1abc", data: %ThorchainSwapSwap{memo: "dummy"}}} =
               Events.parse(%{type: "wasm-rujira-thorchain-swap/swap", attributes: attrs})
    end
  end

  describe "parse/1 — Ghost.Vault routing" do
    test "routes wasm-rujira-ghost-vault/* to Ghost.Vault envelope" do
      attrs = %{
        "_contract_address" => "thor1abc",
        "owner" => "thor1owner",
        "amount" => "1000",
        "shares" => "1000"
      }

      assert {:ok, %GhostVaultEvent{address: "thor1abc", data: %GhostVaultDeposit{amount: 1000}}} =
               Events.parse(%{type: "wasm-rujira-ghost-vault/deposit", attributes: attrs})
    end
  end

  describe "parse/1 — Ghost.Credit routing" do
    test "routes wasm-rujira-ghost-credit/* to Ghost.Credit envelope" do
      attrs = %{
        "_contract_address" => "thor1abc",
        "owner" => "thor1owner",
        "address" => "thor1account"
      }

      assert {:ok,
              %GhostCreditEvent{
                address: "thor1abc",
                data: %GhostCreditAccountCreate{address: "thor1account"}
              }} =
               Events.parse(%{type: "wasm-rujira-ghost-credit/account.create", attributes: attrs})
    end
  end

  describe "parse/1 — Revenue routing" do
    test "routes wasm-rujira-revenue/* to Revenue envelope" do
      attrs = %{
        "_contract_address" => "thor1abc",
        "denom" => "rune"
      }

      assert {:ok, %RevenueEvent{address: "thor1abc", data: %Run{asset: %{id: "THOR.RUNE"}}}} =
               Events.parse(%{type: "wasm-rujira-revenue/run", attributes: attrs})
    end
  end

  describe "parse/1 — Staking routing" do
    test "routes wasm-rujira-staking/* to Staking envelope" do
      attrs = %{
        "_contract_address" => "thor1abc",
        "owner" => "thor1owner",
        "amount" => "1000"
      }

      assert {:ok, %StakingEvent{address: "thor1abc", data: %StakingAccountBond{amount: 1000}}} =
               Events.parse(%{type: "wasm-rujira-staking/account.bond", attributes: attrs})
    end
  end

  describe "parse/1 — Brune routing" do
    test "routes wasm-rujira-brune/* to Brune envelope" do
      attrs = %{
        "_contract_address" => "thor1abc",
        "node" => "thor1node",
        "amount" => "100"
      }

      assert {:ok, %BruneEvent{address: "thor1abc", data: %BruneNodeBond{node: "thor1node"}}} =
               Events.parse(%{type: "wasm-rujira-brune/node.bond", attributes: attrs})
    end
  end

  describe "parse/1 — unmatched" do
    test "returns default event for not-yet-implemented protocols" do
      assert {:ok, %Rujira.Events.Event{type: "wasm-rujira-merge/deposit", attributes: %{}}} =
               Events.parse(%{type: "wasm-rujira-merge/deposit", attributes: %{}})
    end

    test "returns default event for unknown events" do
      assert {:ok, %Rujira.Events.Event{type: "something_random", attributes: %{}}} =
               Events.parse(%{type: "something_random", attributes: %{}})
    end

    test "returns error for invalid input" do
      assert {:error, :invalid_event} = Events.parse("not an event")
    end
  end

  describe "cast/1" do
    test "casts BlockEvent proto to map" do
      block_event = %Thorchain.Types.BlockEvent{
        event_kv_pair: [
          %{key: "type", value: "swap"},
          %{key: "pool", value: "BTC.BTC"},
          %{key: "id", value: "123"}
        ]
      }

      assert %{type: "swap", attributes: %{"pool" => "BTC.BTC", "id" => "123"}} =
               Events.cast(block_event)
    end

    test "casts a BlockEvent without a leading type pair to a nil-typed map" do
      block_event = %Thorchain.Types.BlockEvent{
        event_kv_pair: [
          %{key: "pool", value: "BTC.BTC"},
          %{key: "id", value: "123"}
        ]
      }

      assert %{type: nil, attributes: %{"pool" => "BTC.BTC", "id" => "123"}} =
               Events.cast(block_event)
    end

    test "casts a BlockEvent with no pairs at all to a nil-typed map" do
      block_event = %Thorchain.Types.BlockEvent{event_kv_pair: []}

      assert %{type: nil, attributes: %{}} = Events.cast(block_event)
    end
  end

  describe "cast/1 — ordered pairs" do
    test "keeps every pair in order, without the leading type" do
      block_event = %Thorchain.Types.BlockEvent{
        event_kv_pair: [
          %{key: "type", value: "swap"},
          %{key: "pool", value: "BTC.BTC"},
          %{key: "id", value: "123"}
        ]
      }

      assert Events.cast(block_event) == %{
               type: "swap",
               attributes: %{"pool" => "BTC.BTC", "id" => "123"},
               pairs: [{"pool", "BTC.BTC"}, {"id", "123"}]
             }
    end

    test "a repeated key keeps its last value in the map and every value in the pairs" do
      assert %{attributes: attributes, pairs: pairs} = Events.cast(two_fill_trade())

      assert Map.get(attributes, "price") == "mm:1.0002"
      assert Map.get(attributes, "side") == "Quote"

      assert for({"price", value} <- pairs, do: value) == ["fixed:1.0001", "mm:1.0002"]
      assert for({"side", value} <- pairs, do: value) == ["Base", "Quote"]
      assert for({"offer", value} <- pairs, do: value) == ["1000"]
    end

    test "an event without a leading type keeps all its pairs" do
      block_event = %Thorchain.Types.BlockEvent{
        event_kv_pair: [%{key: "pool", value: "a"}, %{key: "pool", value: "b"}]
      }

      assert Events.cast(block_event) == %{
               type: nil,
               attributes: %{"pool" => "b"},
               pairs: [{"pool", "a"}, {"pool", "b"}]
             }
    end

    test "an event with no pairs has none" do
      assert %{pairs: []} = Events.cast(%Thorchain.Types.BlockEvent{event_kv_pair: []})
    end
  end

  describe "parse/1 — ordered pairs" do
    test "a generic event from a BlockEvent carries its pairs" do
      block_event = %Thorchain.Types.BlockEvent{
        event_kv_pair: [
          %{key: "type", value: "coin_spent"},
          %{key: "spender", value: "thor1a"},
          %{key: "amount", value: "1rune"},
          %{key: "spender", value: "thor1b"}
        ]
      }

      assert Events.parse(block_event) ==
               {:ok,
                %Events.Event{
                  type: "coin_spent",
                  attributes: %{"spender" => "thor1b", "amount" => "1rune"},
                  pairs: [{"spender", "thor1a"}, {"amount", "1rune"}, {"spender", "thor1b"}]
                }}
    end

    test "a cast map without pairs parses as before, with none" do
      assert Events.parse(%{type: "coin_spent", attributes: %{"spender" => "thor1a"}}) ==
               {:ok,
                %Events.Event{type: "coin_spent", attributes: %{"spender" => "thor1a"}, pairs: []}}
    end

    test "pairs that are not a list are ignored rather than kept" do
      assert {:ok, %Events.Event{pairs: []}} =
               Events.parse(%{type: "coin_spent", attributes: %{}, pairs: nil})
    end

    test "a struct built the old way still matches a parsed event" do
      assert {:ok, %Events.Event{type: "coin_spent", attributes: %{"spender" => "thor1a"}}} =
               Events.parse(%{type: "coin_spent", attributes: %{"spender" => "thor1a"}})

      assert %Events.Event{type: "x", attributes: %{}} == Events.Event.new("x", %{})
      assert Events.Event.new("x", %{}, [{"a", "1"}]).pairs == [{"a", "1"}]
    end

    test "a typed event is built from the map, so it holds a repeated key's last value" do
      assert {:ok, %FinEvent{data: %Trade{} = trade}} = Events.parse(two_fill_trade())

      # One struct for two fills: the caller that must not merge them reads
      # `cast/1`'s pairs first.
      assert trade.side == :quote
      assert %{pairs: pairs} = Events.cast(two_fill_trade())
      assert Enum.count(pairs, &match?({"price", _}, &1)) == 2
    end
  end

  # The shape of the mainnet event behind this: one FIN `trade` with two `price`
  # and two `side` attributes but one `offer`, `bid` and `rate` - two fills, a
  # fixed order and the market maker, in one event.
  defp two_fill_trade do
    %Thorchain.Types.BlockEvent{
      event_kv_pair: [
        %{key: "type", value: "wasm-rujira-fin/trade"},
        %{key: "_contract_address", value: "thor1abc"},
        %{key: "price", value: "fixed:1.0001"},
        %{key: "side", value: "Base"},
        %{key: "price", value: "mm:1.0002"},
        %{key: "side", value: "Quote"},
        %{key: "offer", value: "1000"},
        %{key: "bid", value: "1000"},
        %{key: "rate", value: "1.0002"}
      ]
    }
  end

  describe "parse/1 — raw BlockEvent proto" do
    test "casts and parses in one step" do
      block_event = %Thorchain.Types.BlockEvent{
        event_kv_pair: [
          %{key: "type", value: "oracle_price"},
          %{key: "symbol", value: "ETH.ETH"},
          %{key: "price", value: "3800"}
        ]
      }

      assert {:ok, %TcEvent{data: %OraclePrice{symbol: "ETH.ETH", price: price}}} =
               Events.parse(block_event)

      assert Decimal.equal?(price, Decimal.new("3800"))
    end

    test "a raw BlockEvent without a leading type pair parses to the generic Event" do
      block_event = %Thorchain.Types.BlockEvent{
        event_kv_pair: [
          %{key: "pool", value: "BTC.BTC"},
          %{key: "id", value: "123"}
        ]
      }

      assert {:ok,
              %Rujira.Events.Event{type: nil, attributes: %{"pool" => "BTC.BTC", "id" => "123"}}} =
               Events.parse(block_event)
    end
  end

  describe "data_error?/1" do
    test "only an :invalid_* reason, bare or tagged, is the data's fault" do
      for reason <- [:invalid_attrs, :invalid_coin_format, {:invalid_message, %{}}],
          do: assert(Events.data_error?(reason))

      for reason <- [
            :timeout,
            :not_found,
            :invalid,
            nil,
            "invalid_attrs",
            {:height_unavailable, 7},
            {:invalid_attrs, 1, 2},
            %GRPC.RPCError{status: 14, message: "unavailable"}
          ],
          do: refute(Events.data_error?(reason))
    end
  end
end
