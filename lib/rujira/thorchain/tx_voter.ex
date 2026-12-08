defmodule Rujira.Thorchain.TxVoter do
  @moduledoc """
  A transaction's observed-tx voter: how THORChain's validators observed an
  inbound, when they reached consensus on it, and what it has done since.

  - `id` is the tx hash, as given.
  - `tx` is the consensus observation, `nil` while there is none.
  - `height` is the THORChain height consensus was reached at. Read at a
    height `h`, `height == h` means consensus was reached at exactly `h`; a
    voter does not exist before consensus.
  - `finalised_height` is the height the inbound reached final,
    confirmation-counted consensus. **It is not write-once**: an inbound can
    read one `finalised_height` at its consensus block and a later one a block
    on, so do not treat the value read at the consensus block as final.
  - `outbound_height` is the height the outbound is scheduled for.
  - `txs` are the individual observations (signers are not kept), `actions`
    the outbounds planned for it, and `out_txs` the outbounds sent.

  A height of 0 is `nil`.

  Struct, construction, and queries. Use `Rujira.Thorchain` as the public API.
  """

  alias Rujira.Cache
  alias Rujira.Node
  alias Rujira.Thorchain.Block.Messages.ObservedTx
  alias Rujira.Thorchain.TxVoter.Proto
  alias Rujira.Thorchain.TxVoter.Tx
  alias Rujira.Thorchain.TxVoter.TxOutItem
  alias Thorchain.Types.Query.Stub
  alias Thorchain.Types.QueryObservedTx
  alias Thorchain.Types.QueryObservedTxVoter
  alias Thorchain.Types.QueryTxVotersRequest

  @typedoc "The node's observed-tx voter protobuf response, as `new/1` consumes it."
  @type raw :: %QueryObservedTxVoter{}

  # --- Struct ---

  defstruct id: nil,
            tx: nil,
            height: nil,
            finalised_height: nil,
            outbound_height: nil,
            txs: [],
            actions: [],
            out_txs: [],
            updated_vault: false,
            reverted: false

  @type t :: %__MODULE__{
          id: String.t() | nil,
          tx: ObservedTx.t() | nil,
          height: integer() | nil,
          finalised_height: integer() | nil,
          outbound_height: integer() | nil,
          txs: [ObservedTx.t()],
          actions: [TxOutItem.t()],
          out_txs: [Tx.t()],
          updated_vault: boolean(),
          reverted: boolean()
        }

  # --- Construction ---

  @doc "Builds a voter from the node's reply for the tx hash `id`."
  @spec new(String.t(), raw()) :: {:ok, t()} | {:error, term()}
  def new(id, %QueryObservedTxVoter{} = voter) do
    with {:ok, tx} <- consensus(voter.tx),
         {:ok, txs} <- Rujira.Enum.reduce_while_ok(voter.txs, &observed_tx/1),
         {:ok, actions} <- Rujira.Enum.reduce_while_ok(voter.actions, &TxOutItem.new/1),
         {:ok, out_txs} <- Rujira.Enum.reduce_while_ok(voter.out_txs, &Tx.new/1) do
      {:ok,
       %__MODULE__{
         id: id,
         tx: tx,
         height: zero_nil(voter.height),
         finalised_height: zero_nil(voter.finalised_height),
         outbound_height: zero_nil(voter.outbound_height),
         txs: txs,
         actions: actions,
         out_txs: out_txs,
         updated_vault: voter.updated_vault,
         reverted: voter.reverted
       }}
    end
  end

  # --- Queries ---

  @doc """
  The voter of the tx `hash`, read at `opts[:height]` or, without one, at the
  head, and cached per `Rujira.Cache`.

  A tx with no voter at that height is `{:error, :not_found}`, cached as a fact
  about the height. A height the node cannot serve is
  `{:error, {:height_unavailable, height}}`; any other error is returned
  unchanged.
  """
  @spec get(String.t(), Node.opts()) :: {:ok, t()} | {:error, term()}
  def get(hash, opts \\ []) do
    with {:ok, opts} <- Cache.pin(opts),
         {:ok, raw} <- query(hash, opts) do
      found(hash, raw)
    end
  end

  @spec from_id(String.t(), Node.opts()) :: {:ok, t()} | {:error, term()}
  def from_id(id, opts \\ [])
  def from_id("", _opts), do: {:error, :invalid_id}
  def from_id(id, opts) when is_binary(id), do: get(id, opts)
  def from_id(_id, _opts), do: {:error, :invalid_id}

  # --- Private ---

  defp query(hash, opts) do
    Cache.fetch({__MODULE__, :query, [hash]}, [:per_block], opts, fn _height ->
      absent(Node.query(&Stub.tx_voters/3, %QueryTxVotersRequest{tx_id: hash}, opts))
    end)
  end

  defp found(_hash, :none), do: {:error, :not_found}
  defp found(hash, raw), do: new(hash, raw)

  # THORNode answers a hash it holds no voter for with `tx: <hash> doesn't
  # exist` - a fact about the height, cached like a voter. Every other error is
  # the node's and is handed back unchanged.
  defp absent({:error, %GRPC.RPCError{message: message}} = result) when is_binary(message) do
    if String.contains?(message, "doesn't exist"), do: {:ok, :none}, else: result
  end

  defp absent(result), do: result

  defp consensus(%QueryObservedTx{tx: %Thorchain.Common.Tx{id: id}} = observed) when id != "",
    do: observed_tx(observed)

  defp consensus(_observed), do: {:ok, nil}

  defp observed_tx(observed), do: observed |> Proto.observed_tx_attrs() |> ObservedTx.new()

  defp zero_nil(0), do: nil
  defp zero_nil(value), do: value
end
