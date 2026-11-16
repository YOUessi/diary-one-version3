# Diary One Server

2026-11-12 生产 BFF 与 Dev Lite 已统一任务查询归属：账户只读自己的任务，实验凭证只读无归属任务；升级前持久化的账户 Mock 按失败返回且不下发结果。完整后端回归 412 项通过，算法生成逻辑未改。它仍是本地验证结果，未替代云端数据库、对象存储、队列或真实模型验收。

2026-11-09 恢复一致性：失败任务也执行严格幂等复用。同一编号和输入返回原任务，主动重新生成必须使用新 day_revision_id；输入改变或旧指纹不可核对时返回 409。完整回归 229 项通过。详情见 [恢复一致性说明](../../../nexleap-native-integrated/docs/V4_RECOVERY_CONSISTENCY_20261109.md)。本轮尚未部署云端。

2026-11-09 单任务扩容：与正式原生接入版及算法对齐至最多 240 素材、512 帧，保留 128 MiB 请求上限。必须同时更新 BFF、worker 和算法；原生会校验两端 NATIVE_SINGLE_JOB_V2 容量声明。说明与验证范围见 [本轮交付记录](../../../nexleap-native-integrated/docs/V4_EXPANDED_UPLOAD_20261109.md)。尚未部署到云端。

2026-10-24 更新：默认仅用户会话可以访问受保护接口。修复内容、122 项回归结果及部署注意事项见 [后端与接口修复记录](../../docs/releases/version4/backend-interface-fixes-2026-10-24.md)。本地调试需要共享令牌时显式使用 `-AllowLabAuth`；正式环境保持 `ALLOW_LAB_AUTH=false`。

商用形态后端：**BFF（FastAPI）+ 异步 Worker + PostgreSQL + Redis + MinIO（S3 兼容）**。

App 在 monorepo：`apps/mobile`。真相源目录：`services/bff`（本目录）。

## 架构

```text
apps/mobile (Expo)
    │  POST /v1/day-revisions (multipart)
    │  GET  /v1/jobs/{id}
    │  POST /v1/auth/otp/* · /v1/share/daily-recap/render
    ▼
BFF :8790 ──► PostgreSQL (jobs)
    │         MinIO (evidence bundles)
    └── Redis queue ──► Worker ──► X02 (:8787)
```

## 推荐：无 Docker 内测（Expo Go）

```powershell
cd E:\AI耳机\diary-one\services\bff
.\scripts\start-dev-lite-background.ps1   # 或 start-dev-lite.ps1 -Adapter fixture
.\scripts\smoke-dev-lite.ps1
.\scripts\smoke-recap.ps1                 # 需本机 ffmpeg
.\scripts\stop-dev-lite.ps1               # 停 8787/8790
```

真云：先 `.\scripts\set-dashscope-key.ps1`，再 `start-dev-lite.ps1`（默认 qwen）。

手机默认通过邮箱或第三方登录。仅在显式开启 `-AllowLabAuth` 的本地实验环境，才使用配置的共享 Token；默认关闭共享访问。

## Docker 量产栈

**前提：** Docker Desktop = Running，且 **WSL2** 已启用（否则 `docker` 会挂起）。

```powershell
cd E:\AI耳机\diary-one\services\bff
copy .env.example .env   # 仅首次
.\scripts\up-docker-stack.ps1
# 或手动：
# docker compose up -d --build
# docker compose run --rm bff python -m shared.db_init
# .\scripts\smoke-docker.ps1
```

停栈：`docker compose down`  
日志：`docker compose logs -f bff worker`

宿主机改代码不重建镜像：

```powershell
.\scripts\start-bff.ps1
.\scripts\start-worker.ps1
```

更多：`docs/EXPO_GO_DEV_LITE.md` · `docs/DEPLOY.md` · 仓库根 `docs/BACKEND_ROADMAP.md`。

## 环境变量

见 `.env.example`（含 `SMTP_*`、`EXPOSE_OTP_IN_RESPONSE`）。

## 目录

| 路径 | 说明 |
|------|------|
| `bff/` | 对外 HTTP API |
| `worker/` | 队列消费、调 X02 |
| `shared/` | 配置、DB、OTP、sessions、recap |
| `dev_lite/` | 无 Docker 联调 BFF |
| `scripts/` | start/stop/smoke |
