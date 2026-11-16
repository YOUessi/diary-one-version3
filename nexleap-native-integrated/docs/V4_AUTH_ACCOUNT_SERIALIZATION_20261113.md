# 登录签发与账号删除 PostgreSQL 串行化

日期：2026-11-13

本批不改变最终前端接口。账号删除此前已使用按邮箱计算的 PostgreSQL transaction advisory lock，但 OTP/OAuth 会话签发未使用同一把锁；并发登录与删除缺少统一的事务先后关系。

生产 `DatabaseSessionStore.register` 现在在写入哈希 bearer 会话前取得与账号删除完全相同的 `pg_advisory_xact_lock(hashtextextended(email, 0))`。OTP 原子验证路径在读取并锁定 OtpChallenge 之前先取得账号锁，固定锁顺序为“账号 advisory lock → OTP 行锁 → AuthSession 写入”，避免与删除链路反向加锁造成死锁。

因此登录事务先完成时，随后删除会撤销其会话；删除事务先完成时，随后通过真实身份验证的登录被视为一次顺序明确的新注册。错误验证码不会写入会话。SQLite 单元环境和 Dev Lite 文件模式不执行 PostgreSQL 专用 SQL。

本批新增 2 个测试场景，覆盖 PostgreSQL 锁语句/标准化邮箱和 OTP 联合事务的锁顺序。认证、账号删除、OAuth 与数据库会话定向回归 45 项通过，完整 BFF 回归 584 项通过，0 失败。报告：`backend-auth-account-serialization-targeted-20261113.xml`、`backend-auth-account-serialization-full-20261113.xml`。

本批沿用 Schema 版本 7，没有修改最终前端、正式 UI 或算法模型。尚未完成真实 PostgreSQL 并发压力与死锁观测、真实 OAuth/SMTP、云端部署、Mac/Xcode、签名或真机验收；这些不能写成已完成。
