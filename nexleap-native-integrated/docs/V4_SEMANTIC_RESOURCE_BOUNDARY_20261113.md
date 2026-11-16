# MobileCLIP 语义分析资源与输出合同边界

日期：2026-11-13

`POST /v1/evidence/semantic-analyze` 现在在读取上传文件和初始化模型前取得单进程语义分析槽，最多等待 5 秒。模型槽饱和时返回稳定的 429、`semantic_analyzer_busy` 和 `Retry-After: 5`，不会读取探针、解码图片或加载 MobileCLIP。不可取消的 Pillow／模型线程在客户端取消请求后会先安全结束，再释放分析槽，避免后台推理仍在运行时放大 CPU、内存和模型并发。

模型初始化的意外异常统一映射为 503 `semantic_analyzer_unavailable`，不向客户端暴露 checkpoint 路径或内部错误。推理成功响应在出站前执行严格合同校验：顶层必须为对象；`modelId` 为 1–128 字符；`degraded` 必须为布尔值；结果数量必须与上传探针数量一致；每个向量包含 1–4096 个有限数值且拒绝布尔值；分类最多 32 项，标识符为 1–128 字符，置信度必须是 0–1 的有限数值。不合格模型输出统一返回稳定的 500 `semantic_analysis_failed`。

`POST /v1/evidence/semantic-route` 的审计元数据同步增加边界：时长和时间点最大 24 小时，profile/model 标识最大 128 字符，向量及亮度、暗像素比例、清晰度只接受有限数值，质量原因最多 32 项且每项 1–128 字符。生产 BFF 与 Dev Lite 继续复用同一语义路由实现；每个应用仅注册一次正式 `/v1/evidence/semantic-analyze` 路径。

验证结果：新增 13 个语义资源与合同测试场景；相关定向回归 35 项通过；完整 BFF 回归 496 项通过，0 失败。报告：`backend-semantic-resource-boundary-targeted-20261113.xml`、`backend-semantic-resource-boundary-full-20261113.xml`。

本批没有修改最终前端、正式 UI 或算法模型本身。并发槽是单 API 进程边界，多副本部署仍需要全局调度和内存限制；真实 MobileCLIP checkpoint 的模型质量、生产压力、Mac/Xcode、签名、TestFlight 和真机尚未验收。
