# Architecture

## Overview

Rujira is a domain library for querying and parsing blockchain protocol data. It provides:

- **Protocol modules** — query APIs for each DeFi protocol (FIN, Ghost, etc.)
- **Event parsing** — transforms raw chain events into typed structs
- **Asset resolution** — maps chain denominations to canonical asset types
- **Contract queries** — CosmWasm smart contract interaction via gRPC

## Protocol Module Structure

Each protocol follows the same shape. Resource modules are **self-contained**: struct + construction + queries. The protocol module is a **pure `defdelegate` facade** with zero logic.

### Module responsibilities

| Module | Owns |
|--------|------|
| `Protocol.Resource` | Struct, `new`, `get`, `list`, `load`, all queries (including cross-resource), cached through `Rujira.Cache` |
| `Protocol` | Public API: **only `defdelegate`** — no function bodies, no logic |
| `Protocol.Events` | Event parsing pipeline |

A function belongs on the module that owns the **return type**. `list_all_orders/1` returns `[Order.t()]` → lives on `Order`, even if it calls `Pair.list()` internally.

### Resource module template

```elixir
defmodule Rujira.Protocol.Resource do
  @moduledoc "Resource for Protocol. Use `Rujira.Protocol` as the public API."

  alias Rujira.Cache

  # --- Struct ---
  defstruct id: nil,
            name: nil,
            items: [],
            value: 0,
            price: Decimal.new(0)
  @type t :: %__MODULE__{...}

  # --- Construction ---
  @spec new(map()) :: {:ok, t()} | {:error, term()}
  def new(...), do: ...

  # --- Queries ---
  @spec get(String.t(), Node.opts()) :: {:ok, t()} | {:error, term()}
  def get(address, opts \\ []) do
    with {:ok, opts} <- Cache.pin(opts), do: Contracts.get({__MODULE__, address}, opts)
  end

  @spec list(Node.opts()) :: {:ok, [t()]} | {:error, term()}
  def list(opts \\ []) do
    with {:ok, opts} <- Cache.pin(opts) do
      Cache.fetch({__MODULE__, :list, []}, [:contract_registry], opts, fn h ->
        query(h)
      end)
    end
  end

  # --- Private queries ---
  defp query(height), do: Contracts.query_state_smart(..., height: height)
end
```

### Facade module template

```elixir
defmodule Rujira.Protocol do
  @moduledoc "Public API for Protocol. Pure delegation — no function bodies."

  defdelegate get_resource(address), to: Resource, as: :get
  defdelegate list_resources(), to: Resource, as: :list
  defdelegate list_all_resources(address), to: Resource, as: :list_all
end
```

### Cache invalidation

There is no per-function cache to invalidate by hand. Every cached read goes
through `Rujira.Cache.fetch/4`, keyed by `{module, fun, args}` and by height,
with a declared `sources` list (a contract, a balance, a denom, the contract
registry, …). The consumer drives `Rujira.Node.advance/1` on every new
height; the library reads the block's events, works out which sources they
touched, and invalidates exactly those cached rows — see
[Caching](caching.md) for the full model.

A resource module never invalidates itself. It only:

- resolves its height once with `Rujira.Cache.pin/1`, at every public,
  `opts`-taking entry point;
- declares the right `sources` on every `Cache.fetch/4` call, so `advance/1`
  knows when a cached row is stale.

The facade uses `defdelegate` — it does not cache, and it does not
invalidate.

### File structure per protocol

```
lib/rujira/protocol/
├── resource.ex          # Struct + construction + queries
├── events.ex            # Event parser
└── events/
    ├── event.ex         # Envelope
    └── action.ex        # Sub-event: new(map()) → {:ok, t()}

lib/rujira/protocol.ex   # Public API: defdelegate only
```

## Data Construction

Struct modules are **pure data constructors**. Always pass maps or structs for pattern matching — never positional fields.

| Constructor | Input | Returns | Use |
|-------------|-------|---------|-----|
| `new/1` | `map()` (string keys) | `{:ok, t()} \| {:error, term()}` | Top-level struct from chain config |
| `new/2` | `(parent_struct, map())` | `{:ok, t()} \| {:error, term()}` | Child struct from parent context + chain query |
| `new/N` | explicit typed args | bare struct | Infallible placeholder |

### Rules

- `new/1` for top-level structs: receives a plain `map()` (string keys)
- `new/2` for child structs: receives parent struct + raw query map
- Required fields: pattern match in function head
- Optional fields: `Map.get/2`
- Use `Amount.new/1` for amounts, `Math.to_decimal/1` for prices, `Math.to_integer/1` for ints

### Contracts dispatch

`Rujira.Contracts.get/1` is the single entry point for live contracts:

```elixir
config |> Map.put("address", address) |> module.new()
```

If the contract does not exist on chain, the error tuple from `query_state_smart/2` is returned as-is. The on-chain contract registry lives in `Rujira.Deployments` (live `Thorchain.Types.Query.Stub.contract_infos/2` resolver) — protocol → module mapping is configured via `config :rujira_ex, :protocol_modules`.

## Event Pipeline

Data flows in one direction — each layer transforms forward, never backward.
For a worked example tracing a single `wasm-rujira-fin/trade` event through
every layer, see [`event_pipeline.md`](event_pipeline.md).

```
raw input → Events.cast/1 → Events.parse/1 → route/1 → Protocol.parse/1 → {:ok, envelope}
```

| Layer | Input | Output | Responsibility |
|-------|-------|--------|----------------|
| `Events.cast/1` | `BlockEvent` proto | `%{type, attributes, pairs}` | Normalize raw input; `attributes` keeps a repeated key's last value, `pairs` every pair in order |
| `Events.parse/1` | `%{type, attributes}` | `{:ok, envelope}` | Create `%Event{}`, route to protocol |
| `Events.route/1` (private) | `%Event{}` | `{:ok, envelope}` | Dispatch by type prefix |
| `Protocol.Events.parse/1` | `%Event{}` | `{:ok, %ProtocolEvent{}}` | Extract fields, match action, delegate to sub-event, wrap |
| `SubEvent.new/1` | `map()` (attrs) | `{:ok, struct()}` | **Pure data constructor** — decoupled from pipeline |

### Consumer API

```elixir
case Rujira.Events.parse(raw) do
  {:ok, %Rujira.Fin.Events.Event{} = e} -> handle_fin(e)
  {:ok, %Rujira.Fin.Events.Event{data: %Trade{side: :base}}} -> ...
  {:ok, %Rujira.Thorchain.Events.Event{} = e} -> handle_tc(e)
  {:ok, %Rujira.Events.Event{}} -> handle_unknown(e)
end
```

## Adding a New Protocol

Follow this exact structure. Example: adding `Merge` protocol.

### 1. Create the envelope struct

`lib/rujira/merge/events/event.ex`:

```elixir
defmodule Rujira.Merge.Events.Event do
  defstruct address: nil, data: nil

  @type t :: %__MODULE__{address: String.t() | nil, data: struct()}

  @spec new(String.t() | nil, struct()) :: t()
  def new(address, data), do: %__MODULE__{address: address, data: data}
end
```

- Wasm protocols include `address` (from `_contract_address` in attrs)
- Native chain protocols use `defstruct [:data]` only

### 2. Create sub-event structs

`lib/rujira/merge/events/deposit.ex`:

```elixir
defmodule Rujira.Merge.Events.Deposit do
  defstruct owner: nil, amount: nil

  @type t :: %__MODULE__{owner: String.t(), amount: non_neg_integer()}

  @spec new(map()) :: {:ok, t()} | {:error, term()}
  def new(%{"owner" => owner, "amount" => amount} = attrs) do
    with {:ok, amount_int} <- Math.to_integer(amount) do
      {:ok, %__MODULE__{owner: owner, amount: amount_int}}
    end
  end

  def new(_), do: {:error, :invalid_attrs}
end
```

Rules:
- `new/1` receives a **plain `map()`** — never `%Event{}`
- Returns `{:ok, struct()} | {:error, term()}`
- Pattern match required keys in the function head; use `Map.get/2` for optional
- Always end with a `def new(_), do: {:error, :invalid_attrs}` fallback — the routing parser already handles `{:error, _}`
- No alias to `Rujira.Events.Event` — sub-events are decoupled

### 3. Create the protocol parser

`lib/rujira/merge/events.ex`:

```elixir
defmodule Rujira.Merge.Events do
  alias Rujira.Events.Event
  alias Rujira.Merge.Events.Event, as: MergeEvent
  alias Rujira.Merge.Events.Deposit

  @spec parse(Event.t()) :: {:ok, MergeEvent.t()} | {:error, term()}

  def parse(%Event{
        type: "wasm-rujira-merge/" <> action,
        attributes: %{"_contract_address" => address} = attrs
      } = event) do
    case new(action, attrs) do
      {:ok, data} -> {:ok, MergeEvent.new(address, data)}
      {:error, _} = err -> err
      :pass -> {:ok, MergeEvent.new(address, event)}
    end
  end

  def parse(%Event{} = event), do: {:ok, MergeEvent.new(nil, event)}

  defp new("deposit", attrs), do: Deposit.new(attrs)
  defp new(_, _), do: :pass
end
```

### 4. Register the route

In `lib/rujira/events.ex`, add above the catch-all:

```elixir
defp route(%Event{type: "wasm-rujira-merge/" <> _} = event),
  do: Rujira.Merge.Events.parse(event)
```

### 5. Create the resource module

`lib/rujira/merge/pool.ex` — struct + `new/1` + `get/list/load` queries (see Resource module template above).

### 6. Create the facade

`lib/rujira/merge.ex` — pure `defdelegate` to Pool (see Facade module template above).

### 7. Add tests

- `test/rujira/merge/events_test.exs` — test each sub-event via `Protocol.Events.parse/1`
- `test/rujira/events_test.exs` — add routing tests
- Assert envelope shape: `{:ok, %MergeEvent{address: "...", data: %Deposit{...}}}`
