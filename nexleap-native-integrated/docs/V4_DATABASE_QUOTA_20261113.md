# 生产每日上传额度数据库原子化

日期：2026-11-13

生产 BFF 的 Day Revision 每日上传额度已从单机 JSON 计数迁移到 PostgreSQL 事务内原子计数。新增 `daily_quota_usage` 表，以 UTC 日期和调用方身份组成复合主键；原子 `INSERT ... ON CONFLICT ... DO UPDATE ... WHERE used < limit RETURNING used` 同时完成首次计数、并发递增和上限门禁，多个 BFF 副本不再各自维护可分别消耗的本地额度。达到上限时保持现有 429、`Retry-After` 和稳定错误结构。

额度递增与 `cloud_jobs` 新任务写入使用同一数据库会话和事务。对象存储上传失败或取消时先回滚数据库额度，再清理未提交的对象前缀；数据库提交失败时继续沿用既有的未知提交结果探测，避免在提交结果不明时错误删除可能已经归属真实任务的证据。精确重放已有 revision 仍直接复用原任务，不重复扣额度。

账号删除现在在同一数据库事务中删除该账号的生产额度行。本地 JSON 额度仅保留给 Dev Lite 和单元测试替身，不再作为真实 `AsyncSession` 的生产计数来源。

数据库 schema 版本由 3 升至 4。ORM 建表和幂等迁移都声明复合主键、`used >= 0` 约束及调用方索引，避免新库由 ORM 先建表时漏掉约束。部署时仍需先备份并在真实 PostgreSQL 环境执行、观察迁移；本地离线测试不等于已完成线上迁移。

验证结果：新增 6 个场景，覆盖原子 upsert、额度耗尽、关闭额度、真实数据库提交分支、账号删除清理和 ORM 约束。相关定向回归 129 项通过，完整 BFF 回归 521 项通过，0 失败。报告：`backend-database-quota-targeted-20261113.xml`、`backend-database-quota-full-20261113.xml`。

本批没有修改最终前端、正式 UI 或算法模型。尚未完成真实 PostgreSQL 迁移、多副本并发压测、云端部署、Mac/Xcode 编译、签名、TestFlight 或真机验收。
