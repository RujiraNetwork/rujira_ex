# Coding Conventions

## Typed chain access

Released in 0.6.0 as a breaking release-wide principle:

A struct's fields are exactly the chain data for the entity the caller asked
for — decoded, cast, normalised from that one read — or computed only from
that same read. Nothing is enriched from a second source. A second read's
math (a fee share, a redeemable value, a filled fee) is never a struct field;
it is an explicit pure function taking the structs the caller already holds
(e.g. `Order.filled_fee/2`, `Staking.Pool.Account.revenue_share/2`,
`Staking.Pool.Account.liquid_size/2`, `Ghost.Vault.Account.value/2`).

Pricing a position is one instance of this: nothing computes a `value_usd`
field internally — a caller who wants a USD value calls `Rujira.Prices`
itself, passing the amounts and ticker off the struct it already holds.

No silent defaults. An error is returned unchanged as `{:error, reason}` —
never replaced by `0`, `[]`, `nil`, a placeholder struct, or a default value,
and never re-labelled into a different error. A contract's "not found" is
`{:error, :not_found}` — check with `Rujira.Contracts.not_found?/1` rather
than matching the raw node error. Paging that terminates on an empty page is
not a silent default and stays as-is.

An absent chain value (a field the chain never set) is `nil`, not a
placeholder.

One entity family per read: a query returns data for the one entity kind the
caller asked about, not a composite of that entity plus another that happens
to be reachable from it.

## Entity ids

Every entity struct exposes an `id` field and a public `from_id(id, opts \\
[])` that resolves it at any `height:` and round-trips:
`from_id(x.id)` returns `x` (up to the read being live vs. historical).

- A well-formed id that names no entity on chain is `{:error, :not_found}`.
- A malformed id is `{:error, :invalid_id}`.

Exceptions:

- `Rujira.Brune.LoggedEvent` has no `from_id/2` — the contract's
  `events { start_after, limit }` only walks the log **descending from its
  current tip**, so no query can jump straight to an arbitrary older `seq`.
  Only `list/4`, paging back from the tip, can locate one.
- Embedded value structs with no on-chain address of their own, such as
  `Rujira.Thorchain.Oracle`, `Rujira.Fin.Pair.MarketMaker`,
  `Rujira.Fin.Pair.ArbMarketMaker` and `Rujira.Fin.Pair.Commit`, have no `id`
  or `from_id/2`.
- `Rujira.Assets.Asset` is resolved by `Rujira.Assets.from_id/1`, not a
  `from_id/2` on the struct itself — asset ids are not read at a height.

## Aliases

Always use explicit, fully qualified aliases. Never use the `{}` grouping syntax. Alphabetical order within each group.

```elixir
# good
alias Rujira.Fin.Events.Submit
alias Rujira.Fin.Events.Trade

# bad — grouped, unordered
alias Rujira.Fin.Events.{Trade, Submit}
```

## Return Values

**Fallible functions** (I/O, parsing, construction that can fail) must return `{:ok, term()} | {:error, term()}`.

**Infallible pure functions** (getters, math, formatting, predicates) return bare values.

Never return `nil` as a failure — use `{:error, :not_found}` or similar.

```elixir
# fallible — I/O or parsing
def from_denom(denom), do: {:ok, asset}
def from_denom(_), do: {:error, :invalid_denom}

# infallible pure — getter
def decimals(%Asset{chain: "ETH"}), do: 18
def label(%Asset{ticker: ticker}), do: ticker

# predicate
def eq_denom?(asset, denom), do: true
```

## Typespecs

Every public `def` must have `@spec`. Use defined types (`Asset.t()`, `Amount.t()`) not raw structs.

```elixir
# good
@spec from_denom(String.t()) :: {:ok, Asset.t()} | {:error, term()}

# bad — missing spec, raw struct
def from_denom(d), do: {:ok, %Asset{...}}
```

## Naming

| Pattern | Use | Returns |
|---------|-----|---------|
| `new/N` | Struct constructor | Bare struct (infallible) or `{:ok, struct()} \| {:error, _}` |
| `from_X/N` | Parse/convert from X format | `{:ok, _} \| {:error, _}` |
| `to_X/N` | Convert to X format | `{:ok, _} \| {:error, _}` (fallible) or bare (infallible) |
| `bang!/N` | Raises on error, returns bare | Bare value |

## Map Access

Use `Map.get/2` instead of bracket syntax for string-keyed maps.

```elixir
# good
Map.get(attrs, "key")

# bad
attrs["key"]
```

## Pattern Matching

Always prefer pattern matching in function heads over `case`, `cond`, or `if` inside the body.

## Numeric Parsing

One function per type. Absent values (`nil` and `""`) in → `{:ok, nil}` out. Use `with` chains. Never use raw `Decimal.parse` or `Integer.parse` with `{val, ""}` pattern.

Chain queries and event attributes render an absent field as `""`, not as a missing
key, so `""` is an absent value rather than a parse failure.

| Domain | Function | nil / `""` → | valid → | invalid → |
|--------|----------|-------|---------|-----------|
| Financial amount | `Amount.new/1` | `{:ok, nil}` | `{:ok, integer}` | `{:error, :invalid_amount}` |
| Decimal/price | `Math.to_decimal/1` | `{:ok, nil}` | `{:ok, Decimal.t}` | `{:error, :invalid_decimal}` |
| Plain integer | `Math.to_integer/1` | `{:ok, nil}` | `{:ok, integer}` | `{:error, :invalid_integer}` |

For plain strings, `Rujira.String.nil_if_empty/1` applies the same rule.

## Math

All arithmetic on amounts, prices and rates goes through `Rujira.Math` rather
than raw operators or `Decimal` calls, so the behaviour per operand type is
defined in one place: `add/2`, `sub/2` and `mul/2` give an integer when both
operands are integers, and a `Decimal` when either operand is a `Decimal` or a
float. `div/2` always gives a `Decimal` and raises on a zero divisor - use
`safe_div/2` where a zero divisor is a legitimate input. `sum/1` reduces a
list with `add/2`, and an empty list is `0`. `mul_floor/2`, `mul_ceil/2` and
`div_floor/2` round the result to an integer. Never call `Decimal.add/sub/
mult/div/round/to_integer/from_float` directly outside `Rujira.Math` itself.

## Tokens

`Asset.t()` is the single token identity. Consumers pass a token in as an `Asset` and
get a quantity of one back as a `Coin` (asset + amount). Denom strings exist only at
the wire boundary — inside the cached query that talks to the node.

| Type | Use | Example |
|------|-----|---------|
| `Asset.t()` | Token identity — arguments, struct fields, cache keys | `Assets.from_denom("btc-btc")` |
| `Coin.t()` | Asset + amount — user-facing, cross-protocol | `Coin.new("rune", 1000)` |
| `Amount.t()` | Bare integer — only where the token is fixed by the enclosing struct, e.g. order amounts inside a pair | `total: 0`, `Amount.new("500")` |

All amounts are integers normalized to 8 decimal places (`1.0 = 100_000_000`). Use
`Amount.new/1` for construction.

Denom metadata (symbol, name, display) is the one exception to height reads: it is
token identity, not chain state, so it is always read at latest - see "Query options".

`Rujira.Assets` converts an `Asset` into whichever form a caller needs. A form that
does not exist for that asset is an error, never a silent substitution:

| Conversion | Returns | When the form does not exist |
|------------|---------|------------------------------|
| `to_native/1` | the bank denom (`rune`, `tcy`, `tor`, `x/ruji`, `btc-btc`) | `{:error, :no_native_denom}` — layer-1 on another chain, synth, trade |
| `to_secured/1` | the secured `Asset` (`BTC-BTC`) of a layer-1 asset; a secured asset unchanged | `{:error, :not_supported}` — THOR-chain assets, token-factory (`x/`) denoms, synth, trade |
| `to_layer1/1` | the layer-1 `Asset` (`BTC.BTC`) | `{:error, :not_supported}` — token-factory (`x/`) denoms |
| `pool_id/1` | the THORChain pool id string | propagates `to_layer1/1` |

The THOR layer-1 denoms are named, not derived: `rune` is `THOR.RUNE`, `tcy` is
`THOR.TCY`, `tor` is `THOR.TOR`, and `x/ruji` is `THOR.RUJI`. A synth (`btc/btc`) and a
trade asset (`btc~btc`) are built from their denom like any other asset, but they are
not bank denoms, so `to_native/1` on one is `{:error, :no_native_denom}` rather than the
secured denom of the same token.

A token-factory (`x/…`) denom is identity the chain holds, so resolving one reads the
denom metadata — always at latest and cached as an identity fact, ignoring `opts[:height]`:

| Order | Source | Symbol and ticker | Decimals |
|-------|--------|-------------------|----------|
| 1 | the denom metadata the node holds | the metadata `symbol` (`LEND-BTC.BTC`, `sRUJI`, `ybRUNE`) | the exponent of the display unit, or the largest exponent declared |
| 2 | the node holds none (`status: 5`, `client metadata for denom …`) | the denoms Rujira mints itself: `x/brune` → `bRUNE`, `x/staking-<bond>` → `s` + the bond denom's ticker | the chain default (8) |
| 3 | the node holds none, and no rule names it | the denom with `x/` stripped, as the chain spells it | the chain default (8) |

The asset carries whatever named it in `metadata`, and `decimals/1` prefers the
metadata's own decimals over the per-chain table. Any other node error is returned
unchanged — a denom is never named from a read that failed.

Naming an asset reads the node for `x/…` ids and for `THOR.RUJI` (which is `x/ruji`)
only; every other id and denom is pure. Both `from_id/2` and `from_denom/2` take
`metadata: false` to skip that read, so the call cannot fail for a reason other than
the id itself: `THOR.RUJI` / `x/ruji` is then the fixed asset with `metadata: nil`, and
any other `x/…` denom is named by rows 2 and 3 above, as if the node held no metadata
for it. That name can differ from the chain's symbol, so use the option where the id
is what matters - at boot, when parsing configuration, when decoding archived data.
`Coin.from_asset_string/1`, which the THORChain event parsers use for their `coin`
attributes, passes it, so parsing an event never reads the node for a coin.

`from_denom/2` is the inverse of `to_native/1` and takes bank denoms only. An asset id
such as `BTC.BTC` is not a denom — resolve those with `from_id/2`, which validates the
id and returns `{:error, :invalid_asset_id}` on a malformed one. An `x/…` id is a bank
denom, so `from_id/2` resolves it exactly as `from_denom/2` does, node read included,
and one id always yields one asset. `from_string/1` trusts its input and stays pure: it
names an `x/…` id after the id itself rather than after the chain's metadata, so use
`from_id/2` wherever the symbol matters. All of them are case-insensitive and normalise
chain and symbol to uppercase (`eth.eth` → `ETH.ETH`); `x/…` token-factory ids are
case-sensitive and kept as given.

## Struct Defaults

Every `defstruct` must declare explicit defaults — never use the bare `[:field]` syntax.

- Strings/references: `nil`
- Lists: `[]`
- Integers: `0`
- Decimals: `Decimal.new(0)`
- Loadable associations: `:not_loaded`
- Enums: the most common value (e.g. `side: :base`)

```elixir
# good
defstruct id: nil,
          items: [],
          total: 0,
          price: Decimal.new(0),
          book: :not_loaded

# bad — all nil, no type hints
defstruct [:id, :items, :total, :price, :book]
```

## Query Boundaries

Public query functions take and return **domain types**, never wire strings. If a
function hands back a typed value (an enum atom, a struct), callers must be able to
query with that same typed value.

- Wire serialization happens in exactly one place per query: the gRPC call inside
  the function passed to `Cache.fetch/4`. Keep `Atom.to_string/1`, struct→map
  encoders, etc. there.
- `Cache.fetch/4` cache keys are domain types (e.g. `Range.query(address, idx)` keys on
  the integer `idx`; `Order.query/4` keys on `:base | :quote` + `Price.order()`).
- Construction **canonicalizes** so equal values are equal terms — otherwise a typed
  cache key can miss (e.g. `1.5` vs `1.50`). `Price.parse/1` normalizes decimals for
  this reason.

Because keys are typed, invalidation needs no special API — see "Caching" for how
`sources` drives it automatically from chain events.

## Visibility

Every public function on a resource module must be delegated from the facade (`defdelegate` in `Rujira.Protocol`) or be a `new` constructor. Everything else must be `defp`.

## Error Atoms

Use consistent error atoms across the codebase:

| Atom | When |
|------|------|
| `:invalid_amount` | `Amount.new/1` fails |
| `:invalid_integer` | `Math.to_integer/1` fails |
| `:invalid_decimal` | `Math.to_decimal/1` fails |
| `:invalid_time` | An RFC3339 timestamp from the chain cannot be parsed |
| `:invalid_id` | ID format doesn't match expected pattern |
| `:invalid_denom` | Denom not recognized by `Assets.from_denom/1` |
| `:invalid_msg` | A base64 `msg` from the chain does not decode (e.g. `Rujira.Revenue.Converter`, `Rujira.Ghost.Credit`, `Rujira.Fin.Pair.Commit`) |
| `:invalid_checksum` | A base64 checksum from the chain does not decode (`Rujira.ThorchainArb.Guard`'s `prepared_fin_checksum`) |
| `:invalid_asset_id` | Asset id rejected by `Assets.from_id/1` |
| `:invalid_offer` | `Fin.Simulation.ask_asset/2`'s offer denom matches neither side of the pair |
| `:invalid_price` | `Fin.Price.parse/1`, `parse_order/1` or `from_query/1` given a shape it doesn't recognise |
| `:invalid_range` | `Fin.Events.TradeRange.parse/1` given a log entry it can't parse |
| `:invalid_ranges` | `Fin.Events.TradeRange.parse_list/1` given a range-list attribute it can't parse |
| `:invalid_arb_objective` | `Fin.Events.ArbLot.new/1` got an `arb_objective` other than `fin_surplus` or `total_rujira_surplus` |
| `:unexpected_result` | `Rujira.Enum.reduce_async_while_ok/4`'s fallback clause - a task result matched none of the expected shapes |
| `:no_native_denom` | `Assets.to_native/1` on an asset that is not held as a bank denom |
| `:invalid_coin_format` | `Coin.parse/1` cannot tokenize the input |
| `:invalid_event` | `Events.parse/1` given a non-event shape |
| `:invalid_attrs` | Sub-event `new/1`, or a resource `new/1`/`new/2`, got a map missing required keys |
| `{:invalid_attrs, path}` | A strict decode (`Ghost.Credit.Account.new/3` or `Ghost.Credit.new/2` with `strict: true`) found the value at `path` (`"debts.0.debt.current"`) missing or malformed |
| `:invalid_status` | `Brune.Node.new/1` got a node status string it doesn't recognise |
| `:invalid_response` | `Bank.Balance.get/3` or `Bank.Supply.get/2` got a node reply with no `balance`/`amount` — a malformed response, not a real chain value |
| `:not_found` | Resource lookup returns nothing — see "Entity ids" |
| `:not_loaded` | A calculation over a struct's `status: :not_loaded` association (e.g. `Staking.Pool.Account.revenue_share/2`, `Ghost.Vault.Account.value/2`) — load the association first |
| `:not_supported` | Operation valid in shape but disallowed (e.g. `Assets.to_secured/1` on a THOR-chain asset) |
| `:unknown_protocol` | `Deployments` saw an on-chain contract with no protocol mapping |
| `:no_price` | `Prices.get/1` could not resolve an oracle or FIN mid-price |
| `:invalid_height` | `Rujira.Node.query/3` given a `:height` opt - or `Rujira.Thorchain.block/2` a height - that isn't an integer in `1..9_223_372_036_854_775_807` |
| `:height_not_supported` | `Rujira.Node.query/3` given `:height` with an arity-2 `fun` (can't carry metadata); also `Prices.get/4`/`value_usd/4` given `:height` against an implementation with no opts arity |
| `{:height_mismatch, height, returned}` | The reply's `returned` height doesn't match the requested `height` - `Rujira.Node.query/3` reads it from the headers (`nil` when they were dropped), `Rujira.Thorchain.block/2` from the block header |
| `{:height_unavailable, height}` | A node error from `Rujira.Node.query/3` or `Rujira.Thorchain.block/2` means the requested `height` cannot be served (pruned, in the future, etc.) |
| `{:timeout, module}` | A `Rujira.Enum.reduce_async_while_ok/4` fan-out item outlives its resolved `:timeout` - `module` is the caller-supplied `label`, `:timeout` bare if none was given |
| `:not_configured` | `Rujira.Node.subscribe/2` with no `Rujira.Node.Subscription` running under that name (no `config :rujira_ex, websocket: ...`) |
| `:invalid_subscription` | `Rujira.Node.subscribe/2` or `unsubscribe/2` given an event other than `:new_block` |
| `{:invalid_url, url}` | `Rujira.Node.Subscription.Endpoint.new/1` (and so `Rujira.Node.Subscription.start_link/1`) given a URL that is not `ws://` or `wss://` with a host |
| `:mint_web_socket_not_loaded` | `Rujira.Node.Subscription.start_link/1` without the optional `:mint_web_socket` dependency |
| `:invalid_fan_out` | An `opts[:fan_out]` or configured `fan_out:` keyword has a key other than `:timeout`/`:max_concurrency`, or a non-positive-integer value |

## Query options

`Rujira.Node.query/3` forwards `opts` unchanged to the configured impl, except
for the reserved `:height` key, which it pops before calling the impl.

Without `:height`, behaviour is unchanged. With a valid `:height`, `fun` must
be arity 3: `query/3` merges in `metadata: %{"x-cosmos-block-height" =>
height}` (keeping existing metadata keys) and `return_headers: true`, then
verifies the impl's reply actually carries that height before returning it -
a reply without a matching height is never returned as data, only as
`{:error, {:height_mismatch, height, returned}}`.

Every public function that reaches the node takes `opts` as its trailing
argument and passes it down to every query it makes, so a caller can read a
whole composite at one height. Pure functions take no `opts`.

The one documented exception is denom metadata (`Rujira.Assets.Metadata`,
`Rujira.Assets.load_metadata/2`): it is token identity, not chain state, so it
is always read at latest and cached as an identity fact, and a `:height` in `opts` is accepted
(for arity parity) but ignored. An admin metadata change shows the current
symbol even in a historical read; every other field of that read still
reflects the requested height.

### Fan-out

Every concurrent list in this library goes through
`Rujira.Enum.reduce_async_while_ok/4`, which owns the whole policy - how long
one item may take and how many run at once - not the individual call site.
A call site passes its query `opts` straight through and names itself as the
`label`.

A function with a fixed, small number of independent reads - not a list -
uses `Rujira.Enum.all_async_while_ok/3` instead, built on the same helper: it
runs each of a list of zero-arity funs concurrently and returns their values
positionally, `{:ok, [r1, r2, ...]}`, or the first error in the funs' own
argument order (not the first to finish). Reach for it when a function would
otherwise chain two or more reads through `with` that do not actually depend
on each other's result - e.g. loading a resource's several independent
fields in one call.

The policy is read from the `:fan_out` keyword, by key, in this precedence:

1. `opts[:fan_out]` - the caller's query opts, per call.
2. `config :rujira_ex, fan_out: [...]` - the consumer's app env
   (`Rujira.fan_out/0`).
3. The defaults: `timeout: 15_000`, `max_concurrency:
   System.schedulers_online()`.

Precedence is per key, so a per-call `timeout:` leaves a configured
`max_concurrency:` in place. Both values must be positive integers, and no
other key is allowed in either source - anything else is
`{:error, :invalid_fan_out}`, returned before a single item runs.

`:timeout` is per item, not for the whole fan-out. An item that outlives it
is killed and the fan-out returns `{:error, {:timeout, label}}`. This is
unrelated to the gRPC deadline, which stays the node implementation's own
setting. `:fan_out` never reaches the node implementation: it governs this
library's own `Task.async_stream` runs, and gRPC stubs reject unknown
options, unlike `:height`, which `Rujira.Node.query/3` turns into an
`x-cosmos-block-height` header rather than stripping.

### Caching

Every cached read goes through `Rujira.Cache`, keyed by height — a value at
height `h` is cached under `h`, not thrown away because it isn't "now". There
is no `defmemo`/`use Memoize`, no `expires_in:`/TTL, and no uncached height
path: every read, at any height, goes through the cache.

```elixir
@spec list(Node.opts()) :: {:ok, [t()]} | {:error, term()}
def list(opts \\ []) do
  with {:ok, opts} <- Cache.pin(opts) do
    Cache.fetch({__MODULE__, :list, []}, [:contract_registry], opts, fn h ->
      Node.query(&Stub.x/3, request, height: h)
    end)
  end
end
```

- `Cache.pin/1` resolves `opts[:height]` once, at the public entry point —
  the caller's given height, or the head. It returns `{:ok, opts}` with
  `height:` put back in, or `{:error, :no_head | :invalid_height}`. A nested
  call receives the pinned `opts` and pins again, which is a no-op, so a
  whole composite read stays at one height even if the head moves underneath
  it.
- `Cache.fetch/4`'s query key is `{__MODULE__, :fun, [plain args]}` — never a
  struct, never the height, never `opts`. Normalize a struct argument first
  (`Assets.to_native/1` for an `Asset`, an address for `Contracts`, the wire
  form of a price).
- `fun` performs the node read at the height it is given and must not
  re-resolve the height itself.
- `fun` returns `{:ok, _}` or `{:error, _}`; only `{:ok, _}` is stored. A
  domain not-found that is a chain fact (see "Entity ids") is returned as
  `{:ok, :none}` (or an equivalent tagged value) inside `fun` and mapped back
  to `{:error, :not_found}` at the public boundary, so it is cached like any
  other value rather than refetched on every call.
- `sources` names what would change the answer — a fixed list, or a function
  of the result for a read whose sources are only known from what came back
  (e.g. `fn list -> [:contract_registry | Enum.map(list, &{:contract,
  &1.address})] end`). See `Rujira.Cache`'s moduledoc for the source list.
- A no-opts arity stays and delegates to the opts arity with `[]`, which
  reads at the head: `def list, do: list([])`.
- A derived lookup with no source of its own (an `Enum.find` over an
  already-cached list) stays a plain, uncached function.

Public behaviour is unchanged: names, arities and return shapes stay the
same. A moduledoc or `@doc` that used to mention memoization, a TTL, or
`Memoize.invalidate/3` now says "cached per `Rujira.Cache`; resolved at
`opts[:height]` or the head."

### Prices

Pricing a position is the caller's job, not the struct's — see "Typed chain
access". A caller that prices a position read at a height threads that same
`opts` into `Rujira.Prices`. `get/2` and `value_usd/4` are *optional*
callbacks, so an implementation predating them still satisfies the behaviour.
Asked for a `:height` such an implementation cannot serve, both return
`{:error, :height_not_supported}` — a price from the present is not a price at
that height, and returning one would misvalue the position silently.

### Coverage

`test/rujira/height_coverage_test.exs` holds one table per protocol facade
naming every public function that reaches the node, calls each with `height:`,
and asserts the first node call carries `x-cosmos-block-height`. A function
that never reaches the node is listed in its `@excluded` map with why. The two
lists together must name every public function of the facade, so a new one
fails the test until it is classified.

## Logger

Always use `Rujira.Logger` — never raw `Logger`. Pass `__MODULE__` as the first argument.

```elixir
Logger.error(__MODULE__, "load #{pair.address} #{inspect(err)}")
Logger.info(__MODULE__, "refreshed #{count} pairs")
```

## Section Comments

Organize resource modules with these section headers:

```elixir
# --- Struct ---
# --- Construction ---
# --- Queries ---
# --- Calculations ---     # if applicable
# --- Deployment protocol --- # if applicable
# --- Private ---
```

## Structure

- 1 module per file, 1 responsibility per module
- Structs with multiple sub-concerns get their own folder
- Event structs live in `events/` subfolder with `new/1` constructors

## Verification

All of these must pass before merge:

```bash
mix format --check-formatted
mix compile --warnings-as-errors
mix test
mix credo --strict
mix dialyzer
```

## Dialyzer

Typespecs must be accurate — dialyzer warnings are treated as errors. Common pitfalls:

- Struct fields that default to `nil` must include `| nil` in `@type` (e.g. `id: String.t() | nil`)
- Return types must match all code paths (e.g. if a function can return `info: nil`, the type must allow it)
- Use `@spec` on every public function — dialyzer infers, but explicit specs catch contract mismatches early
