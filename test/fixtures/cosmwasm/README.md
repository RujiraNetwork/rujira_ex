# CosmWasm fixed-point vectors

Reference results for `Rujira.CosmWasm.Decimal` and `Rujira.CosmWasm.Decimal256`.
Nothing here was computed by this library.

| File | From |
| --- | --- |
| `decimal_vectors.json` | `cosmwasm-std` 2.2.2, by `decimal_vectors.rs` beside it |
| `decimal256_sqrt_fin.json` | `Decimal256::sqrt` as the deployed FIN source computes it: `rujira-fin` 2.2.2, code 196, rujira `3114257` |

## `decimal_vectors.json`

For each of the two types: 420 pairs of values through `checked_mul`,
`checked_div`, `checked_add`, `checked_sub` and `checked_from_ratio`; 184
values through `to_string`, `sqrt`, `floor`, `checked_ceil`, `to_uint_floor`
and `to_uint_ceil`; and 45 strings through `from_str`. The values are the edges
of the type (zero, one, the bound and its neighbours) and random values of every
width, so the results fall on both sides of the bound. The file's `format` key
names the columns.

To regenerate it, build `decimal_vectors.rs` as the `main.rs` of a crate with

```toml
[dependencies]
cosmwasm-std = "=2.2.2"
serde_json = "1"
```

and write its output to the file. The program is deterministic: a fixed-seed
xorshift, no clock.
