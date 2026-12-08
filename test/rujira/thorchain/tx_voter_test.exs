defmodule Rujira.Thorchain.TxVoterTest do
  use Rujira.Test.CacheCase, async: false

  alias Rujira.Coin
  alias Rujira.Test.MockNode
  alias Rujira.Thorchain.Block.Messages.ObservedTx
  alias Rujira.Thorchain.TxVoter
  alias Thorchain.Common.Asset
  alias Thorchain.Types.QueryObservedTx
  alias Thorchain.Types.QueryObservedTxVoter
  alias Thorchain.Types.QueryTxVotersRequest
  alias Thorchain.Types.TxOutItem

  @hash "090BB6A6C0FFEE6F25"
  @height 29_005_183
  @metadata %{"x-cosmos-block-height" => "29005183"}

  defp coin(chain, symbol, amount, flags \\ []) do
    %Thorchain.Common.Coin{
      asset: struct(Asset, [chain: chain, symbol: symbol, ticker: symbol] ++ flags),
      amount: amount,
      decimals: 0
    }
  end

  defp observation(signers) do
    %QueryObservedTx{
      tx: %Thorchain.Common.Tx{
        id: @hash,
        chain: "TRON",
        from_address: "TFcGRibuInbound",
        to_address: "TKhhunRaVault",
        coins: [coin("TRON", "TRX", "3550000000")],
        gas: [coin("TRON", "TRX", "100000")],
        memo: "secure+:thor1AbC"
      },
      status: "done",
      out_hashes: ["5C418381OUT7850"],
      block_height: 77_123_456,
      signers: signers,
      observed_pub_key: "thorpub1vault",
      finalise_height: 77_123_456,
      aggregator: "",
      aggregator_target: "",
      aggregator_target_limit: ""
    }
  end

  defp voter do
    %QueryObservedTxVoter{
      tx_id: @hash,
      tx: observation([]),
      height: 29_005_182,
      txs: [observation(["thor1signer"])],
      actions: [
        %TxOutItem{
          chain: "TRON",
          to_address: "TFcGRibuInbound",
          vault_pub_key: "thorpub1vault",
          coin: coin("TRON", "TRX", "3542099600"),
          memo: "OUT:#{@hash}",
          max_gas: [coin("TRON", "TRX", "100000")],
          gas_rate: 1000,
          in_hash: @hash,
          out_hash: "",
          module_name: ""
        }
      ],
      out_txs: [
        %Thorchain.Common.Tx{
          id: "5C418381OUT7850",
          chain: "TRON",
          from_address: "TKhhunRaVault",
          to_address: "TFcGRibuInbound",
          coins: [coin("BTC", "BTC", "1028485", secured: true)],
          gas: [],
          memo: "OUT:#{@hash}"
        }
      ],
      finalised_height: 29_005_183,
      updated_vault: false,
      reverted: false,
      outbound_height: 0
    }
  end

  defp expect_voter(reply \\ {:ok, voter()}) do
    MockNode.expect(fn %QueryTxVotersRequest{tx_id: @hash} -> reply end)
  end

  describe "tx_voter/2" do
    test "maps the voter reply, with zero heights as nil" do
      expect_voter()

      assert {:ok, %TxVoter{} = voter} = Rujira.Thorchain.tx_voter(@hash, height: @height)

      assert voter.id == @hash
      assert voter.height == 29_005_182
      assert voter.finalised_height == 29_005_183
      assert voter.outbound_height == nil
      assert voter.updated_vault == false
      assert voter.reverted == false

      assert %ObservedTx{
               id: @hash,
               chain: "TRON",
               from: "TFcGRibuInbound",
               to: "TKhhunRaVault",
               memo: "secure+:thor1AbC",
               status: :done,
               out_hashes: ["5C418381OUT7850"],
               block_height: 77_123_456,
               aggregator: nil,
               coins: [%Coin{amount: 3_550_000_000} = trx]
             } = voter.tx

      assert trx.asset.id == "TRON.TRX"

      assert [%ObservedTx{id: @hash}] = voter.txs

      assert [
               %TxVoter.TxOutItem{
                 chain: "TRON",
                 to: "TFcGRibuInbound",
                 vault_pub_key: "thorpub1vault",
                 coin: %Coin{amount: 3_542_099_600},
                 memo: "OUT:" <> @hash,
                 max_gas: [%Coin{amount: 100_000}],
                 gas_rate: 1000,
                 in_hash: @hash,
                 out_hash: nil,
                 module_name: nil
               }
             ] = voter.actions

      assert [
               %TxVoter.Tx{
                 id: "5C418381OUT7850",
                 from: "TKhhunRaVault",
                 coins: [%Coin{amount: 1_028_485} = btc]
               }
             ] = voter.out_txs

      assert btc.asset.id == "BTC-BTC"
    end

    test "a voter with no consensus yet has no tx and no heights" do
      expect_voter(
        {:ok,
         %QueryObservedTxVoter{
           tx_id: @hash,
           tx: %QueryObservedTx{tx: %Thorchain.Common.Tx{id: ""}},
           height: 0,
           finalised_height: 0,
           outbound_height: 0,
           txs: [observation(["thor1signer"])]
         }}
      )

      assert {:ok,
              %TxVoter{
                id: @hash,
                tx: nil,
                height: nil,
                finalised_height: nil,
                outbound_height: nil,
                txs: [%ObservedTx{id: @hash}],
                actions: [],
                out_txs: []
              }} = Rujira.Thorchain.tx_voter(@hash, height: @height)
    end

    test "carries the block-height metadata" do
      expect_voter()

      assert {:ok, %TxVoter{}} = Rujira.Thorchain.tx_voter(@hash, height: @height)

      assert_received {:mock_node, %QueryTxVotersRequest{tx_id: @hash}, opts}
      assert Keyword.get(opts, :metadata) == @metadata
    end

    test "a second read at the same height is served from the cache" do
      expect_voter()

      assert {:ok, _} = Rujira.Thorchain.tx_voter(@hash, height: @height)
      assert {:ok, _} = Rujira.Thorchain.tx_voter(@hash, height: @height)

      assert_received {:mock_node, %QueryTxVotersRequest{}, _}
      refute_received {:mock_node, %QueryTxVotersRequest{}, _}
    end

    test "a tx the node does not know is :not_found, cached as a fact" do
      expect_voter(
        {:error,
         %GRPC.RPCError{status: 3, message: "tx: #{@hash} doesn't exist: invalid request"}}
      )

      assert {:error, :not_found} = Rujira.Thorchain.tx_voter(@hash, height: @height)
      assert {:error, :not_found} = Rujira.Thorchain.tx_voter(@hash, height: @height)

      assert_received {:mock_node, %QueryTxVotersRequest{}, _}
      refute_received {:mock_node, %QueryTxVotersRequest{}, _}
    end

    test "a height the node cannot serve keeps its height-unavailable mapping" do
      expect_voter(
        {:error, %GRPC.RPCError{status: 2, message: "failed to load state at height 29005183"}}
      )

      assert {:error, {:height_unavailable, @height}} =
               Rujira.Thorchain.tx_voter(@hash, height: @height)
    end

    test "any other node error is returned unchanged and not cached" do
      error = %GRPC.RPCError{status: 14, message: "upstream connect error"}
      expect_voter({:error, error})

      assert {:error, ^error} = Rujira.Thorchain.tx_voter(@hash, height: @height)
      assert {:error, ^error} = Rujira.Thorchain.tx_voter(@hash, height: @height)

      assert_received {:mock_node, %QueryTxVotersRequest{}, _}
      assert_received {:mock_node, %QueryTxVotersRequest{}, _}
    end
  end

  describe "from_id/2" do
    test "round-trips the voter's id at a height" do
      expect_voter()

      assert {:ok, voter} = Rujira.Thorchain.tx_voter(@hash, height: @height)
      assert {:ok, ^voter} = TxVoter.from_id(voter.id, height: @height)
      assert {:ok, ^voter} = Rujira.Thorchain.tx_voter_from_id(voter.id, height: @height)
    end

    test "an empty id is :invalid_id" do
      assert {:error, :invalid_id} = TxVoter.from_id("")
    end
  end
end
