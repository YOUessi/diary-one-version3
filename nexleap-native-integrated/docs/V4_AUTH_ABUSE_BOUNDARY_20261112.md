# 认证输入与滥用边界

日期：2026-11-12

认证 JSON 不再继承素材上传的 128 MiB 上限。`/v1/auth/otp/request`、`/v1/auth/otp/verify` 和 `/v1/auth/oauth` 现在按 `Content-Length` 和实际流式正文统一限制为 32 KiB；素材上传仍保留 128 MiB。OAuth provider 最长 16 字符，身份令牌最长 16 KiB，Bearer 最长 4 KiB，超限数据不会进入外部身份验证或会话哈希查询。

OAuth 外部验证增加 16 个并发槽和 2 秒排队上限，饱和时返回稳定的 429，不调用 Google／Apple，也不写会话。OTP 在原有单邮箱 60 秒冷却、15 分钟五次请求和八次尝试之外，新增跨邮箱每 15 分钟 300 次的共享文件锁定窗口，降低轮换邮箱触发 SMTP 滥用的风险；超过 24 小时的 OTP 地址状态会自动清理，避免状态文件无限增长。

生产启动门禁现在还要求 SMTP 使用 SSL 或 STARTTLS、端口位于 1–65535、OTP 有效期位于 120–1800 秒。开发模式继续允许本地调试设置，正式模式配置不安全时在启动前失败，错误只包含配置项名称。

验证结果：新增 17 个认证边界测试；相关定向回归 116 项通过；完整 BFF 回归 471 项通过，0 失败，0 警告。报告：`backend-auth-abuse-boundary-targeted-20261112.xml`、`backend-auth-abuse-boundary-full-20261112.xml`。

本批没有修改正式前端、公开成功响应形状或算法生成逻辑。应用层限制不能替代云负载均衡/WAF 的分布式 IP 限流；真实 SMTP、Google、Apple、Mac/Xcode、签名、TestFlight 和真机仍待部署环境验收。
