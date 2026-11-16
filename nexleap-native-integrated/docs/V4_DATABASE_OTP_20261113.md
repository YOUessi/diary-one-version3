# 生产 OTP Challenge 与全局限流数据库共享

日期：2026-11-13

最终前端已经通过 `/v1/auth/otp/request` 和 `/v1/auth/otp/verify` 完成邮箱登录。接口本身早已存在，但生产 BFF 的验证码 challenge、重发冷却、错误尝试次数和全局发送限流此前仍在单机 `otp.json`，多个 BFF 副本之间不能共享这些安全状态。

本批没有新增或猜测前端接口，也没有改变请求、响应或错误语义。生产路由的存储层改为 PostgreSQL `otp_challenges` 与 `otp_global_limits`；Dev Lite 继续保留文件模式。验证码只保存随机 salt 与 SHA-256 哈希，不保存可直接验证的明文。每邮箱 challenge 通过行锁串行更新；生产全局 15 分钟发送预算通过单行事务锁串行更新，成功签发、邮箱冷却、5 次请求预算和 8 次错误尝试预算在所有副本间一致。

邮件发送失败仍只使对应签发失效，较早发送任务的失败回调不能删除较新的 challenge。验证成功时，会话注册与 challenge 消耗维持原有先后关系：会话写入失败会回滚 OTP 消耗，用户可重试。账号删除会清除该邮箱的 challenge，但不会退还全局反滥用预算。旧 `otp.json` 只作为一次性滚动升级迁移源；旧明文格式若存在会先转成带 salt 的哈希再写数据库。数据库错误不会退回文件继续认证。

Schema 版本由 5 升至 6。新增 7 个测试场景；OTP／会话／账号安全定向回归 122 项通过，完整 BFF 回归 538 项通过，0 失败。报告：`backend-database-otp-targeted-20261113.xml`、`backend-database-otp-full-20261113.xml`。

本批没有修改最终前端、正式 UI 或算法模型。尚未完成真实 PostgreSQL migration、多 BFF 副本并发压测、真实 SMTP 发送、云端部署、Mac/Xcode、签名和真机验收；这些不能写成已完成。
