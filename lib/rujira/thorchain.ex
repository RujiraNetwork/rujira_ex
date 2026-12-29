defmodule Rujira.Thorchain do
  @moduledoc """
  Public API for THORChain base-layer queries.

  Pure delegation facade. Each resource module owns its struct, construction,
  and queries. Invalidation is `Rujira.Cache`'s: it follows from a read's
  sources, not from a call here.

  Every query takes a trailing `opts`, forwarded to `Rujira.Node.query/3`, so a
  caller can read at a `height:`. Every lookup here is cached per
  `Rujira.Cache`, resolved at `opts[:height]` or, without one, at the head -
  see the resource module.
  """

  alias Rujira.Thorchain.Address
  alias Rujira.Thorchain.Block
  alias Rujira.Thorchain.InboundAddress
  alias Rujira.Thorchain.LiquidityProvider
  alias Rujira.Thorchain.Mimir
  alias Rujira.Thorchain.Network
  alias Rujira.Thorchain.Oracle
  alias Rujira.Thorchain.OutboundFee
  alias Rujira.Thorchain.Pool
  alias Rujira.Thorchain.Quote
  alias Rujira.Thorchain.SecuredAsset
  alias Rujira.Thorchain.StreamingSwap
  alias Rujira.Thorchain.SwapQueue
  alias Rujira.Thorchain.TxVoter

  # --- Block ---

  defdelegate block(height \\ :latest, opts \\ []), to: Block, as: :get
  defdelegate block_observed_txs(block), to: Block, as: :observed_txs

  # --- Network ---

  defdelegate network(opts \\ []), to: Network, as: :get

  # --- Pool ---

  defdelegate pools(opts \\ []), to: Pool, as: :list
  defdelegate pool_from_id(id, opts \\ []), to: Pool, as: :from_id

  # --- Liquidity provider ---

  defdelegate liquidity_provider(asset, address, opts \\ []), to: LiquidityProvider, as: :get
  defdelegate liquidity_provider_from_id(id, opts \\ []), to: LiquidityProvider, as: :from_id

  # --- Mimir ---

  defdelegate mimirs(opts \\ []), to: Mimir, as: :list
  defdelegate mimir_from_id(key, opts \\ []), to: Mimir, as: :from_id
  defdelegate halted_pools(opts \\ []), to: Mimir

  # --- Inbound / outbound ---

  defdelegate inbound_addresses(opts \\ []), to: InboundAddress, as: :list
  defdelegate inbound_address_from_id(id, opts \\ []), to: InboundAddress, as: :from_id
  defdelegate outbound_fees(opts \\ []), to: OutboundFee, as: :list
  defdelegate outbound_fee_from_id(id, opts \\ []), to: OutboundFee, as: :from_id

  # --- Swaps ---

  defdelegate streaming_swaps(opts \\ []), to: StreamingSwap, as: :list
  defdelegate swap_queue(opts \\ []), to: SwapQueue, as: :list
  defdelegate quote_swap(params, opts \\ []), to: Quote, as: :swap

  # --- Oracle ---

  defdelegate oracle_prices(opts \\ []), to: Oracle, as: :list
  defdelegate oracle_price(symbol, opts \\ []), to: Oracle, as: :get

  # --- Secured assets ---

  defdelegate secured_assets(opts \\ []), to: SecuredAsset, as: :list
  defdelegate secured_asset_from_id(id, opts \\ []), to: SecuredAsset, as: :from_id

  # --- Observed-tx voter ---

  defdelegate tx_voter(hash, opts \\ []), to: TxVoter, as: :get
  defdelegate tx_voter_from_id(id, opts \\ []), to: TxVoter, as: :from_id

  # --- Address ---

  defdelegate module_address(name), to: Address
end
