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
  sort/skip/limit), `find_projected` (sort/skip/limit before
  projection), `find_one / find_one_and_update / find_one_and_delete /
  distinct / count / count_documents / update_one / update_many /
  upsert / delete_one / delete_many`
- MQL subset & projection: implicit AND, `$and/$or/$nor`,
  `$eq/$ne/$gt/$gte/$lt/$lte/$in/$nin/$exists/$elemMatch/$size/$regex`
  (`$options`: `i`/`m`/`s`, backed by a pure MoonBit linear-time
  Thompson NFA engine immune to ReDoS), `$type`, `$all`, `$not`, dotted
  paths, array semantics, and `project_document` (inclusion/exclusion
  for top-level, nested, and array-of-document paths preserving empty
  arrays and sparse docs, independent `_id` control, and `"$field"`
  computed aliases)
- Update operators: `$set/$setOnInsert/$unset/$inc/$mul/$min/$max/
  $rename/$push ($each)/$addToSet ($each)/$pop/$pull/$pullAll`,
  replacement updates keep `_id`; `update_one` updates indexes
  incrementally with unique/`_id` checks, `update_many` validates
  unique/`_id` constraints atomically (all-or-nothing), `upsert`
  reports `"conflict"` on both update and insert paths
- Indexes: single-field, compound (leftmost-prefix rule), multikey
  (array & nested array paths, capped at 1024 tuples/doc with safe
  scan fallback and exact candidate-set intersection for unique
  constraints), and sparse / sparse-unique indexes
  (`create_sparse_index / create_sparse_unique_index`, skipping docs
  missing all indexed fields while indexing explicit `null`),
  idempotent `create_index`, `drop_index`, and `create_unique_index`
  (in-place upgrade by field list, disambiguated colliding names,
  internal sorted `_id` index)
- Aggregation pipeline: `aggregate` and `Database::aggregate` support
  `$match` (leading stage uses query planner `IXSCAN`), `$project`
  (with `"$field"` aliases and spec key dedup), `$addFields/$set`,
  `$unset`, `$unwind` (with `preserveNullAndEmptyArrays` and
  writable-path guards so array-crossing paths never clobber
  intermediates), `$group` (compound `_id`, array expressions, and
  `$sum/$avg/$min/$max/$first/$last/$push/$addToSet/$count`),
  `$sortByCount`, `$lookup` (cross-collection join), `$sort`, `$skip`,
  `$limit`, and `$count`; `aggregate_group(field, value_field)` remains
  as a quick helper
- Planner: flattens top-level `$and`, picks longest leftmost prefix
  (equalities + optional bounded range `$gt/$gte/$lt/$lte` or `$in`),
  executes binary-search `IXSCAN` (with deduplication for multikey and
  `$in`, and safe `COLLSCAN` fallback when sparse indexes could match
  missing fields); `explain()` reports `stage`, `indexName`,
  `keysExamined`, `docsExamined`, `nReturned`
- Multi-collection, Transactions & Persistence/WAL: `Database` container
  (`new_database / collection / get_collection / has_collection /
  collection_names / drop_collection / aggregate / transaction /
  snapshot / restore_database / save_to / load_database_from /
  checkpoint / recover_database`, with `checkpoint` clearing WAL
  streams of dropped collections); atomic rollback transactions
  (`Collection::transaction / Database::transaction`);
  `pub(open) trait Storage` + `pub(open) trait WalStorage`
  (`MemoryStorage` / `MemoryWalStorage`), `log_*` helpers (including
  `log_upsert`, `log_find_one_and_update`, `log_find_one_and_delete`,
  and `log_create_index(..., unique=, sparse=)`), `replay_wal`,
  `checkpoint`, and `recover_collection`
- JSON codec: `Value::to_json` / `parse_json` with strict RFC 8259
  validation (key quoting, `core/string` numbers with Int32-overflow
  `Double` fallback, `Inf`/`NaN` & control-char rejection,
  `\b / \f / \/ / \uXXXX` and surrogate-pair escapes, 256-level depth
  limit, linear `StringBuilder` encoding/decoding)
- Tests & stress suite: 120 permanent tests (base suite, adversarial
  stress/fuzz suite, feature suite, core extension suite, and torture
  suite covering contradictory planner bounds, IEEE 754 `NaN`/`Inf`/
  `-0.0` index parity, scalar-to-overflow index lifecycle transitions,
  all 13 update operators combined, Thompson NFA Unicode/emoji/2,000-
  char linear stress & ReDoS immunity, strict `$not` validation,
  `$rename` ancestor/unique guards, `$lookup` injection immunity/multi-
  hop/cyclic joins, custom external `Storage`/`WalStorage` hostile WAL
  crash-prefix replay, 3-level nested multi-collection transactions,
  colliding index names across WAL/checkpoint/rollback, RFC 8259
  grammar & depth-256 limits, 17,576-triple total-order axioms, 500-
  and 1,000-op lockstep chaos fuzz oracles, and 5,000-doc scale
  aggregate/snapshot round-trip) across `wasm / wasm-gc / js / native`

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

- Disk and browser (`localStorage` / `IndexedDB`) `Storage`/`WalStorage` adapter packages
- B-Tree index upgrade for large write/delete-heavy collections
- Optional native per-collection read/write lock wrapper package

## License

MIT
