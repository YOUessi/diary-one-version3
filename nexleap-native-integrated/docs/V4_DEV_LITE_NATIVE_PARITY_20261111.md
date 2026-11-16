# Dev Lite 原生接口与算法契约补齐

## 本轮解决的断点

正式原生前端在提交素材前依次调用 `/ready` 和 `/health`，要求数据库、存储、算法与 worker 均就绪，并核对 V08 policy、修订号、产品预览路径和单任务容量。Dev Lite 此前只有旧形状的 `/health`，把算法信息嵌在 `x02.detail`，缺少 `/ready`、worker、上传和回顾容量；即使本机 X02 已运行，正式前端仍会判定后端不兼容。

Dev Lite 也只有验证码申请、验证和 OAuth，缺少正式前端已调用的会话恢复与单设备退出。账号删除服务所需的删除接口、丢失响应后的回执查询和账号 scope 轮换同样缺失，导致无 Docker 环境无法完整联调登录生命周期。

## 后端接口

- `/health` 与生产 BFF 使用相同的原生可读字段：`deployment_revision`、扁平的 `x02` 契约、worker 状态、`NATIVE_SINGLE_JOB_V2` 上传容量及 `NATIVE_RECAP_V2` 回顾容量。算法返回的任意额外字段和异常详情不透传给手机。
- `/ready` 分别报告本地状态文件、素材目录、准确算法契约和进程内 worker。fixture 或 mock 结果不能让算法检查变为就绪。
- `GET /v1/auth/session` 返回服务器持久化的账号 scope；`POST /v1/auth/logout` 只撤销当前设备，不影响同账号其他设备。
- `DELETE /v1/account` 只接受真实用户会话，处理中任务存在时返回 409。完成或失败的本人任务目录、修订索引、配额、验证码、所有会话和账号 scope 会被清理。
- `POST /v1/account/deletion-status` 使用 256 位随机能力值确认已提交删除，能力值本身不落盘，响应禁止缓存；已使用能力不能删除后来重新注册的账号。

## 算法调用

Dev Lite 在上传任何图片并产生模型调用前，要求算法 `/health` 同时声明 `EXPERIENCE_HIGHLIGHTS_NATURAL_COPY_V08`、`REGION_ACTIVITY_THEME_GROUPS_V08_R6_06`、`DIARY_ONE_X02_PRODUCT_PREVIEW_V01`、固定产品路径及完整上传容量。缺失、旧版本或替代路径立即失败；不能跟随健康响应中的任意路径。健康预检超时为 5 秒，实际生成继续使用长任务超时。

这次没有修改 V08 的聚类、选图、事实核验或文案生成逻辑。补齐的是正式前端到算法服务之间的能力握手和调用边界，不能据此声称算法内容质量已经通过真实素材验收。

## 验证与边界

新增 11 项测试，覆盖健康结构、就绪成功与旧修订/旧容量失败、会话恢复、多设备退出、账号删除、处理中拒绝、删除回执，以及旧算法/替代路径在 POST 前拒绝和准确路径调用。完整后端回归 401 项通过，报告为 `backend-dev-lite-native-parity-full-20261111.xml`。

Dev Lite 仍是单节点本地替代环境，不提供 PostgreSQL 事务、MinIO 版本删除、Redis 队列租约或多 worker 并发证明。尚未启动真实 X02、未产生真实模型调用，未部署云端，也未完成 Mac 编译和真机联调。
