# Changelog

All notable changes to this project are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## Unreleased

### Upgrading

- A THORChain event's coin of `THOR.RUJI` carries `metadata: nil` (see
  Changed). Code that reads the name, decimals or icon off the asset of a
  parsed `swap`, `outbound`, `refund`, `bond`, `rebond` or `withdraw` coin
  calls `Rujira.Assets.load_metadata/2` on it, and code that compares such an
  asset with `==` against one from `Rujira.Assets.from_id/2` compares their
  `id` instead. Nothing changes for a caller of `from_id/2` or `from_denom/2`
  that does not pass the new option.

- `Rujira.Ghost.Credit.Account` can hold a
  `Rujira.Ghost.Credit.Collateral.Unknown` in `collaterals` (see Changed).
  Code that reads `collateral.coin` off every entry matches on
  `%Rujira.Ghost.Credit.Collateral{}` first. No contract on mainnet sends
  another kind today, so nothing changes until one does.

### Added

- `Rujira.Ghost.Credit.Account.new/3` and `Rujira.Ghost.Credit.new/2` take
  `strict: true` for a strict decode of the contract's answer, for a caller
  that archives it or does not want it coerced. It builds the same structs,
  never reads the node (denoms are named with `metadata: false`), and refuses
  what the default decode coerces: an amount must be a string of digits within
  a `Uint128` (`"1.5"` and `1.0` are refused, not rounded down), a decimal a
  string of digits with an optional fraction, and nothing may be missing. An
  empty `tag` stays `""`. A collateral of a kind other than `coin` is kept as
  the new `Rujira.Ghost.Credit.Collateral.Unknown` (`kind`, `raw`, and the two
  values the contract reported) instead of failing the account. The config
  decodes without an `address`, which the contract's answer does not carry.
  An error names the field: `{:error, {:invalid_attrs, "debts.0.debt.current"}}`.
  The default decode, and every query, is unchanged.
- `Rujira.Assets.from_id/2` and `from_denom/2` take `metadata: false`, which
  names an asset without reading the node. Since 0.7.1 both read `x/ruji`'s
  denom metadata to name `THOR.RUJI`, so naming an asset this library names
  itself failed whenever the node was down or not yet reachable - at boot, or
  while parsing configuration. With the option, `THOR.RUJI` / `x/ruji` is that
  same asset with `metadata: nil`, and any other `x/…` denom is named as one
  the node holds no metadata for (`bRUNE`, `s` + the bond denom's ticker, else
  the denom with `x/` stripped), which can differ from the chain's symbol. The
  default is unchanged. The `Rujira.Assets` moduledoc now lists which calls
  read the node.

### Changed

- `Rujira.Ghost.Credit.Collateral.new/1`, and through it
  `Rujira.Ghost.Credit.Account.new/2` and every account query, keeps a
  collateral of a kind other than `coin` as a
  `Rujira.Ghost.Credit.Collateral.Unknown` instead of answering
  `{:error, :invalid_attrs}`. That error failed the account, and one such
  account failed the whole `Account.list/2`: the day the contract adds a
  collateral kind, every listing would have stopped. A variant that is not a
  map of exactly one key, or one without its two values, is still an error.

- `Rujira.Coin.from_asset_string/1` names its assets with `metadata: false`,
  so it never reads the node. The THORChain event parsers use it for their
  `coin` attributes: since 0.10.0 `Rujira.Events.parse/1` on an `outbound` or
  `refund` that moves RUJI read the node, and with none reachable returned
  `{:error, :invalid_coin_format}` - which `Rujira.Thorchain.Block.get/2` took
  for bad data and degraded to a generic event. Such an event now parses the
  same with or without a node. The cost is that its `THOR.RUJI` asset no
  longer carries the chain's metadata.

### Fixed

- `Rujira.Amount.new/1` no longer raises on a wide value. It floored through
  `Decimal.round/3`, which works within the 34 digits of the `Decimal.Context`
  and raised `Decimal.Error` from 35 digits on - a `Uint128` has up to 39 and
  a `Uint256` up to 78, so a large enough amount in a contract's answer
  crashed the caller instead of returning. It now floors with integer
  arithmetic: every value up to `Rujira.Math.max_digits/0` (96) digits is
  kept exactly, a wider one and a `Decimal` that is `NaN` or an infinity are
  `{:error, :invalid_amount}`. Every result that did not raise before is
  unchanged.

- `Rujira.Coin.from_asset_string/1` returns an error that is not the string's
  fault unchanged, as `parse/1` does, instead of relabelling every failure to
  resolve an id as `{:error, :invalid_coin_format}`. Its spec is widened to
  `{:error, term()}` to match.

## 0.11.0

In sync with the contracts on `rujira` `main` at `a93b11f`: FIN v3.0.4, bRUNE
v3.3.1, Ghost vault v1.2.0 and thorchain-swap v1.5.0. An oracle-priced FIN
order now parses while its oracle has no price.

### Upgrading from 0.10.x

Three values can reach a caller that could not before:

- `Rujira.Fin.Order`'s `rate`, `offer_value`, `remaining_value` and
  `filled_value` are `nil` while the order's oracle has no price. The read used
  to raise, so only code that does math on these fields needs a `nil` case.
- `Rujira.Brune.Node`'s `status` can be `:unknown`. An exhaustive match on the
  status, or an enum built from it, needs the new value.
- A Ghost vault's `transfer_debt` event is a
  `Rujira.Ghost.Vault.Events.TransferDebt`, no longer a generic
  `%Rujira.Events.Event{}` in the vault envelope.

`decimal` and the optional `mint` have higher floors (see Changed), so
resolving 0.11.0 needs `mix deps.update decimal mint hpax` if your lock holds
older ones. An `override: true` on either bypasses its floor.

### Added

- `Rujira.ThorchainSwap.Strategy` has a `max_quote_tiers` field: how many price
  tiers a v1.5.0 strategy quotes in one FIN maker commitment. It was silently
  dropped before. It is `nil` for strategies before v1.5.0, which do not serve
  it; a served value that is not a non-negative integer is
  `{:error, :invalid_attrs}`.
- `Rujira.ThorchainSwap.pair_pricing/4` reads what a v1.5.0 strategy charges on
  one pair, as a `Rujira.ThorchainSwap.PairPricing`: the `reserve_fee` and
  `spread_bps` in force, and the pair's own overrides, `nil` where it inherits
  the strategy's.
- `Rujira.Ghost.Vault.Events.TransferDebt`: the `transfer_debt` event of a
  v1.2.0 Ghost vault, which moves debt from one borrower to another. It used to
  come out as a generic `%Rujira.Events.Event{}` in the vault envelope. No
  `Borrow` or `Repay` accompanies it, so a consumer that tracks debt by those
  two must handle it as well.
- `Rujira.Brune.State.Revenue` has a `due` field, the accrued part of `pending`,
  and `Rujira.Brune.Pool` a `minimum_bond_fallback` field. Both are `nil` for a
  pool before v3.3.0.
- `Rujira.Fin.MarketMaker.Quote` has a `preflight` field, `false` when the maker
  does not serve it.

### Fixed

- `Rujira.Fin.Order` no longer raises on an oracle-priced order whose oracle has
  no price, such as a halted pool. Its `rate`, `offer_value`, `remaining_value`
  and `filled_value` are `nil`, so a consumer that does math on them must handle
  `nil`.
- A bRUNE node with the contract's `unknown` status is `status: :unknown`. It
  used to fail the whole pool state with `{:error, :invalid_status}`.

### Changed

- Dependency floors raised past their security advisories: `decimal` to
  `~> 3.2 and >= 3.2.1` (EEF-CVE-2026-137152) and the optional `mint` to
  `~> 1.12` (EEF-CVE-2026-144982, a skipped TLS hostname check, and five
  resource-exhaustion advisories). `hpax`, which `mint` brings in, has three of
  its own fixed in 1.1.1. Drops `decimal` 3.1.x and 3.2.0, and `mint` below
  1.12.

## 0.10.0

Secured flows: five THORChain events that mark the steps of a `secure+`
deposit or `secure-` withdrawal now parse into typed structs, a transaction's
observed-tx voter can be read at a height, and secured memos can be recognised.
No existing struct field is removed or retyped. The `grpc` floor is raised
past a security advisory (see Changed).

### Upgrading from 0.9.x

One behaviour changes for existing callers:
`secured_asset_deposit`, `secured_asset_withdraw`, `scheduled_outbound`,
`outbound` and `refund` events used to come out of `Rujira.Events.parse/1` (and
so out of `Rujira.Thorchain.Block.get/2`) as the generic
`%Rujira.Events.Event{}` with their raw attribute map. They now come out as
`%Rujira.Thorchain.Events.Event{data: <typed struct>}`. A consumer that matched
any of these five types as `%Rujira.Events.Event{}` must match the typed structs
instead; it no longer receives the generic event for them. No other code
changes are required.

For these five types, a missing required attribute, or an unparseable or empty
required number (`amount`, `code`, `coin_amount`, `coin_decimals`, `gas_rate`)
or coin, is now `{:error, _}` from `Rujira.Events.parse/1` - never a silent
`nil` or `0`. In a block, such an event keeps its slot as the generic
`%Rujira.Events.Event{}` and is logged, as for any other malformed known event.

`grpc` now requires `~> 1.1` (see Changed), so resolving 0.10.0 needs
`mix deps.update grpc` if your lock holds `grpc` 1.0.x. An `override: true` on
`grpc` bypasses this floor: check it resolves to 1.1.0 or later.

### Added

- **Secured-asset events.** `Rujira.Thorchain.Events.SecuredAssetDeposit`
  (`secured_asset_deposit`) and `Rujira.Thorchain.Events.SecuredAssetWithdraw`
  (`secured_asset_withdraw`) carry `tx_id`, `asset`, `amount` (integer),
  `rune_address` and `asset_address` (#55).
- **Outbound and refund events.** `Rujira.Thorchain.Events.Outbound`
  (`outbound`) carries `in_tx_id` (the inbound it settles), `id` (the outbound
  hash), `chain`, `from`, `to`, `coins` and `memo`. `id` is `nil` when the
  chain emits THORChain's blank tx id (64 zeros), as a native THOR outbound
  does. `Rujira.Thorchain.Events.Refund` (`refund`) carries `id` (the refunded
  inbound), `code` (integer), `reason` (verbatim, so a failed refund keeps
  `fail to refund`), `chain`, `from`, `to`, `coins` and `memo`. `coins` is
  parsed from THORNode's comma-separated coin string into `[Rujira.Coin.t()]`,
  secured (`-`) and trade (`~`) assets included; an empty string is `[]` (#56).
- **Scheduled outbound event.** `Rujira.Thorchain.Events.ScheduledOutbound`
  (`scheduled_outbound`) carries `in_hash`, `out_hash` (`nil` until signed),
  `chain`, `to`, `coin`, `coin_decimals` (integer), `memo`, `vault_pub_key`,
  `gas_rate` (integer),
  `module_name` and `max_gas` (a list of coins in index order) (#57).
- In all five events, tx ids and addresses keep the chain's casing, and an
  empty `memo` is `nil`.
- **Observed-tx voter.** `Rujira.Thorchain.tx_voter(hash, opts)` (and
  `tx_voter_from_id/2`) reads a transaction's `%Rujira.Thorchain.TxVoter{}`
  at `height:` or the head, cached per `Rujira.Cache` at its height. It
  carries `tx` (the consensus observation), `height` (consensus height: read
  at `h`, `height == h` means consensus was reached at exactly `h`),
  `finalised_height`, `outbound_height` (each `nil` when 0), `txs`, `actions`,
  `out_txs`, `updated_vault` and `reverted`. **`finalised_height` is not
  write-once**: the value read at the consensus block can move on a later
  block, so do not treat it as final there. A tx with no voter at the height
  is `{:error, :not_found}`, cached; a height the node cannot serve is
  `{:error, {:height_unavailable, height}}` (#58).
- **Secured memo parser.** `Rujira.Thorchain.Memo.parse/1` returns
  `{:ok, {:secured_deposit, address}}` for `secure+:<address>` and
  `{:ok, {:secured_withdraw, address}}` for `secure-:<address>`. The prefix is
  matched case-insensitively, the address keeps its casing and is not
  validated, and text after a `|` and trailing fields are ignored, as in
  THORNode. Any other memo
  (including `nil` and `""`) is `{:error, :unsupported}`; a secured prefix
  with no address is `{:error, :invalid_memo}`. It never raises (#59).

### Changed

- Dependency floor raised past a security advisory: `grpc` to `~> 1.1`
  (EEF-CVE-2026-121808, memory exhaustion via compressed Erlang terms in the
  Erlpack codec, fixed in `grpc_core` 1.1.0). Drops `grpc` 1.0.x.

## 0.9.0

Additive release following the upstream rujira `feat/optimize` contracts: every
new contract shape decodes, and every shape served today decodes exactly as in
0.8.0. No field is removed or retyped; the only widened type is `skew`, which
is `nil` when the contract omits it.

### Upgrading from 0.8.x

No code changes are required. Things to expect:

- Structs gain fields: `Strategy.quarantined_vaults`, `Network.available_pools_rune`,
  `Guard.prepared_facts`, `offer_exact`/`amount_exact` on the FIN order events.
  Tests that snapshot these structs byte for byte need regenerating.
- After the on-chain FIN/brune upgrade, `skew` is `nil` on new ranges. Any
  consumer field that declares it non-null (e.g. a GraphQL `non_null`) must
  become nullable.
- A FIN `swap` event now parses to `%Rujira.Fin.Events.Swap{}` instead of a
  generic event.

### Added

- **thorchain-swap quarantined vaults.** `%Rujira.ThorchainSwap.Strategy{}`
  gains `quarantined_vaults`, read by `load/2` from the `vaults` reply's
  `quarantined_vaults` with the same vault parser. It is `[]` when the reply
  does not carry the key; `vaults` is unchanged (#52).
- FIN order events carry an exact `Decimal` amount alongside the existing
  integer: `offer_exact` on `OrderCreate`, `amount_exact` on `OrderIncrease`,
  `OrderRetract` and `OrderWithdraw`. Upgraded contracts emit fractional atomic
  amounts (e.g. `"1000.37"`); summing the exact field reconciles with the
  contract exactly. The integer fields are unchanged (rounded down). An empty
  amount (`""`) still decodes to `nil`, and the exact field is then `nil` too;
  that is the only case it is `nil` (#49).
- `%Rujira.ThorchainArb.Guard{}.prepared_facts` (boolean): read from the
  config's `prepared_facts` on upgraded guards, otherwise derived as
  `not is_nil(prepared_fin_checksum)`. `prepared_fin_checksum` is kept and is
  `nil` on the new shape. A non-boolean `prepared_facts` is rejected with
  `{:error, :invalid_attrs}` (#50).
- `Thorchain.Types.SwapState` decodes `intermediate_rune` (field 12) instead of
  dropping it (#53).
- `%Rujira.Thorchain.Network{}.available_pools_rune` is the network query's
  available pools RUNE as an `Amount`, or `nil` when the node omits it (#53).
- `Rujira.Fin.Events.Swap`: the FIN taker `wasm-rujira-fin/swap` event is
  parsed into a typed struct (`owner`, `side`, `sent`, `received`, `fee`,
  `price`) instead of falling through as a generic event (#51).

### Fixed

- **Optional `skew`.** Upgraded FIN and brune contracts no longer send `skew`.
  A FIN `range.create` event, a FIN fixed range (`Rujira.Fin.Range.Fixed`) and a
  brune pool's range config (`Rujira.Brune.Pool.Range`) now parse without it,
  with `skew: nil` (not `0`). Shapes that carry `skew` parse as before. The
  `skew` types widen to `Decimal.t() | nil` (#48).

## 0.8.0

Breaking release: FIN, Ghost and block parsing now cover every config and
response shape mainnet has served, and a block whose parse hit a node failure
is returned as an error instead of being cached with generic events.

### Migrating from 0.7.x

- **FIN market makers.** `%Rujira.Fin.Pair{}.market_makers` is a list of
  `Rujira.Fin.Pair.MarketMaker` structs, not of addresses. Replace
  `pair.market_makers` with `Enum.map(pair.market_makers, & &1.address)`, and
  guard for `nil` first: an S1 pair (no market-maker key in its config) now
  reads `market_makers: nil`, not `[]` (#30).
- **New `nil` fields.** These fields are `nil` when the shape being read does
  not carry them. Match on `nil` before using them:
  - `Rujira.Fin.Pair`: `fee_range`, `range_delta` and `range_min` (`nil`
    before S3, and for whichever of them a shape lacks); `commits` (`nil`
    before S6); `arb_market_makers` and `arb_commits` (`nil` before S7). An
    empty list on the wire is `[]`, not `nil` (#31, #32).
  - `Rujira.Ghost.Credit.full_liquidation_threshold` is
    `non_neg_integer() | nil`: `nil` for the pre-v1.0.2 config (C1), and the
    struct default (#40).
  - `Rujira.Ghost.Vault.fee` and `fee_address` are `nil` for a vault from
    before upstream `1303d28` (v1.0.0 to v1.0.5). `fee` is
    `Decimal.t() | nil` and its struct default is `nil`, no longer
    `Decimal.new(0)`, so guard before doing arithmetic on it (#41).
  - `Rujira.Ghost.Vault.Borrower.available` is `Amount.t() | nil` (`nil` for
    the v0.0.1 shape, and the struct default), and `asset` is `nil` for the
    pre-v1.0.0 shapes, which have no `denom`. These reads used to fail on
    pre-v1.0.0 vaults; they now succeed with the `nil`s (#42).
  - Additive but also `nil`-able: `Rujira.ThorchainSwap.Strategy.arb_guard`
    (`nil` before v1.4.0) and `Rujira.Ghost.Vault.Status.interest` (`nil`
    from v1.0.0) (#37, #42).
- **Block reads can fail.** `Rujira.Thorchain.Block.get/2` and
  `Block.fetch_uncached/2` (and `Block.new/1`, `Rujira.Thorchain.block/0,2`)
  return `{:error, reason}` when parsing a block's events or messages hits a
  node, transport or timeout failure, `{:height_unavailable, _}` or any other
  non-data reason. Such a block is not cached. Treat `{:error, _}` as a gap to
  retry or backfill rather than assuming `{:ok, block}`. Malformed data
  (`:invalid_*`) still degrades to the generic event or message with a
  warning; `Rujira.Events.data_error?/1` tells the two apart (#27, #38, #39).
- **Wider return contracts.** `Rujira.Thorchain.Block.Messages.parse/4`
  returns `{:ok, message}` or `{:error, reason}`, not a bare message, and
  `Rujira.Thorchain.Block.Tx.new/3` returns `{:ok, tx}` or
  `{:error, reason}`, not a bare `Tx`. Direct callers must match the tuple
  (#39).
- **`Rujira.Coin.parse/1` passes non-data errors through.** A failed
  denom-metadata read for an `x/` denom comes back unchanged, not as
  `{:error, :invalid_coin_format}`. Code that matched only
  `:invalid_coin_format` must handle other reasons too (#38).
- **Stricter shape recognition.** Data that 0.7.3 accepted, or partly
  dropped, is now `{:error, _}` when it matches no known shape:
  - `Rujira.Fin.Pair`: an `{addr, arb}` market-maker object on a shape before
    S8 (objects are S8-only); a market-maker entry of unknown shape; an arb
    market maker of unknown kind; a key from a later shape without the rest of
    that shape; `range_delta` without a range fee, or both `fee_amm` and
    `fee_range` - all `{:error, :invalid_attrs}`. A non-numeric range value is
    `{:error, :invalid_decimal}`, and a commit `msg` that is not valid base64
    is `{:error, :invalid_msg}` (#30, #31, #32).
  - `Rujira.ThorchainSwap.Strategy`: an `arb_guard` that is neither a string
    nor `null` is `{:error, :invalid_attrs}` (#37).
  - `wasm-rujira-fin/arb_lot` parses into `Rujira.Fin.Events.ArbLot` instead
    of a generic `Rujira.Events.Event`; match on the new struct. An unknown
    `arb_objective` is `{:error, :invalid_arb_objective}`, which in a block
    degrades the event to the generic one (#33).
  - `Rujira.Deployments.from_address/1` on a `rujira-thorchain-arb` guard
    resolves to `Rujira.ThorchainArb.Guard` instead of returning
    `{:error, :not_found}` (#35).

### Added

- FIN's `wasm-rujira-fin/arb_lot` event parses into
  `Rujira.Fin.Events.ArbLot` (provider, `offer`/`ask` coins, the three
  surplus/fee values as amounts, `arb_objective` as `:fin_surplus` or
  `:total_rujira_surplus`, and `valuation` as a decimal). It was a generic
  event before. An unknown `arb_objective` fails the parse with
  `{:error, :invalid_arb_objective}` (#33).
- `Rujira.ThorchainSwap.Strategy` has an `arb_guard` field: the address of
  the VS v2 `rujira-thorchain-arb` guard a v1.4.0 strategy serves. It is `nil`
  for strategies before v1.4.0 and for a v1.4.0 strategy serving `null`; any
  other non-string `arb_guard` is `{:error, :invalid_attrs}`.
  `list_strategies/1` returns v1 and v2 strategies together (#37, #28).
- `Rujira.ThorchainArb`, reading `rujira-thorchain-arb` guard contracts with
  `get/2`, `list/0,1` and `from_id/2` into `Rujira.ThorchainArb.Guard`.
  `Deployments` now resolves the contract name, so `from_address/1` on a guard
  no longer returns `{:error, :not_found}`. The config is mapped exactly as
  the contract's `InstantiateMsg`: `markets` and `denoms` stay raw strings,
  `fee` is split into `fee` and `fee_address`, and `prepared_fin_checksum` is
  decoded bytes or `nil` when omitted (#35).
- `Rujira.ThorchainArb.status/1,2` reads a guard's live status into
  `Rujira.ThorchainArb.Status` (`height`, `claimed_pools`, `pending_hedges`,
  `paused`), so a consumer can tell whether a guard is paused. It is cached
  per block, and node errors come back unchanged (#36).
- `Rujira.Coin.parse_single/1`: `parse/1` for a string that must hold exactly
  one coin; any other count is `{:error, :invalid_coin_format}`.
- `Rujira.Events.data_error?/1`: whether a parse failure is the data's fault
  (`:invalid_*` or `{:invalid_*, _}`) rather than a failure a retry may
  clear (#38).
- `Rujira.Fin.Pair` has `fee_range`, `range_delta` and `range_min` as
  decimals, and parses config shapes S3 (v1.2/v1.3, whose `fee_amm` is read
  into `fee_range`), S4 (v2.0.0) and S5 (v2.1.x). A field a shape does not
  carry is `nil`, so S0-S2 pairs have `nil` for all three. A config with
  `range_delta` but neither range fee, or with both `fee_amm` and `fee_range`,
  is `{:error, :invalid_attrs}`; a non-numeric value is
  `{:error, :invalid_decimal}` (#31).
- `Rujira.Fin.Pair` has `arb_market_makers` (a list of
  `Rujira.Fin.Pair.ArbMarketMaker`, with `address` and a `kind` of
  `:endblock` or the obsolete, still-accepted `:standard`), and `commits` and
  `arb_commits` (lists of `Rujira.Fin.Pair.Commit`, with `address` and `msg`
  as base64-decoded bytes, not JSON-parsed). It parses config shapes S6
  (fin/v2.2.0, `commits`), S7 (`9126d72`, adding `arb_market_makers` and
  `arb_commits`) and S8 (`dacb42c`) in full; on 0.7.3 these keys were
  dropped. Shapes before S6 have `nil` for all three, and S6 has `nil` for the
  two arb fields; an empty list on the wire is `[]`. A commit `msg` that is
  not valid base64 is `{:error, :invalid_msg}`. An arb market maker of unknown
  kind is `{:error, :invalid_attrs}`, and so is a config carrying a later
  shape's key without the rest of that shape, or a shape before S8 with an
  `{addr, arb?}` market-maker object. The `Pair` moduledoc has a version table
  for S0-S8 (#32).
- `Rujira.Node.subscribe/2` and `unsubscribe/2` (#46): a push-based wake-up for
  new blocks. With `config :rujira_ex, websocket: "ws://<node>:<rpc
  port>/websocket"`, `Rujira.Application` starts `Rujira.Node.Subscription`,
  which subscribes to `tm.event='NewBlockHeader'` over the node's CometBFT
  websocket and sends every subscribed process `{:rujira_new_block,
  height}` - ascending, each height at most once per connection. The block
  itself is still fetched over gRPC; a missed message costs latency only.
  It reconnects and resubscribes with exponential backoff and jitter,
  pings the node, skips frames it cannot read, keeps its subscribers across
  reconnects, and emits `[:rujira, :node, :subscription, :connect |
  :disconnect | :new_block | :invalid_frame]`. Without `:websocket` nothing
  starts and `subscribe/2` returns `{:error, :not_configured}`. See the new
  guide, [New blocks](guides/new_blocks.md).
- `:mint_web_socket` (`~> 1.0`) is a new **optional** dependency, needed
  only for the subscription. `:mint` is now optional for every environment
  rather than a dev-only dependency.

### Changed

- **Breaking:** `Rujira.Ghost.Vault` parses every vault `config` shape (#41).
  A vault from before upstream `1303d28` (v1.0.0 to v1.0.5) now reads with
  `fee: nil` and `fee_address: nil` instead of failing `get/2` and the whole of
  `Rujira.Ghost.list_vaults/1`. `fee` is now `Decimal.t() | nil` and its struct
  default is `nil`, no longer `Decimal.new(0)`: match on `nil` before doing
  arithmetic on it. A v0.x vault, which has no `config` query, returns the
  contract's error unchanged and still fails the list. The moduledoc has a
  version table.
- **Breaking:** `Rujira.Thorchain.Block.get/2` (and `Block.new/1`,
  `Block.fetch_uncached/2`, `Rujira.Thorchain.block/0,2`) can now return
  `{:error, reason}` for a failure while parsing a block's events. Only an
  `:invalid_*` reason - malformed data - still degrades the event to a generic
  `Rujira.Events.Event` with a warning. A node, transport or timeout failure,
  `{:height_unavailable, _}`, or any other reason is returned unchanged, and
  the block is not cached, so the next call retries. With several failures the
  first in `{tx_idx, event_idx}` order is returned. Treat an `{:error, _}` as a
  gap to retry or backfill. Pre-block, begin-block, tx and end-block events
  are covered, and so are transaction messages (#27, #38, #39).
- **Breaking:** a transaction message whose parse fails for a reason other
  than its data - a failed `x/` denom-metadata read for one of its coins, say -
  now fails the block the same way, instead of degrading to the generic
  `Rujira.Thorchain.Block.Messages.Message`. A malformed message still
  degrades, with its `unparsed message` warning. Within one transaction its
  messages come before its events in block order, so a message failure is
  reported ahead of an event failure in the same transaction. Direct callers
  of `Rujira.Thorchain.Block.Messages.parse/4` now get `{:ok, message}` or
  `{:error, reason}` instead of a bare message, and of
  `Rujira.Thorchain.Block.Tx.new/3` `{:ok, tx}` or `{:error, reason}` instead
  of a bare `Tx` (#39).
- `Rujira.Coin.parse/1` returns a failed denom-metadata read unchanged rather
  than as `{:error, :invalid_coin_format}`, which hid an `x/` denom's node
  failure as malformed data (#38).
- Ghost credit accounts: every account response shape mainnet has served is
  covered by a fixture (A1, debt `shares` as `Uint128`, credit v1.0.0 to
  `c1e1d62`; A2, `shares` as `Decimal`, from `3ee2d68`), and `Account`,
  `LiquidationPreferences`, `Order`, `LiquidateMsg`, `Repay` and `Execute`
  document their shapes in a version table. No drift was found in the
  liquidation preferences, their `LiquidateMsg` variants or `Order`, so no
  parsing changed (#43).
- **Breaking.** `%Rujira.Fin.Pair{}.market_makers` is a list of
  `Rujira.Fin.Pair.MarketMaker` structs (`address`, `arb`), not of addresses.
  On 0.7.3 an upgraded pair's `{addr, arb}` entries were passed through as
  raw maps, so code treating them as addresses silently found nothing (0 TVL).
  Plain-address entries and objects without `arb` read as `arb: false`. A
  pair whose config has no market-maker key (S1) now reads
  `market_makers: nil`, not `[]`; a `null` singular `market_maker` (S0) is
  still `[]`. An entry of unknown shape is `{:error, :invalid_attrs}` (#30).
  Migration: replace `pair.market_makers` with
  `Enum.map(pair.market_makers, & &1.address)` (guard for `nil` when reading
  old pairs).
- Ghost vault-side responses parse every shape they have had on mainnet
  (#42). `Ghost.Vault.Borrower` reads the v0.0.1 shape (no `available`, no
  `denom`) and the v0.1.x shape (no `denom`), with the absent fields `nil`, so
  `vault_borrower/3`, `vault_borrowers/2` and a delegate's borrower no longer
  fail on pre-v1.0.0 vaults. **Breaking:** `Borrower.available` is now
  `Amount.t() | nil` and defaults to `nil`. `Ghost.Vault.Status` gains
  `interest`, set from the v0.x status (which carried the interest curve
  before it moved to `config`) and `nil` from v1.0.0. `delegate` and the
  credit contract's `borrows` had no key changes. Each struct's moduledoc has
  a version table.

### Fixed

- **Breaking:** `Rujira.Ghost.Credit.new/1` parses the pre-v1.0.2 credit
  config (C1, v1.0.0 to v1.0.1), which has no `full_liquidation_threshold`,
  so `Rujira.Ghost.get_credit/2` and `list_credits/1` work at heights before
  about 26.05M. `full_liquidation_threshold` is now
  `non_neg_integer() | nil`, `nil` for C1 (and the struct default). The
  `Credit` moduledoc has a version table (#40).

## 0.7.3

### Changed

- Dependency floors raised past their security advisories: `decimal` to
  `~> 3.1 and >= 3.1.2` (EEF-CVE-2026-97853), `protobuf` to `~> 0.17.1`
  (EEF-CVE-2026-104635) and `grpc` to `~> 1.0` (EEF-CVE-2026-48853). Drops
  `decimal` 2.x, `protobuf` below 0.17.1 and `grpc` 0.x (#10).
- The Elixir requirement is now `~> 1.19` (was `~> 1.18`). CI tests both ends
  of the supported range: Elixir 1.19 on OTP 28 and Elixir 1.20 on OTP 29
  (#5).
- Public specs that took or returned a generated protobuf struct now name it
  through a documented local type (`Rujira.Events.block_event/0`,
  `Rujira.Contracts.contract_info/0` and `code_info/0`,
  `Rujira.Deployments.contract_info/0`, and `raw/0` on each
  `Rujira.Thorchain` resource), so HexDocs no longer renders them as dead
  links. The docs build with `--warnings-as-errors` (#6).

### Fixed

- `Rujira.ThorchainSwap.Strategy.new/1` parses every config shape the
  contract has served, not only the v1.2.0 one. Three mainnet strategies run
  pre-v0.0.6 code and were never migrated, so `list/1` (and
  `Rujira.ThorchainSwap.list_strategies/1`) returned
  `{:error, :invalid_attrs}` at every height. Adds `min_slip_bps`, set only on
  pre-v0.0.6 strategies. `spread_bps`, `min_borrow_amount`, `fee` and
  `fee_address` are now `nil` on a strategy whose contract version does not
  carry them, and default to `nil`; see the `Rujira.ThorchainSwap.Strategy`
  moduledoc for which version carries which (#24).
- The `Rujira.Enum.reduce_async_while_ok/4` docs no longer say a crashing
  item is returned as `{:error, reason}`. A crash takes the caller down
  through the task link, as it always has; only a caller trapping exits gets
  it back as an error (#13).

## 0.7.2

### Fixed

- `Rujira.Thorchain.Block.time` is always microsecond precision. The node
  renders RFC3339Nano and trims trailing zeros, so a header time such as
  `14:29:59.85054Z` parsed to a five-digit `DateTime` that
  `:utc_datetime_usec` columns reject.

## 0.7.1

### Added

- `Rujira.String.decode_base64/1`.
- `Rujira.Thorchain.Block` now carries the block's transactions: `txs` holds a
  `Rujira.Thorchain.Block.Tx` per transaction, with its `idx` (the `tx_idx` its
  events carry), `hash`, result `code`, `memo` and its messages decoded into
  typed structs - `MsgDeposit`, `Rujira.Thorchain.Block.Messages.Send` (both
  `/types.MsgSend` and `/cosmos.bank.v1beta1.MsgSend` render the same shape,
  so one struct covers either), the CosmWasm messages (`MsgExecuteContract`'s
  payload decoded to a map, `MsgStoreCode` without the wasm binary) and the
  three observation messages - each observed tx carrying its `status`,
  `out_hashes`, and any aggregator swap (`aggregator`, `aggregator_target`,
  `aggregator_target_limit`). Every other type is kept whole as a
  `Rujira.Thorchain.Block.Messages.Message` with its `@type` and the map the
  node sent - or, for a message that carried no map at all, the raw value
  under `"value"` - and so is a known type whose body does not parse, after a
  warning: a message the library cannot read never fails the block. Events are
  unchanged.
- `catchup_concurrency` cache config key (default `4`): how many block fetches
  `Rujira.Node.advance/1` keeps in flight while filling a gap. Anything that is
  not a positive integer reads as `1`.
- `Rujira.Enum.all_async_while_ok/3`: runs a fixed list of independent
  zero-arity reads concurrently through the same `:fan_out` policy as
  `reduce_async_while_ok/4`, returning their values positionally or the first
  error in the funs' own argument order.
- `Rujira.Thorchain.Block.observed_txs/1`, delegated as
  `Rujira.Thorchain.block_observed_txs/1`: every layer-1 observation the block
  made, in block order, each carrying its direction and the `tx_idx` it was
  made in. Only successful transactions are read - a transaction whose `code`
  is not `0` had no effect.

### Changed

- `Rujira.Node.advance/1` now fetches ahead while it fills a gap: up to
  `catchup_concurrency` block fetches are kept in flight for the coming
  heights, and the window slides on by one every time a block is applied.
  Blocks are still applied strictly in order, one at a time - `head + 1`
  before `head + 2`, whichever fetch finished first - and the head, the
  markers and the sweeps move exactly as before. A single-height advance, the
  usual indexer call, starts nothing ahead of itself and fetches its block
  where it applies it. A pushed block is still never fetched, and now also
  wins over a fetch of its height already in flight; a failed fetch is counted
  against its own height only when that height is the one being applied, and a
  fetch that crashes is one of those failures rather than an exit into the
  caller. A window entry is given up as soon as the head passes its height,
  this fill's doing or another writer's. Every way out of the fill - the target
  reached, an error, a reset, an exception - gives up the rest of the window,
  leaving no task running and no reply or `:DOWN` in the caller's mailbox.
  Filling a 50-block gap against a node answering in 20ms drops from a
  median 1049ms to 272ms at the default concurrency of 4, and 146ms at 8.
- `Rujira.Thorchain.Block.new/1` now builds a block concurrently: each
  transaction - its messages and its own events together - is one unit of work,
  as is each of the three block-level event stages, and the units run over
  `Task.async_stream/3` in one chunk per scheduler. The result is unchanged -
  transactions stay in block order and events still sort by
  `{tx_idx, event_idx}` - and so is the behaviour on failure: an unparsable
  event or message still degrades to a generic one with a warning, and an
  exception, throw or exit is re-raised in the caller with its original kind,
  reason and stacktrace. What this buys is the denom-metadata
  reads a message naming an `x/` asset makes: on a cold cache a block of 60
  such transactions parses ~7x faster. A block of at most four units is parsed
  inline, where the fan-out has nothing to overlap.
- `Fin.Range.list/4`, `ThorchainSwap.Strategy.load/2`,
  `Revenue.Converter.load/2`, `Staking.Pool.Account.from_id/2`,
  `Fin.Simulation.simulate/3` (the address arm) and `Contracts.by_codes/2` now
  run their independent reads concurrently, through
  `Rujira.Enum.all_async_while_ok/3` or `reduce_async_while_ok/4`, instead of
  one after another. Results and error precedence are unchanged.

### Fixed

- `Rujira.Coin.new/1` now accepts asset-id and bank-denom maps with either
  atom or string keys and an integer or numeric-string amount, resolving the
  asset and normalizing the amount through one path instead of raising on an
  empty-string amount; a negative amount or non-numeric string returns
  `{:error, :invalid_amount}`, while empty, nil, or non-integer amounts (including floats)
  or missing asset/denom keys return `{:error, :invalid_attrs}`.
- `THOR.RUJI` now carries the chain's own denom metadata: `Assets.from_denom/2`
  reads `x/ruji`'s metadata the same way every other token-factory denom does,
  and `Assets.load_metadata/2` and `Assets.from_id/2` do the same for a
  `THOR.RUJI` asset, so the id round-trips through `from_id/2` to the same
  asset `from_denom/2` builds. Naming (`id`, `chain`, `symbol`, `ticker`) is
  still fixed and never taken from the metadata.

## 0.7.0

### Added

- `Rujira.Math.add/2`, `sub/2`, `mul/2`, `div/2` and `sum/1`: the general
  arithmetic entry points behind `mul_floor`/`mul_ceil`/`div_floor` - two
  integers give an integer, any `Decimal` or float operand gives a `Decimal`,
  and `div/2` raises on a zero divisor.
- `Rujira.Deployments.from_id/1,2`, resolving a `Rujira.Deployments.Target` by
  its `id` (its contract `address`) - round-trips with `from_address/1,2`.
- Cache control: `Rujira.Node.advance/1`, `Rujira.Cache.head/0`,
  `invalidate_all/0` and `pin/1`.
- Ghost credit, exposing the rujira-ghost-credit contract (v1.0.4) as typed
  chain data, delegated from the existing `Rujira.Ghost` facade:
  - `Rujira.Ghost.Credit` — the contract's config (`get_credit`/`list_credits`/
    `credit_from_id`/`load_credit`), whose `borrows` loads the vault borrower
    positions the contract itself holds, as `Rujira.Ghost.Vault.Borrower`
    structs, through the cached `query_borrows`.
  - `Rujira.Ghost.Credit.Account` — a credit account with its
    `Rujira.Ghost.Credit.Collateral`, `Rujira.Ghost.Credit.Debt` (a
    `Rujira.Ghost.Vault.Delegate` and its value) and
    `Rujira.Ghost.Credit.LiquidationPreferences`, keyed
    `"<credit>/<account>"` (`credit_account`/`credit_accounts`/
    `credit_accounts_by_owner`/`credit_account_from_id`/
    `credit_account_predict`). `ltv` and every value are the contract's own
    response fields; nothing is re-derived and no total is added.
  - `Rujira.Ghost.Credit.Events` — one struct per emitted event, routed from
    `Rujira.Events.parse/1` under `wasm-rujira-ghost-credit/*`. The `funds`
    attribute of the `account.msg/execute`, `account.msg/send` and
    `liquidate.msg/execute` events has no field: it is a `NativeBalance`
    rendered with no delimiter between coins, so it cannot be split back
    apart.
  - `Rujira.Deployments` now resolves `"rujira-ghost-credit"` contracts to
    `Rujira.Ghost.Credit` by default.
- `Rujira.Revenue` protocol facade, exposing the rujira-revenue contract
  (v1.1.0 and v2.x) as typed chain data: `Rujira.Revenue.Converter` (`get`/
  `list`/`load`/`from_id`, plus cached `query_actions`/`query_status`).
  `Rujira.Deployments` now resolves `"rujira-revenue"` contracts to
  `Rujira.Revenue.Converter` by default.
- Cache telemetry: four `:telemetry` events, listed together by
  `Rujira.Cache.Telemetry.events/0` and documented in `Rujira.Cache` and
  [Caching](guides/caching.md).
  - `[:rujira, :cache, :fetch]` - one per read: `duration`, and the `store`
    (`:frontier`/`:exact`/`:identity`), the `result`
    (`:hit`/`:miss`/`:bypass`/`:error`) and the `module`/`function` of the
    query key. The key's arguments are deliberately left out of the metadata.
  - `[:rujira, :cache, :advance]` - one per fill: the head `from` and `to`,
    the `blocks` applied, and the `duration`.
  - `[:rujira, :cache, :reset]` - one per invalidation of everything, with a
    `reason` of `:catchup`, `:stuck_block`, `:upgrade` or `:invalidate_all`
    and the heights either side. Each also logs a `Logger.warning`.
  - `[:rujira, :cache, :sweep]` - one per `Rujira.Cache.Store.sweep/2` run:
    rows evicted by cause (`invalid`, `frontier_cap`, `marker_pin`,
    `markers_dropped`, `exact_heights_pruned`), each store's resulting size
    (`frontier_rows`, `exact_rows`, `identity_rows`, `markers_rows`), and the
    `duration`, with the `head` and `gen` it ran at.
  - Emission is wrapped, so a handler that raises cannot turn a read into an
    error. Adds `{:telemetry, "~> 1.0"}`, already an indirect dependency
    through `grpc`.
- `Rujira.Cache.Testing`, for a consumer's own test suite: `set_head/1` puts a
  head in place with no node fetch, and `reset!/0` empties every store and
  leaves no head, for a test asserting `{:error, :no_head}`.

### Changed (breaking)

- **Caching.** Every read across the library now goes through `Rujira.Cache`
  instead of memoizing or reading the node raw. The consumer implements
  `Rujira.Node` and calls `Rujira.Node.advance/1` on every new height; a
  heightless read is served at the head that call moves, and before the first
  `advance/1` it is `{:error, :no_head}`. A block invalidates exactly the
  cached rows its events touched; `Rujira.Cache.invalidate_all/0` is the only
  fallback for what `advance/1` cannot see. See
  [Caching](guides/caching.md) for the full model. Landed as four groups:
  - **Group A** - `Rujira.Contracts`, `Rujira.Deployments`,
    `Rujira.Assets.Metadata` and `Rujira.Thorchain.Block`:
    - `Rujira.Contracts.code/1,2` is removed - it was `code_info/1,2` under
      another name.
    - `Rujira.Deployments.invalidate/0` is removed. `get_target`,
      `from_address`, `from_id`, `list_all_targets` and `list_targets` derive
      from the one cached `contract_infos/0,1` read, so there is nothing of
      their own to invalidate.
    - `Rujira.Contracts.code_info/1,2` is `{:error, :not_found}` for a code id
      the node holds no code under, cached as the fact it is, rather than the
      node's gRPC error.
    - `Rujira.Assets.Metadata.load_metadata/2` is `{:error, :not_found}` where
      it returned the node's "no metadata for denom" error, and caches that
      fact - against the new `{:denom_metadata, denom}` source rather than
      forever, so the first `advance/1` applying a `create_denom` for that
      denom refetches it. Metadata the node holds is still identity: no
      message can rewrite it. With no head, the not-found is not cached and
      the lookup still answers. `Rujira.Assets.from_denom/2` and `from_id/2`
      are unchanged: a denom the node holds no metadata for is still named
      here.
    - `Rujira.Thorchain.Block.get/2` no longer expires a cached block on the
      `block_cache_ttl` window; a block is held at its own height, and how
      many are held is the cache's `retention`.
    - `Rujira.Node.at_height` is removed - there is no more uncached height
      path to dispatch to; every read, at any height, goes through
      `Rujira.Cache`.
    - `Rujira.cache_ttl` and `Rujira.block_cache_ttl`, and their
      `cache_ttl`/`block_cache_ttl` app-env keys, are removed along with the
      `Memoize` dependency - nothing expires on a TTL any more.
  - **Group B** - `Rujira.Fin` and `Rujira.Prices.Default`:
    - `Rujira.Fin.Pair.list/0,1` is cached against the code registry and every
      pair it resolved. `denom_for_ticker`, `find_stable`, `find_default`,
      `find_by_denoms` and `from_id` derive from that one list in memory and
      are no longer cached on their own.
    - `Rujira.Fin.Book.query/1,2`, `Rujira.Fin.Order.query/4,5` for an
      oracle-priced order, `Rujira.Fin.Order.query_orders/2,3`,
      `Rujira.Fin.Simulation.query/3,4`, `Rujira.Fin.MarketMaker.Quote.query/5`
      and both `Rujira.Prices.Default` legs are read per block: they move with
      the oracle and the market makers, which announce themselves with no
      event, so each is valid at the height it was read at and no other.
    - `Rujira.Fin.Order.query/4,5` for a fixed price, and every
      `Rujira.Fin.Range` query, are cached against the pair contract alone, so
      a block that does not touch it carries them over.
    - `Rujira.Fin.Simulation.query/3,4` keys on the offer asset's native
      denom and `Rujira.Fin.MarketMaker.Quote.query/5` on the offer and ask
      denoms plus `min_price`'s wire form, rather than on the structs they
      arrive in.
    - `Rujira.Prices.Default.oracle_price/1,2` and `fin_price/1,2` no longer
      expire on the `cache_ttl`; a price is held at its own height.
    - `Rujira.Fin.denom_for_ticker/1,2` and `get_pair_from_denoms/2,3` keep
      both arities, now as one function with a default `opts`.
  - **Group C** - `Rujira.Ghost.Vault.Status`, `.Borrower`, `.Delegate`,
    `Rujira.Ghost.Credit` (`query_borrows`), `Rujira.Ghost.Credit.Account`
    (`query_account`, `query_accounts_by_owner`, `query_all_accounts`),
    `Rujira.Staking.Pool.Status`, `Rujira.Staking.Pool.Account`,
    `Rujira.Brune.State`, `Rujira.Revenue.Converter` (`query_actions`,
    `query_status`) and `Rujira.ThorchainSwap.Strategy` (`query_markets`,
    `query_vaults`):
    - `Rujira.Ghost.Credit.Account.predict/4` and
      `Rujira.Brune.LoggedEvent.list/4` are now cached, against
      `{:contract, address}`.
    - `Rujira.Revenue.Converter.query_actions/1,2` and `query_status/1,2`,
      and `Rujira.ThorchainSwap.Strategy.query_markets/1,2` and
      `query_vaults/1,2`, are `{:error, :invalid_response}` for a reply
      missing its expected key, rather than caching the raw, malformed map as
      a success.
  - **Group D** - `Rujira.Thorchain.Network`, `Mimir`, `Pool`,
    `InboundAddress`, `OutboundFee` and `LiquidityProvider`, and
    `Rujira.Bank.Balance`, `Supply` and `Holder`:
    - `Bank.Balance.get/3, list/2, list_spendable/2` and `Bank.Supply.get/2`
      are newly cached (previously uncached node reads);
      `Bank.Holder.holders/1,2` drops its 1-hour TTL.
    - `Bank.Supply.list/1` (every denom's supply) has no single invalidation
      tag, so it is cached against `:per_block` rather than carried over.
  - **Not-found and heights, across the groups:**
    - `Rujira.Fin.Order.query/4,5`, `Rujira.Fin.Range.query/2,3` and
      `query_dynamic/2,3`, and `Rujira.Ghost.Credit.Account`'s account reads
      cache a domain not-found as the fact it is, under the read's own
      sources, and still return `{:error, :not_found}`. `Rujira.Prices.Default`
      does the same for `{:error, :no_price}`, per height.
    - `Rujira.Staking.Pool.Account.load/3` answers an owner the contract holds
      no record for with an empty account (`bonded` and `pending_revenue`
      zero) instead of `{:error, :not_found}`. The staking contract never
      removes an account, so a missing row means a fully unbonded one.
    - Every public opts-taking entry point resolves its height once with
      `Rujira.Cache.pin/1`, so a `list` fan-out reads every item at one
      height even if the head moves under it.
    - `Rujira.Brune.LoggedEvent.list/1-4` returns
      `{:error, :invalid_response}` for a reply missing `events`, rather than
      the raw reply.
- A token-factory (`x/…`) denom takes its symbol, ticker and decimals from the
  denom metadata THORChain holds for it, and the `Asset` carries that metadata.
  A denom the node holds no metadata for is still named here: `x/brune` is
  `bRUNE` and `x/staking-<bond denom>` is `s` + the bond's ticker; anything else
  is the denom with `x/` stripped, as the chain spells it, rather than upcased.
  Any other node error is returned unchanged from `Rujira.Assets.from_denom/2`
  rather than falling back to a derived name. Tickers consumers see change with
  it, among them:
  - `x/staking-x/brune` — `sbRUNE` -> `ybRUNE`
  - `x/staking-x/ruji` — `sRUJI` (unchanged), `x/staking-tcy` — `sTCY`
    (unchanged)
  - ghost-vault receipts — `GHOST-VAULT/BTC-BTC` -> `LEND-BTC.BTC`
  - BOW LP shares — `BOW-XYK-…` -> `LP-BTC.BTC/ETH.USDC-XYK`
  - a generic denom — `x/foo` -> `foo`, not `FOO`
- `Rujira.Assets.from_id/2` takes `Rujira.Node.opts()` and resolves an `x/…` id
  exactly as `from_denom/2` does, so one id always yields one asset — which
  means it reads the node for those ids, and can return a node error.
  `Rujira.Assets.from_string/1` stays pure and names an `x/…` id after the id.
- `Rujira.Assets.Metadata.decimals` is the chain's own: the exponent of the
  display unit in `denom_units`, or the largest exponent declared, and `nil`
  when the metadata declares no unit (it was `0`, always overwritten by the
  per-chain default). `Rujira.Assets.decimals/1` uses an asset's metadata
  decimals when it carries them, so `x/…/hans` is 6, not 8, and
  `Rujira.Assets.load_metadata/2` returns the chain's decimals for an `x/`
  denom rather than the per-chain default.
- Token identity fields that held a raw denom string now hold an
  `Rujira.Assets.Asset.t()`, resolved with `Rujira.Assets.from_denom/1` (an
  unrecognised denom is now `{:error, :invalid_denom}` from construction,
  not a raw string field) — migration:
  - `Rujira.Ghost.Vault.denom` -> `Rujira.Ghost.Vault.asset`
  - `Rujira.Ghost.Vault.receipt_denom` -> `Rujira.Ghost.Vault.receipt_asset`
  - `Rujira.Ghost.Vault.Borrower.denom` -> `Rujira.Ghost.Vault.Borrower.asset`
  - `Rujira.Fin.Events.TradeRange.Dynamic.denom` ->
    `Rujira.Fin.Events.TradeRange.Dynamic.asset` (`nil` when the contract
    emits no denom for the fill)
  - `Rujira.Fin.Pair.token_base` -> `Rujira.Fin.Pair.asset_base`
  - `Rujira.Fin.Pair.token_quote` -> `Rujira.Fin.Pair.asset_quote`
- `Rujira.Contracts.paginate/4` returns `{:error, :invalid_response}` when a
  page reply lacks the list key or holds a non-list there (previously an
  empty page, or a raise); affects the paged lists of `Rujira.Fin.Order`,
  `Rujira.Fin.Range`, `Rujira.Ghost.Vault.Borrower` and
  `Rujira.Ghost.Credit.Account`.
- `Rujira.Contracts.query_state_smart/3` success is typed as any decoded JSON
  value (`term()`), not `map() | nil`.

### Changed

- `Rujira.Node.advance/1`'s `:ok` now means **applied**, not scheduled. A
  caller that loses the race for the lock waits for the caller that won it and
  returns only once the head has reached its own height, so a consumer may read
  heightless straight after `advance/1` and be served the block it just pushed.
  It monitors the holder, so a crash is taken over at once, and otherwise
  re-reads the head on a short bounded backoff; the holder's own path is
  unchanged and publishes nothing. `{:error, :timeout}` is new: `lock_timeout`
  passing while another caller held the lock and the head never reached the
  height. The advance itself is not abandoned - the target keeps the height,
  and whoever holds the lock is still filling towards it.

### Fixed

- `tor` resolves to `THOR.TOR` (it was read as a token with no chain), and
  `Rujira.Assets.to_native/1` of it is `tor` rather than `thor.tor`.
- `Rujira.Fin.pair_from_id/2` resolves an asset-form id whose ticker the token
  spells in mixed case (`THOR.bRUNE/THOR.RUNE`, `sRUJI`, `yRUNE`): the ticker is
  compared case-insensitively, the chain still exactly. Those pairs were
  `{:error, :not_found}`.
- `Rujira.Fin.list_pair_orders/2` and `Rujira.Fin.list_ranges/3` are now pure
  `defdelegate`s (to the new `Rujira.Fin.Order.list_pair/2` and
  `Rujira.Fin.Range.list_pair/3`), matching every other protocol facade -
  names, arities and results are unchanged.
- `Rujira.Fin.Pair.list/1` now resolves its pair configs concurrently, via
  `Rujira.Enum.reduce_async_while_ok/4`, matching every other protocol list.
- `Rujira.Fin.Range.list_all/3` now resolves the pairs it was given by name
  concurrently too, via `Rujira.Enum.reduce_async_while_ok/4` - the ranges of
  those pairs already were.
- `Rujira.Fin.Order` computes `filled_value` by dividing by the rate rather
  than multiplying by its reciprocal, so a value can differ by one in the last
  unit, in the more precise direction.

## 0.6.1

### Changed

- Fan-out policy: every concurrent list (`Rujira.Contracts.list/2`,
  `Rujira.Brune.Pool.list/1`, `Rujira.Fin.Order.list_all_pairs/2`,
  `Rujira.Fin.Range.list_all/3`, `Rujira.Ghost.Vault.list/1`,
  `Rujira.Staking.Pool.list/1`, `Rujira.ThorchainSwap.Strategy.list/1`) now
  shares one per-item timeout (default `15_000`ms) and one `max_concurrency`
  default (`System.schedulers_online/0`), owned by
  `Rujira.Enum.reduce_async_while_ok/4`. Configure it with `config
  :rujira_ex, fan_out: [...]` or per call with `fan_out:` in `opts`; the
  previous hard-coded 5 s/15 s/30 s per-call budgets are gone. A budget
  overrun is now `{:error, {:timeout, module}}`, not `{:error, :timeout}` —
  migration: match the tuple. An unknown key or a non-positive-integer value
  in `:fan_out` (per call or in config) is `{:error, :invalid_fan_out}`.
  `:fan_out` never reaches the node implementation — gRPC stubs reject
  unknown options, and the gRPC call deadline stays the node implementation's
  own setting.

### Fixed

- **`Rujira.Prices.Default`**: the oracle's "Price not found" reply is now
  recognised on both serving paths — gRPC status 2 (Unknown) from the node's
  own gRPC server, and status 3 (InvalidArgument, `"...: invalid request"`)
  through the Cosmos SDK's ABCI query path — so a ticker with no oracle price
  reaches the FIN fallback again instead of surfacing the raw node error on
  the ABCI path.

## 0.6.0

Breaking release: rujira_ex now returns chain data as typed structs whose
fields are exactly what the chain returned for the entity asked for, computed
only from that same read. See "Typed chain access" in
[`guides/conventions.md`](guides/conventions.md).

### Breaking

- **`Rujira.Fin.Order`**: removed the `value_usd` field. Value a position with
  `Rujira.Prices.value_usd/4` over `remaining`/`filled` and the pair's
  tickers yourself.
- **`Rujira.Fin.Range`**: removed the `value_usd` field. Value a range's
  totals with `Rujira.Prices.value_usd/4` yourself.
- **`Rujira.Thorchain.LiquidityProvider`**: removed the `value_usd` field, and
  `new/2` (with `opts`) is now `new/1`. Value `asset_redeem_value` /
  `rune_redeem_value` with `Rujira.Prices.value_usd/4` yourself, at the height
  the position was read.
- **`Rujira.Fin.Order`**: removed the `filled_fee` field. Use
  `Rujira.Fin.order_filled_fee/2` (`Order.filled_fee/2`), a pure function over
  the order and its pair.
- **`Rujira.Fin.pair_tvl`/`get_pair_tvl`, `range_tvl`, `total_range_tvl`,
  `Fin.Pair.tvl/2`, `Fin.Range.tvl/2`, `Fin.Range.total_tvl/1`**: removed.
  Sum a pair's or the protocol's TVL yourself, from `Rujira.Fin.Range` value
  and market-maker state read through their own protocol modules.
- **`Rujira.Fin.book_price/2` (`Fin.Book.price/2`)**: removed. Read
  `book.center` off a loaded `Rujira.Fin.Book` (from `Fin.load_pair/3` or
  `Fin.book_from_id/2`) — its `change` field was always a hardcoded `0`, not a
  real value.
- **`Rujira.Fin.Book`**: `center` and `spread` default to `nil`, not
  `Decimal.new(0)` — a book with a level on only one side has no mid-price or
  spread, and that absence is now `nil` rather than a fake zero.
- **`Rujira.Fin.Book.load/3`**: a book read that fails now returns
  `{:error, reason}`. It previously logged the error and returned
  `{:ok, %{pair | book: %Book{id: pair.address}}}` (an empty placeholder book)
  for every non-height error.
- **`Rujira.Fin.load_pair/3`, `Rujira.Fin.list_orders/4`**: the `limit`
  default changed from `75`/`30` to `nil` (every level/order the contract
  returns). Pass an explicit limit to keep the old page size.
- **`Rujira.Fin.Order.new/3`**: is now `Order.new/2` — it no longer takes
  `opts`, and no longer requires the pair's `fee_maker`/`token_quote`/
  `token_base` (only `pair.address`). Get the filled fee from
  `Order.filled_fee/2` instead.
- **`Rujira.Fin.load_order/5` (`Order.load/5`), `Rujira.Fin.order_from_id/2`**:
  an order the pair does not hold is now `{:error, :not_found}`. Both
  previously returned `{:ok, placeholder}` (a zero-valued order at the
  requested key) for a `NotFound` contract error; `from_id/2` also no longer
  reads the pair's own config to build that order.
- **`Rujira.Fin.range_from_id/2` (`Range.from_id/2`), `Range.load/3`**: a
  range the contract does not hold is now `{:error, :not_found}` instead of a
  placeholder struct; `from_id/2` no longer reads the pair's own config.
- **`Rujira.Fin.Range.new/3`**: is now `Range.new/2` — no `opts`, and no
  longer resolves `token_quote`/`token_base` into assets to price the range.
- **`Rujira.Fin.list_pairs/1` (`Pair.list/1`)**: a pair that fails to read is
  no longer silently skipped from the list — the whole call returns
  `{:error, reason}`. A skipped pair previously made the list read as the set
  of pairs that exist, when one configured pair was actually unreadable.
- **`Rujira.Fin.get_pair/2` (`Pair.get/2`)**: a lookup error that is not a
  height error is now returned unchanged instead of being coerced to
  `{:error, :invalid_id}`.
- **`Rujira.Bank.holders/2`, `Rujira.Bank.holders/3` (`Bank.Holder.holders/2`,
  `holders/3`)**: the `limit` parameter is removed. `holders/1` (was `/2`)
  now memoizes every holder, in node order, not the top 100 by balance
  descending; `holders/2` (was `/3`) is its `opts` sibling. Sort and
  `Enum.take/2` yourself if you need the old top-N-by-balance shape.
- **`Rujira.Bank.Balance.get/3`, `Rujira.Bank.Supply.get/2`**: a bank list
  containing one denom `Rujira.Coin.new/1` cannot parse (e.g. via
  `Rujira.Bank.balances/2` or `supplies/1`) now fails the whole call with
  `{:error, :invalid_denom}` instead of logging and skipping that one coin.
- **`Rujira.Assets.Metadata.load_metadata/2`**: a failed node query now
  returns `{:error, reason}` unchanged instead of `{:ok, fallback}` (a
  placeholder metadata struct built from the denom string).
- **`Rujira.Contracts.version/1`, `version/2`**: a contract with no
  `contract_info` entry (missing contract or entry never written) is now
  `{:error, :not_found}` instead of `{:ok, nil}`.
- **`Rujira.Contracts.get/1`, `get/2`**: now return `{:error, :not_found}` for
  an address with no contract (raw `no such contract` gRPC error) and for a
  contract query that reports the queried item missing (raw `NotFound` error),
  instead of passing the raw gRPC error through. The following facades return
  `:not_found` for an unknown address: `Rujira.Fin.Pair.get/2` and
  `pair_from_id/2`, `Rujira.Ghost.Vault.get/2` and `from_id/2`,
  `Rujira.Staking.Pool.get/2` and `from_id/2`, `Rujira.Brune.Pool.get/2` and
  `from_id/2`, `Rujira.ThorchainSwap.Strategy.get/2` and `from_id/2`. Callers
  that matched `%GRPC.RPCError{}` or other raw error shapes now match
  `{:error, :not_found}` instead.
- **`Rujira.Deployments.get_target/1`**: changed from a bare `Target.t() | nil`
  return to `{:ok, Target.t()} | {:error, :not_found | term()}`, matching
  `get_target/2`.
- **`Rujira.Deployments.list_targets/1`**: changed from a bare `[Target.t()]`
  return to `{:ok, [Target.t()]} | {:error, term()}`, matching
  `list_targets/2`.
- **`Rujira.Ghost.Vault.Account`**: removed the `value` field. Use
  `Rujira.Ghost.vault_account_value/2` (`Account.value/2`), pure over the
  account and a vault whose `status` is loaded.
- **`Rujira.Ghost.Vault.Account.new/3`**: `shares` is no longer optional
  (`\\ 0`); pass it explicitly.
- **`Rujira.Ghost.Vault.Account.load/3`**: no longer loads the vault's
  `Status` as a side effect, and a balance-read error is now returned
  unchanged instead of falling back to `{:ok, new(vault, account)}` (a
  zero-share, zero-value account) for any non-height error.
- **`Rujira.Staking.Pool.Account`**: removed the `liquid_shares` and
  `liquid_size` fields. Read liquid receipt-token shares with
  `Rujira.Bank.balance(owner, pool.receipt_asset, opts)`, and their bonded
  size with `Rujira.Staking.account_liquid_size/2` (`Account.liquid_size/2`),
  pure over the shares and a pool whose `status` is loaded.
- **`Rujira.Staking.Pool.Account.new/4`**: the third positional argument is
  now the contract's raw `pending_revenue`, not `contract_pending_revenue`
  plus the revenue this account would receive on the next distribution; the
  fourth (`liquid_shares`) is removed. Get the projected share with
  `Rujira.Staking.account_revenue_share/2` (`Account.revenue_share/2`).
- **`Rujira.Staking.Pool.Account.load/3`**: no longer auto-loads the pool's
  `Status` when it is `:not_loaded`, and no longer returns a zero-valued
  placeholder account for an owner that has never bonded — that case is now
  `{:error, :not_found}`.
- **`Rujira.Staking.Pool`**: `fee` defaults to `nil`, not `Decimal.new(0)` — an
  unset pool fee is now an absence, not a fake zero rate.
- **`Rujira.Prices`** (`get/2`, `value_usd/3`, `value_usd/4`) and the
  `Rujira.Prices` behaviour's `value_usd` callbacks: `value_usd` now returns
  `{:ok, integer()} | {:error, term()}` instead of a bare `integer()`. A
  custom `Rujira.Prices` implementation must update its `value_usd`
  callback(s) to match; every caller must unwrap `{:ok, usd}` instead of using
  the return value directly.
- **`Rujira.Prices.Default.get/2`**: an oracle error other than "no price for
  this symbol" (a transport failure, an unservable height, a decode error) no
  longer falls back to the FIN mid-price — it is now returned unchanged. Only
  `{:error, :no_price}` from the oracle falls through to FIN.
- **`Rujira.Brune.LoggedEvent`**: `id` is now `"<contract address>/<seq>"`
  (`String.t()`), not the bare integer log sequence. The sequence number
  alone is now the separate `seq` field.
- **`Rujira.Brune.Node`**: `status: :unknown` is removed. An unrecognised node
  status string is now `{:error, :invalid_status}` from `Node.new/1` instead
  of a node with `status: :unknown`; `status` on the struct is `nil` only
  while absent, never a placeholder value.

### Added

- `Rujira.Contracts.not_found?/1` — true when a wasm query error means the
  queried item does not exist (a contract's own `NotFound`, or
  `cosmwasm_std::StdError::NotFound`), false for every other error.
- `Rujira.Fin.order_filled_fee/2` (`Order.filled_fee/2`) — the maker fee on an
  order's filled amount, pure over the order and its pair.
- `Rujira.Staking.account_revenue_share/2` (`Account.revenue_share/2`) — the
  revenue the pool's undistributed revenue will assign to an account on the
  next distribution, pure over the account and a pool whose `status` is
  loaded; `{:error, :not_loaded}` otherwise.
- `Rujira.Staking.account_liquid_size/2` (`Account.liquid_size/2`) — the
  bonded size a parcel of liquid receipt-token shares redeems for, pure over
  a pool whose `status` is loaded; `{:error, :not_loaded}` otherwise.
- `Rujira.Ghost.vault_account_value/2` (`Account.value/2`) — what an
  account's shares redeem for, pure over the account and a vault whose
  `status` is loaded; `{:error, :not_loaded}` otherwise.
- `Rujira.Ghost.Vault.from_id/2` — a vault's id is its address, so this is
  `Vault.get/2`; `Rujira.Ghost.vault_from_id/2` now delegates to it.
- `Rujira.Brune.pool_from_id/2` (`Pool.from_id/2`).
- `Rujira.ThorchainSwap.strategy_from_id/2` (`Strategy.from_id/2`).
- `Rujira.Thorchain.inbound_address_from_id/2` (`InboundAddress.from_id/2`).
- `Rujira.Thorchain.outbound_fee_from_id/2` (`OutboundFee.from_id/2`).

### Fixed

- **`Rujira.Staking.Pool.Account.load/3`**: an owner that has never bonded is
  now matched with `Rujira.Contracts.not_found?/1` instead of a hardcoded
  `"NotFound: query wasm contract failed"` string, which missed the node's
  actual `StdError::NotFound` rendering for this query
  (`"type: ...AccountPoolAccount; key: [..] not found"`).
- **`Rujira.Fin.Pair.tvl/2`**: removed together with the TVL functions — its
  market-maker fallback silently priced a market maker at `0` whenever the
  module it resolved to did not export a `pool_from_id/2` opts arity, masking
  a real integration gap as a zero contribution to TVL.
