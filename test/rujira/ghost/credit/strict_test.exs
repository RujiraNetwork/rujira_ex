defmodule Rujira.Ghost.Credit.StrictTest do
  # The strict decode never reads the node: no MockNode is scripted here, so a
  # read would answer `{:error, :not_configured}` and fail the decode.
  use ExUnit.Case, async: true

  alias Rujira.Assets
  alias Rujira.Coin
  alias Rujira.Ghost.Credit
  alias Rujira.Ghost.Credit.Account
  alias Rujira.Ghost.Credit.Collateral
  alias Rujira.Ghost.Credit.CollateralRatio
  alias Rujira.Ghost.Credit.Debt
  alias Rujira.Ghost.Credit.LiquidateMsg.Execute
  alias Rujira.Ghost.Credit.LiquidateMsg.Repay
  alias Rujira.Ghost.Credit.LiquidationPreferences.Order
  alias Rujira.Ghost.Vault.Borrower
  alias Rujira.Ghost.Vault.Delegate

  # test/fixtures/ghost_credit: the registry's answers at height 27,951,943.
  @credit "thor1ekkt8wfls055t7f7yznj07j0s4mtndkq546swutzv2de7sfcxptq27duyt"
  @usdc "eth-usdc-0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48"

  defp fixture(name),
    do: "test/fixtures/ghost_credit/#{name}.json" |> File.read!() |> JSON.decode!()

  defp account(attrs), do: Account.new(@credit, attrs, strict: true)
  defp config(attrs), do: Credit.new(attrs, strict: true)
  defp invalid(path), do: {:error, {:invalid_attrs, path}}

  describe "Account.new/3 with strict: true, on mainnet answers" do
    test "an indebted account: every value as the contract sent it" do
      assert {:ok, %Account{} = account} = account(fixture("account"))

      assert account.account == "thor10sdka6pqvkgleuw5sswffpqz666t5gsg879fwqfmgwpg9rchwvhs8tqn6p"
      assert account.id == "#{@credit}/#{account.account}"
      assert account.credit == @credit
      assert account.owner == "thor1fm2h9mp4xrrumdrjk2w97hltnrt2u2twpdc202"
      assert account.tag == "single"
      assert account.ltv == Decimal.new("0.859953097795752264")

      assert [%Collateral{coin: %Coin{asset: ltc, amount: 40_129_559_848}} = collateral] =
               account.collaterals

      assert Assets.to_native(ltc) == {:ok, "ltc-ltc"}
      assert collateral.value_full == Decimal.new("2522046525503.1648")
      assert collateral.value_adjusted == Decimal.new("1765432567852.21536")

      assert [%Debt{delegate: %Delegate{borrower: %Borrower{} = borrower} = delegate} = debt] =
               account.debts

      assert debt.value == Decimal.new("1518189205674.0222")
      assert delegate.address == account.account
      assert delegate.current == 1_518_341_039_778
      assert delegate.shares == Decimal.new("1384410488960.331368467598923446")
      assert borrower.address == @credit
      assert Assets.to_native(borrower.asset) == {:ok, @usdc}
      assert borrower.limit == 50_000_000_000_000
      assert borrower.current == 28_673_079_436_794
      assert borrower.available == 21_326_920_563_206
      assert borrower.shares == Decimal.new("26143870766292.652754327021292473")

      assert account.liquidation_preferences.messages == []
      assert account.liquidation_preferences.order == %Order{entries: [], limit: 100}
    end

    test "builds what the default decode builds, where the default decode does not coerce" do
      for attrs <- [fixture("account"), fixture("account_empty")] do
        assert account(attrs) == Account.new(@credit, attrs)
      end
    end

    test "an empty account and every account of a page" do
      assert {:ok, %Account{collaterals: [], debts: [], ltv: ltv}} =
               account(fixture("account_empty"))

      assert ltv == Decimal.new("0")

      %{"accounts" => page} = fixture("all_accounts_page")

      assert length(page) == 25
      for attrs <- page, do: assert({:ok, %Account{}} = account(attrs))
    end

    test "without strict: true it is new/2" do
      attrs = fixture("account")

      assert Account.new(@credit, attrs, []) == Account.new(@credit, attrs)
      assert Account.new(@credit, attrs, strict: false) == Account.new(@credit, attrs)
      assert Account.new(@credit, %{}, []) == {:error, :invalid_attrs}
    end
  end

  describe "Account.new/3 with strict: true, against the default decode" do
    test "a token-factory denom is named without a node read" do
      attrs =
        put_in(
          fixture("account"),
          ["collaterals", Access.at(0), "collateral", "coin", "denom"],
          "x/ruji"
        )

      assert {:ok, %Account{collaterals: [%Collateral{coin: %Coin{asset: asset}}]}} =
               account(attrs)

      assert asset == Assets.from_string("THOR.RUJI")
      assert Assets.to_native(asset) == {:ok, "x/ruji"}

      # the default decode asks the node, and none is configured here
      assert {:error, _} = Account.new(@credit, attrs)
    end

    test "an empty tag stays the empty string" do
      attrs = %{fixture("account") | "tag" => ""}

      assert {:ok, %Account{tag: ""}} = account(attrs)
      assert {:ok, %Account{tag: nil}} = Account.new(@credit, attrs)
    end

    test "a fractional amount is refused, where the default decode rounds it down" do
      attrs = put_in(fixture("account"), ["debts", Access.at(0), "debt", "current"], "1.5")

      assert account(attrs) == invalid("debts.0.debt.current")

      assert {:ok, %Account{debts: [%Debt{delegate: %Delegate{current: 1}}]}} =
               Account.new(@credit, attrs)
    end

    test "a float is refused, where the default decode accepts it" do
      attrs = %{fixture("account") | "ltv" => 1.5}

      assert account(attrs) == invalid("ltv")
      assert {:ok, %Account{}} = Account.new(@credit, attrs)
    end

    test "an empty amount is refused, where the default decode makes it nil" do
      attrs = put_in(fixture("account"), ["debts", Access.at(0), "debt", "borrower", "limit"], "")

      assert account(attrs) == invalid("debts.0.debt.borrower.limit")

      assert {:ok, %Account{debts: [%Debt{delegate: %Delegate{borrower: %Borrower{limit: nil}}}]}} =
               Account.new(@credit, attrs)
    end

    test "a collateral of an unknown kind is kept, with the contract's values" do
      attrs = %{
        fixture("account")
        | "collaterals" => [
            %{
              "collateral" => %{"limit_order" => %{"id" => 7}},
              "value_full" => "1",
              "value_adjusted" => "0.7"
            }
          ]
      }

      assert {:ok, %Account{collaterals: [unknown]}} = account(attrs)

      assert unknown == %Collateral.Unknown{
               kind: "limit_order",
               raw: %{"id" => 7},
               value_full: Decimal.new("1"),
               value_adjusted: Decimal.new("0.7")
             }
    end

    test "an unknown kind's values are still checked, and a variant must have one key" do
      unknown = %{"collateral" => %{"nft" => "7"}, "value_full" => "x", "value_adjusted" => "0"}
      attrs = %{fixture("account") | "collaterals" => [unknown]}

      assert account(attrs) == invalid("collaterals.0.value_full")

      for variant <- [%{"a" => 1, "b" => 2}, %{}] do
        two = %{unknown | "collateral" => variant, "value_full" => "1"}

        assert account(%{attrs | "collaterals" => [two]}) == invalid("collaterals.0.collateral")
      end
    end
  end

  describe "Account.new/3 with strict: true, liquidation preferences" do
    defp with_preferences(preferences),
      do: %{fixture("account") | "liquidation_preferences" => preferences}

    test "stored messages and an order" do
      msg = Base.encode64(~s({"swap":{}}))

      attrs =
        with_preferences(%{
          "messages" => [
            %{"repay" => @usdc},
            %{
              "execute" => %{
                "contract_addr" => "thor1fin",
                "msg" => msg,
                "funds" => [%{"denom" => "btc-btc", "amount" => "5"}]
              }
            }
          ],
          "order" => %{"limit" => 100, "map" => %{"ltc-ltc" => "btc-btc", "btc-btc" => "eth-eth"}}
        })

      assert {:ok, %Account{liquidation_preferences: preferences}} = account(attrs)

      assert [%Repay{asset: repay}, %Execute{} = execute] = preferences.messages
      assert Assets.to_native(repay) == {:ok, @usdc}
      assert execute.contract == "thor1fin"
      assert execute.msg == ~s({"swap":{}})
      assert execute.funds == [Coin.new(Assets.from_string("BTC-BTC"), 5)]

      assert [%Order.Entry{asset: first, after: first_after}, %Order.Entry{asset: second}] =
               preferences.order.entries

      assert {first.id, first_after.id, second.id} == {"BTC-BTC", "ETH-ETH", "LTC-LTC"}
      assert account(attrs) == Account.new(@credit, attrs)
    end

    test "each malformed part is named" do
      order = %{"limit" => 100, "map" => %{}}
      execute = %{"contract_addr" => "thor1fin", "msg" => "e30=", "funds" => []}
      messages = fn messages -> with_preferences(%{"messages" => messages, "order" => order}) end

      for {attrs, path} <- [
            {with_preferences(nil), "liquidation_preferences"},
            {with_preferences(%{"order" => order}), "liquidation_preferences.messages"},
            {with_preferences(%{"messages" => []}), "liquidation_preferences.order"},
            {messages.([%{"sell" => %{}}]), "liquidation_preferences.messages.0"},
            {messages.([%{"repay" => @usdc, "execute" => execute}]),
             "liquidation_preferences.messages.0"},
            {messages.([%{"repay" => @usdc}, %{"repay" => 5}]),
             "liquidation_preferences.messages.1.repay"},
            {messages.([%{"repay" => "not a denom"}]),
             "liquidation_preferences.messages.0.repay"},
            {messages.([%{"execute" => %{execute | "msg" => "!"}}]),
             "liquidation_preferences.messages.0.execute.msg"},
            {messages.([%{"execute" => Map.delete(execute, "funds")}]),
             "liquidation_preferences.messages.0.execute.funds"},
            {messages.([
               %{
                 "execute" => %{execute | "funds" => [%{"denom" => "btc-btc", "amount" => "1.5"}]}
               }
             ]), "liquidation_preferences.messages.0.execute.funds.0.amount"},
            {with_preferences(%{"messages" => [], "order" => %{"map" => %{}}}),
             "liquidation_preferences.order.limit"},
            {with_preferences(%{"messages" => [], "order" => %{"limit" => "100", "map" => %{}}}),
             "liquidation_preferences.order.limit"},
            {with_preferences(%{
               "messages" => [],
               "order" => %{"limit" => 1, "map" => %{"btc-btc" => 5}}
             }), "liquidation_preferences.order.map.btc-btc"}
          ] do
        assert account(attrs) == invalid(path), path
      end
    end
  end

  describe "Account.new/3 with strict: true, errors" do
    test "a missing key and a malformed value name the same field" do
      attrs = fixture("account")

      for key <- ~w(account owner tag collaterals debts ltv liquidation_preferences) do
        assert account(Map.delete(attrs, key)) == invalid(key), key
        assert account(%{attrs | key => 5}) == invalid(key), key
      end
    end

    test "every amount must be a string of digits within a Uint128" do
      path = ["debts", Access.at(0), "debt", "current"]

      for bad <- [
            "1.0",
            "-1",
            "+1",
            "1e3",
            " 1",
            "1 ",
            "",
            "0x1",
            1,
            1.0,
            nil,
            "340282366920938463463374607431768211456",
            String.duplicate("9", 40)
          ] do
        assert account(put_in(fixture("account"), path, bad)) == invalid("debts.0.debt.current"),
               inspect(bad)
      end

      max = "340282366920938463463374607431768211455"

      assert {:ok, %Account{debts: [%Debt{delegate: %Delegate{current: current}}]}} =
               account(put_in(fixture("account"), path, max))

      assert current == 2 ** 128 - 1
      assert {:ok, %Account{}} = account(put_in(fixture("account"), path, "0"))
    end

    test "every decimal must be a string of digits with an optional fraction" do
      for bad <- ["1.", ".5", "-0.5", "1e-3", "NaN", "Infinity", "", " 1", "1,5", 1, 0.5, nil] do
        assert account(%{fixture("account") | "ltv" => bad}) == invalid("ltv"), inspect(bad)
      end
    end

    test "a decimal as wide as the contract can send is kept exactly" do
      # a Uint128 before the point and 18 places after it: 57 significant digits
      wide = "340282366920938463463374607431768211455.123456789012345678"

      assert {:ok, %Account{ltv: ltv}} = account(%{fixture("account") | "ltv" => wide})
      assert Decimal.to_string(ltv, :normal) == wide
    end

    test "the nested parts of a collateral and a debt are named by their index" do
      attrs = fixture("account")
      [collateral] = attrs["collaterals"]
      [debt] = attrs["debts"]
      good_and = fn key, bad -> %{attrs | key => [hd(attrs[key]), bad]} end

      for {attrs, path} <- [
            {good_and.("collaterals", 5), "collaterals.1"},
            {good_and.("collaterals", Map.delete(collateral, "collateral")),
             "collaterals.1.collateral"},
            {good_and.("collaterals", Map.delete(collateral, "value_adjusted")),
             "collaterals.1.value_adjusted"},
            {good_and.(
               "collaterals",
               put_in(collateral, ["collateral", "coin"], %{"denom" => "ltc-ltc"})
             ), "collaterals.1.collateral.coin.amount"},
            {good_and.(
               "collaterals",
               put_in(collateral, ["collateral", "coin", "denom"], "nope")
             ), "collaterals.1.collateral.coin.denom"},
            {good_and.("debts", Map.delete(debt, "value")), "debts.1.value"},
            {good_and.("debts", Map.delete(debt, "debt")), "debts.1.debt"},
            {good_and.("debts", put_in(debt, ["debt", "addr"], nil)), "debts.1.debt.addr"},
            {good_and.("debts", put_in(debt, ["debt", "shares"], "x")), "debts.1.debt.shares"},
            {good_and.("debts", put_in(debt, ["debt", "borrower", "denom"], "nope")),
             "debts.1.debt.borrower.denom"},
            {good_and.("debts", put_in(debt, ["debt", "borrower", "available"], "1.5")),
             "debts.1.debt.borrower.available"}
          ] do
        assert account(attrs) == invalid(path), path
      end
    end

    test "an answer or a contract address of the wrong type" do
      assert account(nil) == invalid("")
      assert account([]) == invalid("")
      assert account(%Account{}) == invalid("")
      assert Account.new(nil, fixture("account"), strict: true) == invalid("")
    end

    test "the vault's older borrower shapes, without denom or available, still decode" do
      attrs = fixture("account")

      older =
        update_in(
          attrs,
          ["debts", Access.at(0), "debt", "borrower"],
          &Map.drop(&1, ["denom", "available"])
        )

      assert {:ok, %Account{debts: [%Debt{delegate: %Delegate{borrower: borrower}}]}} =
               account(older)

      assert {borrower.asset, borrower.available} == {nil, nil}
      assert account(older) == Account.new(@credit, older)
    end

    test "unknown extra keys are ignored at every level" do
      attrs =
        fixture("account")
        |> Map.put("new_field", 1)
        |> put_in(["debts", Access.at(0), "debt", "new_field"], 1)
        |> put_in(["collaterals", Access.at(0), "new_field"], 1)

      assert account(attrs) == account(fixture("account"))
    end
  end

  describe "Credit.new/2 with strict: true" do
    test "the mainnet config, exactly, without an address" do
      assert {:ok, %Credit{} = credit} = config(fixture("config"))

      assert {credit.id, credit.address} == {nil, nil}
      assert credit.code_id == 69

      assert credit.fee_address ==
               "thor1jduxxzpyyvrgzx7zcnl7e5cdj34tnq5jxy00a4wp86szye25dndq575c0y"

      assert credit.fee_liquidation == Decimal.new("0.01")
      assert credit.fee_liquidator == Decimal.new("0.005")
      assert credit.liquidation_max_slip == Decimal.new("0.3")
      assert credit.liquidation_threshold == Decimal.new("1")
      assert credit.adjustment_threshold == Decimal.new("0.9")
      assert credit.full_liquidation_threshold == 500_000

      assert length(credit.collateral_ratios) == 12

      denoms =
        Enum.map(credit.collateral_ratios, fn %CollateralRatio{asset: a} ->
          elem(Assets.to_native(a), 1)
        end)

      assert denoms == Enum.sort(Map.keys(fixture("config")["collateral_ratios"]))

      ratios = Map.new(credit.collateral_ratios, &{&1.asset.id, &1.ratio})
      assert ratios["BTC-BTC"] == Decimal.new("0.7")
      assert ratios["GAIA-ATOM"] == Decimal.new("0")
    end

    test "with the address Contracts.get/2 adds, it builds what the default decode builds" do
      attrs = Map.put(fixture("config"), "address", @credit)

      assert {:ok, %Credit{id: @credit, address: @credit}} = config(attrs)
      assert config(attrs) == Credit.new(attrs)
    end

    test "without strict: true it is new/1, which needs the address" do
      assert Credit.new(fixture("config"), []) == {:error, :invalid_attrs}
      assert Credit.new(fixture("config"), strict: false) == {:error, :invalid_attrs}
    end

    test "an older contract without a full liquidation threshold" do
      assert {:ok, %Credit{full_liquidation_threshold: nil}} =
               config(Map.delete(fixture("config"), "full_liquidation_threshold"))
    end

    test "anything malformed names its field" do
      attrs = fixture("config")

      for key <- ~w(code_id collateral_ratios fee_liquidation fee_liquidator fee_address
                    liquidation_max_slip liquidation_threshold adjustment_threshold) do
        assert config(Map.delete(attrs, key)) == invalid(key), key
      end

      for {attrs, path} <- [
            {%{attrs | "full_liquidation_threshold" => "-1"}, "full_liquidation_threshold"},
            {%{attrs | "full_liquidation_threshold" => "1.5"}, "full_liquidation_threshold"},
            {%{attrs | "code_id" => "69"}, "code_id"},
            {%{attrs | "liquidation_threshold" => 1}, "liquidation_threshold"},
            {%{attrs | "collateral_ratios" => %{"btc-btc" => "0.7x"}},
             "collateral_ratios.btc-btc"},
            {%{attrs | "collateral_ratios" => %{"nope" => "0.7"}}, "collateral_ratios.nope"},
            {%{attrs | "collateral_ratios" => []}, "collateral_ratios"},
            {Map.put(attrs, "address", 5), "address"}
          ] do
        assert config(attrs) == invalid(path), path
      end

      assert config(nil) == invalid("")
    end
  end
end
