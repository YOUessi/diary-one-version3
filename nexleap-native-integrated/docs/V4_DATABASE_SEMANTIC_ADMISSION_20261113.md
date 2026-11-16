# 生产 MobileCLIP PostgreSQL 全局语义分析闸门

日期：2026-11-13

最终前端实际调用 `POST /v1/evidence/semantic-analyze` 获取固定 512 维 MobileCLIP 特征。此前模型初始化和推理只有单进程 `Semaphore(1)`；多个 BFF 副本可能同时加载模型、执行 CPU 推理并解析大批探针。

生产 Evidence Router 现在显式注册且只注册一次 `semantic-analyze` 与 `semantic-route`。生产 `semantic-analyze` 在读取 multipart 前同时取得本地模型槽位和 PostgreSQL `semantic_analyzer` 全局单槽租约；数据库不可用时返回 503 并失败关闭，全局满载时保留原有 429 `semantic_analyzer_busy`。正式 BFF 标记与 `APP_ENVIRONMENT=production` 同时成立时才启用数据库租约，独立测试 App 和 Dev Lite 不连接生产闸门。

解析失败、输入拒绝、模型初始化失败、推理失败和正常完成都会释放租约。向量维度、有限数、非全零和分类输出合同没有改变；`semantic-route` 仍是无模型推理的有界审计路径。

本批沿用 Schema 版本 7，没有新增表。新增 6 个测试场景；语义租约、Schema、正式前端合同和能力覆盖定向回归 75 项通过，完整 BFF 回归 571 项通过，0 失败。报告：`backend-database-semantic-admission-targeted-20261113.xml`、`backend-database-semantic-admission-full-20261113.xml`。

本批没有修改最终前端、正式 UI 或算法模型。尚未完成真实 PostgreSQL 多副本压测、真实 MobileCLIP 质量与主机容量测试、云端部署、Mac/Xcode、签名和真机验收；这些不能写成已完成。
