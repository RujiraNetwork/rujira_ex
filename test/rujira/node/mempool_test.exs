defmodule Rujira.Node.MempoolTest do
  @moduledoc """
  Pending transactions (issue 69): what a CometBFT node sends about them, and
  what a consumer wants from the library.

  The first part runs. It pins mainnet's answers
  (test/fixtures/websocket/mempool.json) and what the library does with them
  today. The second part is skipped: it states the behaviour asked for, and
  leaves open how it is delivered, which is the question in the pull request.
  """
  use ExUnit.Case, async: true

  alias Cosmos.Tx.V1beta1.Tx
  alias Rujira.Node.Subscription
  alias Rujira.Node.Subscription.Message
  alias Rujira.Test.FakeWebSocket

  @fast [backoff_base: 10, backoff_max: 40, connect_timeout: 500, ping_interval: 60_000]

  defp fixture, do: "test/fixtures/websocket/mempool.json" |> File.read!() |> JSON.decode!()

  defp hash(base64), do: :sha256 |> :crypto.hash(Base.decode64!(base64)) |> Base.encode16()

  describe "what a node sends" do
    test "unconfirmed_txs lists the pending transactions as bytes, cut at the limit" do
      result = fixture()["unconfirmed_txs"]["result"]

      # numbers are strings; `n_txs` counts this answer, `total` the mempool
      assert %{"n_txs" => "1", "total" => "1", "total_bytes" => "375", "txs" => [tx]} = result

      # a transaction is its signed bytes and nothing else: no hash, no time
      bytes = Base.decode64!(tx)
      assert byte_size(bytes) == 375
      assert hash(tx) == "9564D5A34CF779D78410685C61A82D82F33E20A93A9314AB28296EB1E41F8469"

      assert %Tx{body: %{messages: [%{type_url: "/cosmwasm.wasm.v1.MsgExecuteContract"}]}} =
               Tx.decode(bytes)
    end

    test "the same request over the websocket is answered under its id" do
      assert fixture()["unconfirmed_txs_empty"] == %{
               "jsonrpc" => "2.0",
               "id" => 2,
               "result" => %{"n_txs" => "0", "total" => "0", "total_bytes" => "0", "txs" => []}
             }
    end

    test "a Tx event is a committed transaction: it has a height and a result" do
      event = fixture()["tx_event"]["result"]

      assert event["query"] == "tm.event='Tx'"

      assert %{"height" => height, "tx" => tx, "result" => %{"gas_used" => _}} =
               event["data"]["value"]["TxResult"]

      assert event["events"]["tx.height"] == [height]
      # the hash is the SHA-256 of the bytes, which is how a pending
      # transaction and its commit are matched
      assert event["events"]["tx.hash"] == [hash(tx)]
    end

    test "today the library reads neither: both are frames it reports and skips" do
      fixture = fixture()

      for name <- ["tx_event", "unconfirmed_txs", "unconfirmed_txs_empty"] do
        assert Message.parse(JSON.encode!(fixture[name])) == {:error, :invalid_message}, name
      end
    end
  end

  describe "wanted" do
    @describetag skip: "issue 69: open until the maintainers say how the read is delivered"

    setup do
      name = Module.concat(__MODULE__, "S#{System.unique_integer([:positive])}")
      {:ok, _server, url} = FakeWebSocket.start()
      spec = {Subscription, Keyword.merge(@fast, url: url, name: name)}
      start_supervised!(Supervisor.child_spec(spec, id: name))

      %{name: name}
    end

    test "a process can ask to hear of pending transactions", %{name: name} do
      assert Subscription.subscribe(:new_tx, name: name) == :ok
      assert Subscription.unsubscribe(:new_tx, name: name) == :ok
    end

    test "a pending transaction is sent once, with its hash, its bytes and when it was first seen" do
      # The interim's subscribers get `{hash, bytes, first_seen}` once per
      # transaction, however many answers list it. The message and its
      # fields are not decided here.
      flunk("not implemented")
    end

    test "it is sent before its block, not with it" do
      # A `tm.event='Tx'` subscription cannot do this: it fires at commit.
      # On mainnet a transaction was listed as pending 0.7 to 5.7 seconds
      # (median 1.7) before its Tx event.
      flunk("not implemented")
    end

    test "the unconfirmed set can be read, with the mempool's total beside the list" do
      # A subscriber that joins late has missed what is already pending, and
      # the node cuts its answer at the limit, so `total` says whether the
      # list is all of it.
      flunk("not implemented")
    end

    test "a new_block subscriber is not affected, and a missed transaction costs nothing" do
      # Like `:new_block`, a hint: a consumer that hears of no pending
      # transaction still sees the transaction in its block.
      flunk("not implemented")
    end
  end
end
