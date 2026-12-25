# Doclet (MoonDocDB)

Embedded document database for MoonBit (proposal name: MoonDocDB):
document model, MQL query subset, single-field/compound/multikey/unique
indexes, binary-search range scans, and an explainable query planner.
Pure MoonBit, zero third-party dependencies (`moonbitlang/core` only),
runs on `wasm` / `wasm-gc` / `js` / `native`.

## Why

The MoonBit ecosystem has JSON/BSON codecs, a MongoDB client driver,
LSM KV engines, and relational SQLite bindings/subsets, but no pure
MoonBit embedded document database engine. Doclet fills that gap:
store and query schemaless documents in-process with no server and no
external FFI.

Use cases:

- **AI Agent local state store**: conversation turns, tool calls, and
  preferences with compound `["user_id", "timestamp"]` `IXSCAN`
- **Offline-first browser data layer**: WASM notes/todo apps using
  multikey tag indexes, `$in`, `$elemMatch`, and snapshots
- **Lightweight backends / local tools**: configs, tasks, and caches
  with `WalStorage` append-only recovery and checkpointing
- **Test fixtures**: exercise MQL query and planner logic without a
  MongoDB container

## Features

- Document model: `Null / Bool / Int / Double / Str / Arr / Doc`,
  insertion-ordered fields, cross-type total ordering (`Int`/`Double`
  compare numerically)
- CRUD with auto `_id`: `insert_one / try_insert_one / insert_many`
  (returns actual inserted count), `find / find_with_options` (stable
  sort/skip/limit), `find_one / count / count_documents / update_one /
  update_many / upsert / delete_one / delete_many`
- MQL subset: implicit AND, `$and/$or/$nor`,
  `$eq/$ne/$gt/$gte/$lt/$lte/$in/$nin/$exists/$elemMatch`, dotted
  paths, array semantics
- Update operators: `$set/$unset/$inc/$push/$pull`, replacement
  updates keep `_id`; `update_one` updates indexes incrementally with
  unique/`_id` checks, `update_many` validates unique/`_id` constraints
  atomically (all-or-nothing), `upsert` reports `"conflict"` on both
  update and insert paths
- Indexes: single-field, compound (leftmost-prefix rule), multikey
  (array & nested array paths, capped at 1024 tuples/doc with safe
  scan fallback and exact candidate-set intersection for unique
  constraints), idempotent `create_index`, `drop_index`, and
  `create_unique_index` (in-place upgrade by field list, disambiguated
  colliding names, internal sorted `_id` index)
- Minimal aggregation: `aggregate_group(field, value_field)` returns
  `count/sum/avg` per group via `O(N log N)` stable sort-and-merge
- Planner: flattens top-level `$and`, picks longest leftmost prefix
  (equalities + optional bounded range `$gt/$gte/$lt/$lte` or `$in`),
  executes binary-search `IXSCAN` (with deduplication for multikey and
  `$in`), or falls back to `COLLSCAN`; `explain()` reports `stage`,
  `indexName`, `keysExamined`, `docsExamined`, `nReturned`
- Persistence & WAL: `pub(open) trait Storage` snapshot trait +
  `pub(open) trait WalStorage` trait (`MemoryStorage` /
  `MemoryWalStorage`), `log_*` write helpers, `replay_wal` (skips
  malformed records, advances `next_id`), `checkpoint`, and
  `recover_collection`
- JSON codec: `Value::to_json` / `parse_json` with strict RFC 8259
  validation (key quoting, `core/string` numbers with Int32-overflow
  `Double` fallback, `Inf`/`NaN` & control-char rejection,
  `\b / \f / \/ / \uXXXX` and surrogate-pair escapes, 256-level depth
  limit, linear `StringBuilder` encoding/decoding)
- Tests & stress suite: 63 permanent tests (including differential
  fuzzing, random interleaved CRUD drift checks, multikey overflow
  fallback & exact overflow uniqueness, 2,500-group high-cardinality
  `aggregate_group`, external custom storage/WAL trait backends, nested
  array path flattening & empty nested array semantics, explicit/auto
  `_id` interleaving & `Int32` max safety, 3-field/duplicate-field/
  colliding index name disambiguation, MQL Boolean-algebra & operator-
  duality laws, unknown operator rejection, drain/refill lifecycle,
  non-finite double total-order axioms, exact 256/257 JSON depth,
  1,000-element width, all 32 control chars & non-BMP Unicode,
  update-path safety & overflow checks, multi-collection WAL isolation,
  idempotent replay & every-prefix WAL crash recovery, special
  collection names, 3-way WAL fuzzing, planner selection contract,
  ~30KB string & 10,000-doc snapshot round-trips, 1,000-doc churn,
  400-doc cross-type WAL fuzzing, and 5,000-doc scale tests) across
  `wasm / wasm-gc / js / native`

## Quick start

```bash
moon run cmd/main           # CRUD + MQL + explain walkthrough
moon run cmd/main -- bench  # COLLSCAN vs IXSCAN + timings on 10k docs
moon run examples/scenarios # AI Agent, offline notes, WAL, analytics
moon test --target all      # wasm / wasm-gc / js / native
moon bench --target native  # @bench.T microbenchmarks
```

## Benchmarks (10,000 docs, `moon bench --target native`)

| Benchmark | Mean ± σ | `explain()` counters |
| --- | --- | --- |
| `collscan_eq_10k` (`city = "city42"`) | `3.24 ms ± 98.91 µs` | `keysExamined=0, docsExamined=10000, nReturned=100` |
| `ixscan_eq_10k` (`city = "city42"`) | `33.62 µs ± 626.71 ns` | `keysExamined=100, docsExamined=100, nReturned=100` (~**96×** faster) |
| `collscan_compound_range_10k` (`city = "city42", 500 <= score < 700`) | `9.47 ms ± 410.62 µs` | `keysExamined=0, docsExamined=10000, nReturned=20` |
| `ixscan_compound_range_10k` (`city = "city42", 500 <= score < 700`) | `20.96 µs ± 159.33 ns` | `keysExamined=20, docsExamined=20, nReturned=20` (~**452×** faster) |
| `create_index_10k` (`["city", "score"]`) | `22.48 ms ± 588.52 µs` | `O(N log N)` batch build & sort |

> Measured on Linux x86_64 with `moon 0.1.20261218` / `moonc v1.0.0-rc3`.

## Roadmap

- Full aggregation pipeline (`$match/$group/$sort/$limit`)
- Sparse indexes
- Multi-collection `Database` abstraction & disk/browser `WalStorage` adapters
- Projection

## License

MIT
