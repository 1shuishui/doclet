# Doclet

MoonBit 嵌入式文档数据库：文档模型、MQL 查询子集、单字段/复合索引、带 explain 的查询规划器。纯 MoonBit、零第三方依赖，可跑在 wasm / js / native。

## 为什么

MoonBit 生态已有 BSON 编解码（moonbit-community/bson）、MongoDB 客户端驱动（allain/mongodb）、LSM KV 引擎（moonlsm / regolith）和关系型驱动接口（moonbitstack/moondb），但没有嵌入式文档数据库引擎。Doclet 补这个缺口：不需要服务器进程，应用内直接存文档、查文档。

典型场景：

- 嵌入式应用状态（桌面/移动/WASM 应用的本地数据层）
- 离线优先缓存与同步的本地副本
- 测试夹具：不用起 MongoDB 容器就能测文档查询逻辑

## 功能

- 文档模型：`Null / Bool / Int / Double / Str / Arr / Doc`，插入有序字段，跨类型全序比较（Int 与 Double 数值比较）
- CRUD：`insert_one / try_insert_one / insert_many / find / find_with_options（sort/skip/limit）/ find_one / count / count_documents / update_one / update_many / upsert / delete_many`，自动 `_id`
- MQL 查询子集：隐式 AND、`$and/$or/$nor`、`$eq/$ne/$gt/$gte/$lt/$lte/$in/$nin/$exists/$elemMatch`、嵌套点路径、数组语义（元素匹配与整数组匹配）
- 更新操作符：`$set/$unset/$inc/$push/$pull`，无操作符时整文档替换（保留 `_id`）
- 索引：单字段与复合索引（最左前缀规则）；唯一索引 `create_unique_index` 带冲突检测（已有重复拒绝建、后续冲突写入拒绝，快照持久化）
- 聚合最小集：`aggregate_group(分组字段, 数值字段)` 输出 count/sum/avg
- 查询规划器：左前缀等值（可选尾随一个范围字段）走 IXSCAN，否则 COLLSCAN；`explain()` 输出 stage / indexName / keysExamined / docsExamined / nReturned
- 持久化接口：内存模式 + `Storage` trait，快照为 JSON 文本，存储位置由调用方决定（文件 / localStorage / KV）
- JSON 编解码：`Value::to_json` / `parse_json`，CLI 与示例直接用 JSON 写查询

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

运行演示与性能对比：

```bash
moon run cmd/main          # CRUD + MQL + explain 走查
moon run cmd/main -- bench # 1 万文档 COLLSCAN vs IXSCAN 对比
moon run examples/scenarios
moon test
```

## 设计说明

- 索引条目按 key 元组排序维护；规划器选可用左前缀最长的索引，被索引过滤出的候选文档仍用完整 filter 复核，保证语义与全表扫描一致。
- 值不可变：更新返回新文档，`set_path/unset_path` 自动创建/清理中间文档。
- 快照包含文档、索引定义与自增 id 计数器，恢复后索引自动重建。

## 路线图

- 聚合管道子集（$match/$group/$sort/$limit 全管道）
- 稀疏索引
- 增量持久化（WAL）与多集合 Database 抽象
- 投影（projection）

## 许可证

MIT
