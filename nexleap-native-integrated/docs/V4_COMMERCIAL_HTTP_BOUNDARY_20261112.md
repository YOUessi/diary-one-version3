# 商用 HTTP 边界加固

日期：2026-11-12

## 完成项

- 生产 BFF 与 Dev Lite 默认关闭 CORS；原生 iOS 不依赖 CORS。
- 需要 Web 联调时，仅接受 `CORS_ALLOWED_ORIGINS` 中逗号分隔的显式 HTTP(S) Origin；拒绝 `*`、用户信息、路径、查询和片段。
- 跨域白名单只开放产品使用的 GET、POST、DELETE、OPTIONS 及有限请求头。
- `/v1/*`、`/health`、`/ready` 统一返回 `Cache-Control: no-store`、`Pragma: no-cache`、`X-Content-Type-Options: nosniff`、`Referrer-Policy: no-referrer` 和 `X-Frame-Options: DENY`。
- 任务内部异常仍保存在服务端诊断中，但账户和实验客户端只收到稳定的 `Cloud processing failed`，不再泄露模型响应、文件路径或内部异常文本。

## 验证

- 新增 3 项商用 HTTP 边界测试。
- 定向回归 49 项通过。
- 完整 BFF 回归 418 项通过，0 失败。
- JUnit：`backend-commercial-http-boundary-full-20261112.xml`。

本批未修改最终前端、算法生成逻辑或接口 JSON 字段。未执行云端部署、Mac 编译、签名或真机验收。
