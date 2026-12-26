# Doclet（MoonDocDB）

MoonBit 嵌入式文档数据库（项目申报书名称：MoonDocDB）：文档模型、MQL 查询子集、单字段/复合/多键/唯一索引、二分范围扫描与可解释查询规划器。纯 MoonBit、零第三方依赖（仅使用 `moonbitlang/core` 标准库），可跑在 `wasm` / `wasm-gc` / `js` / `native`。

## 为什么

MoonBit 生态已有 BSON/JSON 编解码、MongoDB 客户端驱动、LSM KV 引擎和关系型驱动/SQL 子集，但缺少面向非固定表结构数据的纯 MoonBit 嵌入式文档数据库。Doclet 补这个缺口：不需要服务器进程，不依赖外部 FFI，应用内直接存文档、建索引、查文档。

典型场景：

- **AI Agent 本地状态存储**：多轮对话、工具调用记录、用户偏好，复合索引 `["user_id", "timestamp"]` 走 `IXSCAN` 查最近会话
- **浏览器离线应用数据层**：WASM 编译的笔记/待办应用，支持标签数组索引、`$in` 与 `$elemMatch` 查询和快照持久化
- **轻量后端 / 本地工具**：插件配置、任务记录与缓存，支持 `WalStorage` 增量日志追加与崩溃恢复
- **测试夹具**：不用起 MongoDB 容器就能测文档查询与索引规划逻辑

## 功能

- 文档模型：`Null / Bool / Int / Double / Str / Arr / Doc`，插入有序字段，跨类型全序比较（`Int` 与 `Double` 数值比较）
- CRUD：`insert_one / try_insert_one / insert_many（返回实际成功数）/ find / find_with_options（稳定 sort/skip/limit）/ find_projected（先排序分页再按需投影）/ find_one / find_one_and_update / find_one_and_delete / distinct / count / count_documents / update_one / update_many / upsert / delete_one / delete_many`，自动自增 `_id`
- MQL 查询子集：隐式 AND、`$and/$or/$nor`、`$eq/$ne/$gt/$gte/$lt/$lte/$in/$nin/$exists/$elemMatch/$size/$regex（$options 支持 i/m/s，内置线性时间 Thompson NFA 引擎防 ReDoS）/$type/$all/$not`、嵌套点路径、数组语义（元素匹配与整数组匹配）与投影（`project_document` 支持顶层/嵌套/数组元素包含与排除、空数组与稀疏数组保真、独立 `_id` 控制及 `"$field"` 别名计算）
- 更新操作符：`$set/$setOnInsert/$unset/$inc/$mul/$min/$max/$rename/$push（支持 $each）/$addToSet（支持 $each）/$pop/$pull/$pullAll`，无操作符时整文档替换（保留 `_id`）；`update_one` 增量维护索引并校验唯一/`_id` 约束，`update_many` 原子校验唯一/`_id` 约束（冲突时整批回滚返回 `0`），`upsert` 在更新与插入路径冲突时均返回 `"conflict"`
- 索引：单字段、复合索引（最左前缀规则）、多键（数组/嵌套数组路径）与稀疏/稀疏唯一索引（`create_sparse_index / create_sparse_unique_index`，跳过全部索引字段缺失的文档，显式 `null` 仍参与索引），支持幂等 `create_index`、`drop_index` 以及带建表/写入/更新冲突检测的 `create_unique_index`（支持原地升级，按字段列表消歧重名，内部维护有序 `_id` 索引，单文档多键笛卡尔积超过 1024 自动回退安全扫描且唯一约束通过候选集合求交保持精确）
- 聚合管道：`aggregate`（单表）与 `Database::aggregate`（支持跨表关联）支持 `$match`（首段自动走规划器 `IXSCAN`）、`$project`（含 `"$field"` 别名计算与重复键去重）、`$addFields/$set`、`$unset`、`$unwind`（支持 `preserveNullAndEmptyArrays`，跨数组/标量路径安全保护不覆盖中间结构）、`$group`（复合 `_id`、数组表达式与 `$sum/$avg/$min/$max/$first/$last/$push/$addToSet/$count`）、`$sortByCount`、`$lookup`（跨集合关联）、`$sort`、`$skip`、`$limit`、`$count`；另保留简洁的 `aggregate_group(分组字段, 数值字段)` 快捷接口
- 查询规划器：展平顶层 `$and` 子句，按最左前缀规则选择最优索引（等值前缀 + 可选尾随双边范围 `$gt/$gte/$lt/$lte` 或 `$in`），基于二分查找执行范围扫描 `IXSCAN`（否则 `COLLSCAN`），多键、`$in` 与稀疏索引可能命中缺失字段场景自动安全处理；`explain()` 输出 `stage / indexName / keysExamined / docsExamined / nReturned`
- 多集合、事务与持久化/WAL：`Database` 容器（`new_database / collection / get_collection / has_collection / collection_names / drop_collection / aggregate / transaction / snapshot / restore_database / save_to / load_database_from / checkpoint / recover_database`，`checkpoint` 同步清理已删除集合的残留 WAL）；支持单表与跨表原子事务回滚（`Collection::transaction / Database::transaction`）；内存模式 + 可外部实现的 `pub(open) trait Storage` 与 `pub(open) trait WalStorage`（提供 `MemoryStorage` / `MemoryWalStorage`），支持 `log_insert_one / log_update_one / log_update_many / log_upsert / log_find_one_and_update / log_find_one_and_delete / log_delete_one / log_delete_many / log_create_index（含 unique/sparse）/ log_drop_index`、`replay_wal`、`checkpoint` 与 `recover_collection`
- JSON 编解码：`Value::to_json` / `parse_json`，严格遵循 RFC 8259（对象键引号、浮点/指数校验、大整数溢出转 `Double`、拒绝 `Inf`/`NaN` 与控制字符、`\b / \f / \/ / \uXXXX` 与代理对转义、256 层嵌套深度保护，内部采用 `StringBuilder` 线性拼接）
- 测试与压测：120 个永久保留测试（基础测试、深度压力测试、特性专项、核心扩展与极限折磨测试：含矛盾范围/空逻辑/IEEE 754 特殊浮点索引对账、单文档全形态与 1024 溢出回退转换、13 种更新操作符同调、中文/Emoji/2000 字符线性正则与 ReDoS 防护、`$not` 严格校验、`$lookup` 防注入/多跳/环路关联、自定义外部 `Storage`/`WalStorage` 恶意损坏与全前缀崩溃恢复、3 层嵌套多表事务、3 路重名索引消歧、RFC 8259 完备语法与 256 层深度边界、17,576 组全序公理校验、500/1000 步状态机混沌模糊对账及 5000 文档聚合与快照往返），覆盖 `wasm / wasm-gc / js / native`

## 快速开始

```moonbit
let users = new_collection("users")
let _ = users.create_index(["city", "age"])
let _ = users.insert_many([
  parse_json("{\"name\":\"Ada\",\"age\":36,\"city\":\"London\"}").unwrap(),
  parse_json("{\"name\":\"Bo\",\"age\":28,\"city\":\"Beijing\"}").unwrap(),
])
let filter = parse_json("{\"city\":\"Beijing\",\"age\":{\"$gte\":18}}").unwrap()
println(users.explain(filter).to_json())
for user in users.find(filter) {
  println(user.to_json())
}
```

运行演示、测试与性能基准：

```bash
moon run cmd/main          # CRUD + MQL + explain 走查
moon run cmd/main -- bench # 1 万文档 COLLSCAN vs IXSCAN 对比（含耗时）
moon run examples/scenarios # AI Agent / 离线笔记 / WAL 恢复 / 分析统计 4 个场景
moon test --target all     # wasm / wasm-gc / js / native
moon bench --target native # @bench.T 统计微基准
```

## 性能基准（10,000 文档，`moon bench --target native`）

| 基准项 | 均值 ± 标准差 | 扫描指标 (`explain()`) |
| --- | --- | --- |
| `collscan_eq_10k` (`city = "city42"`) | `3.24 ms ± 98.91 µs` | `keysExamined=0, docsExamined=10000, nReturned=100` |
| `ixscan_eq_10k` (`city = "city42"`) | `33.62 µs ± 626.71 ns` | `keysExamined=100, docsExamined=100, nReturned=100`（约 **96×** 加速） |
| `collscan_compound_range_10k` (`city = "city42", 500 <= score < 700`) | `9.47 ms ± 410.62 µs` | `keysExamined=0, docsExamined=10000, nReturned=20` |
| `ixscan_compound_range_10k` (`city = "city42", 500 <= score < 700`) | `20.96 µs ± 159.33 ns` | `keysExamined=20, docsExamined=20, nReturned=20`（约 **452×** 加速） |
| `create_index_10k` (`["city", "score"]`) | `22.48 ms ± 588.52 µs` | `O(N log N)` 批量构建与排序 |

> 以上数据在 Linux x86_64 开发容器通过 `moon 0.1.20261218` / `moonc v1.0.0-rc3` 实测得到，实际耗时随硬件变化。

## 设计说明

- 索引条目按 key 元组及 `doc_index` 排序维护；批量建表与重建为 `O(N log N)`，单条插入/删除按二分定位维护；`IXSCAN` 先二分锁定等值前缀再二分收缩范围上下界，候选文档仍用完整 filter 复核，保证结果与全表扫描完全一致。
- 值不可变：更新返回新文档，`set_path/unset_path` 自动创建/清理中间文档。
- 快照包含文档、索引定义（含 `unique` 与 `sparse`）与自增 `nextId` 计数器，恢复后自动重建 `_id` 与全部二级索引；WAL 日志以单行 JSON 追加，支持重放恢复与 `checkpoint` 压缩。

## 路线图

- 磁盘 / 浏览器（`localStorage` / `IndexedDB`）持久化适配包
- 面向超大规模写入与高频删除场景的 B-Tree 索引升级
- 多线程本地环境下的按表读写锁封装包

## 许可证

MIT
