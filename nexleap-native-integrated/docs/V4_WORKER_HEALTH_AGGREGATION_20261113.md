# 多 Worker Redis 心跳聚合与就绪状态

日期：2026-11-13

生产 worker 已能通过 PostgreSQL 锁安全领取任务，但健康状态此前只写一个 Redis 键。多个 worker 进程或副本会相互覆盖，BFF `/health` 和 `/ready` 只能看到最后一次写入的副本，汇报的并发容量与在途任务数不真实。

现在每个 worker 进程在启动时生成独立实例 ID，并写入独立的 30 秒 TTL 心跳键。BFF 使用有界扫描和 Redis pipeline 读取最多 64 个实例，忽略已过期或格式错误的心跳，汇总有效实例的 `inflight` 与 `concurrency`，并使用最短剩余 TTL 作为聚合租约寿命。公开健康响应字段没有改变。

滚动升级期间仍只读兼容旧的无后缀单键心跳；新 worker 不再写旧键。Redis 不可用、没有有效实例或实例数超过有界上限时继续返回 worker 不可用，不会误报 ready。任务的 PostgreSQL 恢复扫描与 Redis 队列行为没有改变。

本批沿用 Schema 版本 7，没有新增数据库表。新增 4 个测试场景；worker 心跳、恢复、结果检查点、发布和健康边界定向回归 149 项通过，完整 BFF 回归 565 项通过，0 失败。报告：`backend-worker-health-aggregate-targeted-20261113.xml`、`backend-worker-health-aggregate-full-20261113.xml`。

本批没有修改最终前端、正式 UI 或算法模型。尚未完成真实 Redis 多 worker 压测、进程强杀演练、云端部署、Mac/Xcode、签名和真机验收；这些不能写成已完成。
