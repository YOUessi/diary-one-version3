# 最终前端逐项后端与功能接口对齐

日期：2026-11-12

唯一前端基线：`nexleap-1029-main`

实际打包入口：`DiaryOneNativeIntegrated -> DiaryOneInternalApp -> V4NativeRuntime`

## 最终结论

以最终前端源码逐项反查后，产品入口使用的 16 条网络接口均已在 `diary-one-version3--4` 生产 BFF 实现，并在 Dev Lite 有对应联调能力。接口清单、实际 FastAPI OpenAPI 路由和原生适配器由回归测试强制保持相等；以后任何一端增加或删除接口但未同步决策，测试会失败。

正式页面结构未改。照片导入、原始素材账本、搜索、笔记、反馈、收藏、显示/语言偏好、详情媒体播放、系统分享和保存相册是最终前端明确的本机能力，不应为了“接口数量”虚构服务器端点。

## 16 条产品网络接口

| 功能 | 接口 | 状态 |
| --- | --- | --- |
| 健康与容量 | `GET /health` | 生产 BFF、Dev Lite 已实现 |
| 依赖就绪 | `GET /ready` | 生产 BFF、Dev Lite 已实现 |
| 邮箱验证码申请 | `POST /v1/auth/otp/request` | 已实现 |
| 邮箱验证码登录 | `POST /v1/auth/otp/verify` | 已实现 |
| Apple/Google token 交换 | `POST /v1/auth/oauth` | 后端已实现；平台配置待同事/账号方完成 |
| 会话恢复 | `GET /v1/auth/session` | 已实现 |
| 单设备退出 | `POST /v1/auth/logout` | 已实现 |
| 账号删除 | `DELETE /v1/account` | 服务与恢复链路已实现；冻结页面无入口 |
| 删除回执恢复 | `POST /v1/account/deletion-status` | 已实现 |
| 日期素材提交 | `POST /v1/day-revisions` | 已实现 |
| 任务查询与 Chapter/Aha 返回 | `GET /v1/jobs/{job_id}` | 已实现并做账户隔离 |
| 每日回顾视频 | `POST /v1/share/daily-recap/render` | 已实现 |
| 拼图 | `POST /v1/share/collage/render` | 已实现；冻结页面无生成入口 |
| 插画 | `POST /v1/share/illustrated/render` | 已实现；冻结页面无生成入口 |
| 可选语义诊断 | `POST /v1/evidence/semantic-analyze` | 已实现 |
| 语义路由审计 | `POST /v1/evidence/semantic-route` | 已实现 |

## 最终前端中的 Internal 协议

`JobServiceClient.swift` 还声明六条 Cloud Job v0.2 Internal 调试协议：`/v1/service-info`、`POST /v1/jobs`、attempt 查询/取消、旧 job DTO 和独立 result 下载。它们没有被当前产品入口组合，固定的是旧 R2 算法源哈希和结果 schema，与当前 V08 R6_06 不兼容。它们已全部登记为 Internal-only，不能把当前 `/v1/day-revisions` 或产品 job DTO 伪装成旧协议，否则前端的哈希和严格 JSON 校验会正确拒绝。

## 仍需外部完成

- Apple/Google 开发者后台、客户端 ID、entitlements 与真实授权。
- 硬件配对/同步：当前没有硬件和协议，不能由 BFF 猜测实现。
- 推送通知：最终前端当前只有本机偏好，没有 APNs 注册合同。
- 正式隐私政策和服务条款 URL 与法务确认。
- Mac 上安装 Pods、Xcode 编译、签名、Archive、真机完整链路和 TestFlight。
- 云端部署 BFF/worker/算法，并用真实账号、真实素材和真实模型验收。

## 验证

- 新增最终前端逐项覆盖测试 3 项。
- 定向对齐回归 42 项通过。
- 完整 BFF 回归 415 项通过，0 失败。
- 正式前端基线保护继续核对 982 个源码、237 个批准 UI 文件及 Xcode 工程。
- JUnit：`backend-formal-frontend-alignment-full-20261112.xml`。

这份结论是源码与本机回归证据，不是 Mac 构建、云端部署或真机验收回执。
