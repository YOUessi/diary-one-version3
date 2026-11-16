# 生产会话与账号 Scope 数据库共享

日期：2026-11-13

最终前端真实使用邮箱／OAuth 登录、会话恢复、单设备退出和账号删除。生产 BFF 此前虽具备完整接口，但 bearer 会话与账号 scope 仍保存在单机 JSON；多个 BFF 副本无法共享新登录、退出和删除状态。

生产 BFF 现在使用 PostgreSQL `auth_sessions` 与 `account_scopes`。数据库只保存 `sha256:` bearer 查找键，不保存可重放 token；会话含统一到期时间及邮箱索引。账号 scope 由数据库冲突安全地创建并在所有副本间稳定共享。单设备退出只删除对应 token，账号删除清理该账号所有会话与 scope，重新注册会获得新 scope。

旧 `sessions.json` 和 `account_scopes.json` 作为滚动升级迁移源保留：只有经过旧存储验证的有效 token 才在首次使用时复制到数据库，原 scope 同步保留。数据库错误不会退回文件形成双写分叉。Dev Lite 仍明确使用单节点文件存储。

Schema 版本由 4 升至 5。验证新增 4 个场景；定向回归 109 项通过，完整 BFF 回归 531 项通过，0 失败。报告：`backend-database-sessions-targeted-20261113.xml`、`backend-database-sessions-full-20261113.xml`。

本批没有修改最终前端、正式 UI 或算法模型。真实 PostgreSQL 迁移、多副本并发登录、云端部署、Mac/Xcode、签名与真机尚未验收。本批结束时 OTP challenge 仍是下一项待迁移的生产单机状态；该项随后已在 [生产 OTP 数据库共享](V4_DATABASE_OTP_20261113.md) 中补齐并单独验证。
