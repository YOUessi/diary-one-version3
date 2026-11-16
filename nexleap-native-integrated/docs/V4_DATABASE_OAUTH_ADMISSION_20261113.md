# 生产 Apple／Google OAuth PostgreSQL 全局校验闸门

日期：2026-11-13

最终前端真实调用现有 `POST /v1/auth/oauth` 完成 Apple／Google 登录。此前外部 token 校验已有单进程 `Semaphore(16)`、超时、响应大小和重定向边界，但多 BFF 副本会分别放行 16 个外部校验请求。

本批没有新增或修改前端接口。生产路由现在显式启用 `oauth_external_verify` PostgreSQL admission lease，在全部 BFF 副本间合计最多 16 个 Apple／Google 外部校验，同时保留原进程内 semaphore。只有取得本地和全局槽位后才会请求 Google tokeninfo 或 Apple JWKS；数据库不可用时返回 503 并失败关闭，全局满载时保留原有 429 `oauth_service_busy` 语义。

供应商拒绝、格式错误、网络异常和正常成功都会释放租约。会话仍只在身份验证完成后签发，生产会话写入此前已迁至 PostgreSQL。Dev Lite 调用同一验证逻辑但不启用数据库租约，保持本地开发模式。

本批沿用 Schema 版本 7，没有新增表。新增 6 个测试场景；OAuth、数据库租约、Schema、Apple 授权和外部响应边界定向回归 76 项通过，完整 BFF 回归 561 项通过，0 失败。报告：`backend-database-oauth-admission-targeted-20261113.xml`、`backend-database-oauth-admission-full-20261113.xml`。

本批没有修改最终前端、正式 UI 或算法模型。尚未完成真实 Apple／Google 公司账号配置、真实平台 token、PostgreSQL 多副本压测、云端部署、Mac/Xcode、签名和真机验收；这些不能写成已完成。
