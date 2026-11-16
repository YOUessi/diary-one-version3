# 生产 OTP 消费与会话签发 PostgreSQL 原子事务

日期：2026-11-13

最终前端继续调用既有 `POST /v1/auth/otp/verify`，成功响应仍返回原有 `session_token`、邮箱与 profile；本批不改变接口、字段或正式 UI。

此前生产 OTP 校验事务内部调用会话存储，而会话存储会打开并提交第二个 PostgreSQL 事务。会话提交成功后，如果外层 OTP 事务提交失败，会出现 bearer 会话已经生效、验证码却仍未消费的跨事务状态。

生产数据库会话存储现在提供 `register_in_session` 窄化能力，只在调用方现有 SQLAlchemy Session 中暂存哈希后的 bearer 会话，不自行提交。数据库 OTP 存储提供 `verify_and_register`，在锁定同一邮箱 OTP challenge 后完成尝试计数、常量时间摘要校验、哈希会话写入和 OTP 消费，并由一个事务统一提交。`OtpService` 仅在 OTP 存储和会话存储同时声明该事务能力时启用此路径；Dev Lite 文件存储仍沿用原有锁与原子文件写入逻辑。

联合提交失败会同时回滚 AuthSession 和 OTPChallenge 变更：不会留下可用 bearer，也不会错误消费验证码。会话表仍只保存 `sha256:` 查找键，不保存可重放的原始 bearer secret。错误验证码、过期验证码、尝试次数与全局反滥用预算语义没有改变。

本批新增 3 个测试场景，包括正常联合提交、提交故障回滚和 OtpService 生产能力选择。登录、OTP、会话、账号删除相关定向回归 49 项通过，完整 BFF 回归 576 项通过，0 失败。报告：`backend-database-auth-transaction-targeted-20261113.xml`、`backend-database-auth-transaction-full-20261113.xml`。

本批沿用 Schema 版本 7，没有新增表；没有修改最终前端、正式 UI 或算法模型。尚未完成真实 PostgreSQL 网络中断/主从切换故障注入、真实 SMTP、云端部署、Mac/Xcode、签名、TestFlight 或真机验收；这些不能写成已完成。
