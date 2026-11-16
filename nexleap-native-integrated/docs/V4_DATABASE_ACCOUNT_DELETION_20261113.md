# 生产账号删除 PostgreSQL 原子事务

日期：2026-11-13

最终前端调用 `DELETE /v1/account` 删除账号，并可通过 `POST /v1/account/deletion-status` 使用随机删除回执确认丢失响应后的结果。本批不改变接口、请求字段、响应字段或正式 UI。

此前生产删除链路先通过独立数据库事务清除 OTP 和会话，最后才提交任务、配额与删除回执；如果最后一次提交失败，设备已经被登出，但账号任务和回执仍会回滚，形成跨事务不一致。

生产链路现在在账号 advisory transaction lock 保护下，将该账号的 `CloudJob`、`DailyQuotaUsage`、`OtpChallenge`、`AuthSession`、`AccountScope` 删除以及 `AccountDeletionReceipt` 写入同一个 `AsyncSession` 事务，最后只提交一次。删除回执所需的账号代际 scope 只在当前事务读取；缺失时生成本次删除专用随机 UUID，不再为取 scope 打开第二个数据库事务。全局 `OtpGlobalLimit` 保留，删除账号不会退还全局反滥用预算。

旧文件会话和 OTP 仅作为滚动升级迁移源处理：数据库提交成功后才通过窄化的 legacy-only 清理方法移除；数据库提交失败时不会提前撤销文件会话、清除文件 OTP 或删除本地配额。数据库异常仍不会回退到文件状态执行生产写入。

对象存储仍按已归属任务 UUID 前缀先删除所有版本；存在 pending/processing 任务时仍返回 409；对象删除不完整仍返回 503；旧回执仍不能删除重新注册的账号。以上既有产品语义没有改变。

本批新增 2 个原子事务测试场景；账号删除、回执、配额、会话与 OTP 定向回归 48 项通过，完整 BFF 回归 573 项通过，0 失败。报告：`backend-database-account-deletion-targeted-20261113.xml`、`backend-database-account-deletion-full-20261113.xml`。

最终前端基线复核结果：982/982 源文件未变，237/237 正式 UI 未变，`unexpected_changes` 为空，导入页结构和 Xcode 工程未变。

本批没有完成真实 PostgreSQL 故障注入、MinIO 与 PostgreSQL 跨系统原子提交、云端部署、真实 SMTP、Mac/Xcode、签名、TestFlight 或真机验收；这些不能写成已完成。
