# Changelog

## Unreleased

- Multi-collection `Database` container (`new_database`, `collection`,
  `get_collection`, `has_collection`, `collection_names`,
  `drop_collection`, `snapshot` / `restore_database`, `save_to` /
  `load_database_from`, `checkpoint`, `recover_database`)
- Projection (`project_document`, `Collection::find_projected` with
  sort/skip/limit before projection; inclusion/exclusion for top-level,
  nested, and array-of-document paths, plus `"$field.path"` computed
  aliases and `_id` overrides)
- Full aggregation pipeline (`Collection::aggregate`): `$match`
  (leading stage uses query planner `IXSCAN`), `$project`, `$unwind`
  (with `preserveNullAndEmptyArrays`), `$group` (`$sum`, `$avg`,
  `$min`, `$max`, `$first`, `$last`, `$push`, `$addToSet`, `$count`,
  compound `_id` and array expressions), `$sort`, `$skip`, `$limit`,
  and `$count`
- Sparse and sparse-unique indexes (`create_sparse_index`,
  `create_sparse_unique_index`, `sparse` flag persisted in snapshots
  and WAL, safe `COLLSCAN` fallback when queries can match missing
  fields)
- New operators & WAL polish: `$size` query operator (including inside
  `$elemMatch`), `$addToSet` update operator (deduplicating with
  writable-path guard), and `Collection::log_upsert` (appends WAL
  only on insert/update, not conflict)
- Pure MoonBit linear-time Thompson NFA regex engine (`regex.mbt`,
  `regex_match` with `i`/`m`/`s` flags, anchors, classes, escapes,
  quantifiers, and safety caps — immune to ReDoS)
- New query operators: `$regex`/`$options`, `$type`, `$all` (including
  `$elemMatch`), and `$not`
- New update operators: `$rename`, `$min`, `$max`, `$mul`, `$pop`,
  `$push` with `$each`, `$addToSet` with `$each`, `$pullAll`, and
  `$setOnInsert` (on `upsert` / `find_one_and_update` insert paths)
- New collection/WAL helpers: `Collection::distinct`,
  `find_one_and_update`, `find_one_and_delete`,
  `log_find_one_and_update`, and `log_find_one_and_delete`
- New aggregation stages & cross-collection join: `$addFields`/`$set`,
  `$unset`, `$sortByCount`, and `$lookup` via `Database::aggregate`
- Atomic rollback transactions: `Collection::transaction` and
  `Database::transaction` (supporting nested commit/rollback across
  docs, indexes, `next_id`, collection membership, and dropped list)
- Expanded permanent test suite to **120 tests** (added
  `doclet_features_test.mbt`, `doclet_core_ext_test.mbt`, and
  `doclet_torture_test.mbt` covering all new core features, regex
  caps/unicode/emoji/2000-char linear stress/ReDoS immunity, strict
  `$not` validation, `$rename` ancestor/descendant & unique/sparse
  guards, `$lookup` operator-injection immunity/multi-hop/cyclic joins,
  nested 3-level DB transactions & colliding-index rollback, custom
  external `Storage`/`WalStorage` hostile WAL crash-prefix replay,
  contradictory bounds & IEEE 754 `NaN`/`Inf`/`-0.0` index parity,
  scalar-to-overflow index lifecycle transitions, all 13 update ops
  combined, 1,000-op deterministic chaos fuzz oracle, 5,000-doc high-
  scale aggregate & snapshot round-trip, exhaustive RFC 8259 grammar &
  depth-256 limits, and 17,576-triple total-order axioms)
- Round 11 audit fixes on new core features:
  - Wrap non-array `$lookup` `localField` values in `$eq` and reject
    `$`-prefixed `foreignField` names in `run_lookup` to prevent MQL
    operator injection when document data contains `$`-prefixed objects
  - Validate `$not` operands strictly via `is_valid_not_operand`
    (rejecting unknown/logical operators, lone `$options`, invalid
    option flags, and malformed `$regex` patterns instead of negating
    `false` into `true`)
  - Guard `$rename` (`rename_path`) against ancestor/descendant path
    overlap (`a` <-> `a.b`) to prevent self-nesting or sibling deletion
  - Unset existing writable target fields in `$addFields`/`$set`
    (`run_add_fields`) when a computed `"$field"` source is missing
  - Reject unattached/stacked brace quantifiers (`{2}`, `a*{2}`),
    quantified anchors (`^*`, `$+`, `^{2}`), and unknown option flags in
    `regex.mbt`, and add `\f` / `\v` escape support
- Round 8 audit fixes on new features:
  - Support `"$field.path"` computed aliases (including computed-only
    with `_id: 0`, `_id` overrides, and exclusion + computed combos)
    in `project_document` without clobbering array targets
  - Preserve empty arrays (`[]`) and map non-matching document elements
    to `{}` in `apply_include` array projections
  - Ignore `Double(NaN)` flags in `proj_flag` instead of treating them
    as inclusion
  - Guard `$unwind` with `lookup_writable_path` so dotted paths
    crossing arrays or scalars never clobber intermediate containers
  - Evaluate `$` field references inside array expressions in `$group`
    (`eval_group_expr`), and deduplicate duplicate keys (last-write-wins)
    in `$project`, `$group`, and `$sort` specs
  - Track dropped collections on `Database` so `Database::checkpoint`
    clears their WAL streams and prevents ghost resurrection if a
    collection name is later recreated
- Round 9 audit fixes:
  - Reject non-document values on non-empty document filters in
    `matches()` (fixing `$elemMatch` false positives on scalar array
    elements while keeping empty filter `{}` matching any value)
  - Guard `$set` and `upsert` filter seeding (`seed_from_filter`) with
    `path_crosses_array` so dotted writes never overwrite array
    intermediates while preserving scalar-to-object `$set` overwrites
  - Unset existing writable target fields in `apply_computed_fields`
    when a computed `"$field"` source is missing
  - Deduplicate keys (last-write-wins) inside compound document
    expressions in `eval_group_expr`
  - Skip corrupted non-document entries inside snapshot `"docs"` arrays
    in `collection_from_value`
- Round 10 hardening fixes:
  - Skip non-document `"doc"` payloads during WAL `"insert"` replay in
    `Collection::replay_wal`
  - Deduplicate duplicate `_id` entries (keeping first occurrence) in
    corrupted snapshots during `collection_from_value`
  - Deduplicate keys (last-write-wins) in `$group` accumulator specs
    inside `compute_accumulator`
- Binary-search `IXSCAN` range execution (equality prefix + bounded
  `$gt/$gte/$lt/$lte` or `$in`, flattened top-level `$and`)
- `O(N log N)` index building/sorting, internal sorted `_id` index,
  multikey array/nested-array indexes with overflow fallback, and
  `O(N log N)` stable sorting in `find_with_options` / `aggregate_group`
- `drop_index`, idempotent `create_index`, in-place upgrade in
  `create_unique_index`, and `delete_one`
- Consistency fixes: `insert_many` returns actual inserted count;
  `update_one` performs incremental index maintenance with unique/`_id`
  checks; `update_many` validates unique/`_id` constraints atomically;
  `upsert` reports `"conflict"` on update path; `restore_collection`
  rebuilds internal `_id` index
- WAL persistence foundation: `WalStorage` trait, `MemoryWalStorage`,
  `log_*` mutation helpers, `replay_wal`, `checkpoint`, and
  `recover_collection`
- Hardened JSON parser (`parse_string` opening quote check, `\b/\f/\/`
  and `\uXXXX` / surrogate-pair escapes, control-char escaping below
  `0x20`, strict RFC 8259 number grammar via `core/string` with
  Int32-overflow Double fallback and Inf/NaN rejection)
- Bug fixes from deep audit & adversarial fuzzing:
  - Avoid intersecting both range bounds on multikey indexes so docs
    with separate elements matching lower and upper bounds are found
  - Dispatch `$and/$or/$nor` inside `$elemMatch` to document matching
  - Defer `next_id` increment in `try_insert_one` until after unique
    conflict check so rejected inserts do not leak IDs
  - Use `Double::total_compare` in `compare_values` for strict total
    order even with `NaN`
  - Advance `next_id` past restored integer `_id` values in
    `restore_collection`
  - Guard `$inc/$push/$pull` with writable-path checks so dotted
    updates never clobber arrays or scalar intermediates
  - Promote `Int32` `$inc` overflow cleanly to `Double` instead of
    wrapping around
  - Deduplicate JSON object keys (last-write-wins) in `parse_object`
    and `set_parts`, and reject raw control characters `< 0x20`
    inside JSON strings
  - Encode non-finite `Double` (`NaN`/`Inf`/`-Inf`) as JSON `null`
    so `to_json()` and snapshots remain valid RFC 8259 JSON
  - Enforce `max_json_depth = 256` in `parse_object` / `parse_array`
    to prevent stack overflows on deeply nested input
  - Reject non-object JSON snapshots and clamp `nextId` to `>= 1` in
    `restore_collection`
  - Preserve plain nested docs, explicit `$eq`, and top-level `$and`
    equalities when seeding new documents in `upsert`
  - Treat empty-string field keys `""` as regular fields (not `$`
    operators) in `collect_field_conditions` and `seed_from_filter`
  - Mark `Storage` and `WalStorage` as `pub(open)` traits so external
    packages can implement custom persistence backends
  - Flatten nested arrays collected during dotted-path traversal in
    `get_parts` (e.g. `messages.tags`, `departments.members.name`)
  - Reject unknown top-level `$`-prefixed operators in
    `match_condition` instead of matching missing fields
  - Skip colliding existing `_id` values when assigning auto `_id`s
    (preventing deadlock after explicit integer/`Double` `_id`s),
    handle `Int32` max cleanly, and advance `next_id` on explicit
    inserts and `_id` updates in `update_one`/`update_many`/`upsert`
  - Preserve empty nested arrays (e.g. `messages: [{tags: []}]`)
    during dotted-path traversal in `get_parts`
  - Use `StringBuilder` in `Value::to_json`, `parse_string`,
    `parse_number`, `split_path`, and `format_index_name` to eliminate
    quadratic string concatenation (and stop duplicate-key scans on
    first match in `parse_object`)
  - Match index identity by field list rather than formatted name in
    `create_index` / `create_unique_index`, disambiguate colliding
    index names (e.g. `["a", "b"]` vs `["a_1_b"]`) with `#2`/`#3`
    suffixes, and preserve saved index names in `restore_collection`
  - Replace fallback raw-value equality with exact sorted
    candidate-set intersection in `unique_conflict_linear` /
    `docs_unique_linear` so unique indexes stay exact even when
    multikey documents overflow 1,024 tuples
  - Upgrade `aggregate_group` from `O(N * G)` linear lookup to
    `O(N log N)` stable sort-and-merge sweep
- Benchmarks (`doclet_bench_wbtest.mbt` + timed `cmd/main -- bench`),
  proposal-aligned scenarios (AI Agent, offline notes, WAL recovery,
  analytics), expanded permanent test suite (63 tests including
  differential fuzzing, random interleaved CRUD, multikey overflow,
  exact multikey-overflow unique conflict checks, high-cardinality
  2,500-group `aggregate_group`, JSON RFC 8259 & exact 256/257 depth,
  1,000-element width, all 32 control chars & non-BMP Unicode,
  MQL Boolean-algebra & operator-duality laws, non-finite double total
  order, update-path safety, `find_with_options` edges,
  multi-collection WAL isolation, every-prefix WAL crash recovery,
  3-way WAL fuzzing, planner selection contract, external custom
  storage/WAL trait backends, nested array paths, unknown operator
  rejection, drain/refill lifecycle, zero equality across
  `Int`/`Double`/`-0.0`, 1,000-doc churn, 5,000-doc scale tests,
  explicit/auto `_id` interleaving & `Int32` max safety, empty nested
  array path semantics, 3-field & duplicate-field indexes, colliding
  index name coexistence & WAL drop, special collection names & WAL
  idempotency, ~30KB string & 10,000-doc snapshot round-trips, and
  400-doc cross-type WAL fuzzing), and GitHub Actions CI across `wasm`,
  `wasm-gc`, `js`, and `native`
- `$elemMatch` for array elements (operator and document forms)
- `find_with_options`: sort/skip/limit after filtering
- Unique indexes with conflict detection (create-time and
  insert-time), persisted in snapshots; `try_insert_one`
- `upsert` with inserted/updated/conflict reporting
- `aggregate_group`: count/sum/avg per group key

## 0.1.0

- Document value model with dotted-path access and cross-type ordering
- JSON encode/decode
- MQL query subset: `$and/$or/$nor`, comparison and set operators,
  `$exists`, nested paths, array semantics
- Update operators: `$set/$unset/$inc/$push/$pull`, replacement updates
- Collection CRUD with auto `_id`
- Single-field and compound indexes (leftmost-prefix rule)
- Query planner with `explain()`: COLLSCAN / IXSCAN, keys/docs examined
- Persistence interface: `Storage` trait, JSON snapshots, `MemoryStorage`
- Demo CLI with index-vs-scan benchmark, scenario examples
