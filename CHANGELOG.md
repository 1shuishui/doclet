# Changelog

## 0.1.0

- Document value model with dotted-path access and cross-type ordering
- JSON encode/decode
- MQL query subset: $and/$or/$nor, comparison and set operators,
  $exists, nested paths, array semantics
- Update operators: $set/$unset/$inc/$push/$pull, replacement updates
- Collection CRUD with auto _id
- Single-field and compound indexes (leftmost-prefix rule)
- Query planner with explain(): COLLSCAN / IXSCAN, keys/docs examined
- Persistence interface: Storage trait, JSON snapshots, MemoryStorage
- Demo CLI with index-vs-scan benchmark, scenario examples
