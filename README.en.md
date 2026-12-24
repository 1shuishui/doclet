# Doclet

Embedded document database for MoonBit: document model, MQL query
subset, single-field and compound indexes, and an explainable query
planner. Pure MoonBit, zero third-party dependencies, runs on
wasm / js / native.

## Why

The MoonBit ecosystem has BSON codecs (moonbit-community/bson), a
MongoDB client driver (allain/mongodb), LSM KV engines (moonlsm /
regolith) and a relational driver interface (moonbitstack/moondb),
but no embedded document database engine. Doclet fills that gap:
store and query documents in-process, no server required.

Use cases: embedded app state, offline-first local replicas, and
test fixtures that exercise document query logic without a MongoDB
container.

## Features

- Document model: `Null / Bool / Int / Double / Str / Arr / Doc`,
  insertion-ordered fields, cross-type total ordering
- CRUD with auto `_id`: insert/try_insert, find with
  sort/skip/limit options, count, update, upsert, delete
- MQL subset: implicit AND, `$and/$or/$nor`,
  `$eq/$ne/$gt/$gte/$lt/$lte/$in/$nin/$exists/$elemMatch`,
  dotted paths,
  array semantics
- Update operators: `$set/$unset/$inc/$push/$pull`, replacement
  updates keep `_id`
- Single-field and compound indexes (leftmost-prefix rule);
  unique indexes with conflict detection, persisted in snapshots
- Minimal aggregation: `aggregate_group(field, value_field)`
  returns count/sum/avg per group
- Planner: IXSCAN for leftmost-prefix equality plus optional
  trailing range, COLLSCAN otherwise; `explain()` reports stage,
  indexName, keysExamined, docsExamined, nReturned
- Persistence interface: in-memory first, `Storage` trait with
  JSON snapshots; storage location is the caller's choice
- JSON codec: `Value::to_json` / `parse_json`

## Quick start

```bash
moon run cmd/main          # CRUD + MQL + explain walkthrough
moon run cmd/main -- bench # COLLSCAN vs IXSCAN on 10k docs
moon run examples/scenarios
moon test
```

## Roadmap

- Full aggregation pipeline ($match/$group/$sort/$limit)
- Sparse indexes
- WAL-based incremental persistence, multi-collection Database
- Projection

## License

MIT
