# 会话恢复与账号 Scope 原子复核

日期：2026-11-13

最终前端继续调用 `GET /v1/auth/session`，响应仍为 `scope_id` 和 `mode=authenticated`。此前生产链路先在一个事务解析 bearer，再在另一个事务读取或创建 account scope；账号删除可能插入两步之间，使接口短暂返回已撤销会话，甚至重建孤立 scope。

生产数据库会话存储现在提供联合恢复：先读取哈希 token 对应账号，取得与账号删除相同的 PostgreSQL advisory lock，然后强制重新读取 token；只有 token 仍存在且未过期时，才在同一事务读取或创建 account scope 并提交。等待锁期间被删除的 token 直接失败，不写 scope。旧文件 token 的一次性迁移完成后也重新进入该锁定复核路径。

本批新增 2 个测试场景，覆盖正常联合恢复及等待账号锁期间 token 被撤销。会话、账号删除和认证定向回归 45 项通过，完整 BFF 回归 586 项通过，0 失败。最终前端接口清单复审仍为 16/16，Dev Lite 缺失路由 0。报告：`backend-atomic-session-restore-targeted-20261113.xml`、`backend-atomic-session-restore-full-20261113.xml`。

本批沿用 Schema 版本 7，没有修改最终前端、正式 UI 或算法模型。尚未完成真实 PostgreSQL 多连接竞态压测、云端部署、真实 SMTP/OAuth、Mac/Xcode、签名或真机验收；这些不能写成已完成。
