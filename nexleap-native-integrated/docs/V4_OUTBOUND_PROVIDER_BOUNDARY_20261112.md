# OAuth 与插画服务出站边界加固

日期：2026-11-12

Google tokeninfo、Apple JWKS 和阿里云插画生成现在全部采用禁止重定向的有界流式读取。OAuth JSON 上限为 64 KiB，插画生成 JSON 上限为 512 KiB，插画文件上限仍为 10 MiB；合法 `Content-Length` 会在读取正文前预检，未知长度则按实际流式字节中止。

Google 与 Apple 只接受 `application/json` 或 `+json` 顶层 object。Apple JWKS 从原同步、无大小上限的默认读取改为异步有界获取，RSA 签名与 issuer、audience、过期时间、subject、已验证邮箱校验保持不变，并继续在线程中执行签名验证，避免阻塞 API 事件循环。

插画模型 POST 也改为流式读取，明确设置连接、读取、写入和连接池超时。模型结果 URL 仍只能指向 HTTPS 阿里云域名，现在同时拒绝非 443 端口、凭据和 URL fragment。下载只接受 JPEG、PNG 或 WebP，预检和流式限制 10 MiB；伪图片或损坏图片明确归类为上游输出错误，不再误报成用户输入错误。授权密钥不会发送给结果文件地址，3xx／4xx／5xx 正文不会进入公共错误。

验证结果：新增 16 个出站边界测试；相关定向回归 72 项通过；完整 BFF 回归 454 项通过，0 失败，0 警告。报告：`backend-outbound-provider-targeted-20261112.xml`、`backend-outbound-provider-full-20261112.xml`。

本批没有修改正式前端、接口形状或算法生成逻辑。尚未使用真实 Google／Apple 身份、真实付费插画服务、Mac/Xcode、签名、TestFlight 或真机执行线上验收。
