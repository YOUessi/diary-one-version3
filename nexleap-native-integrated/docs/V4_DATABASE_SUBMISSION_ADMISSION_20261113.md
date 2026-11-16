# 生产上传入口 PostgreSQL 全局并发闸门

日期：2026-11-13

最终前端实际调用 `POST /v1/day-revisions` 上传 manifest、特征和帧文件。此前生产 BFF 已在读取 multipart 前使用 `Semaphore(2)` 限制资源占用，但该限制只在单个进程内有效；多 worker 或多副本会分别放行两个大上传。

本批没有新增或修改前端接口。生产环境在保留原进程内闸门的同时，新增 PostgreSQL `service_admission_gates` 与 `service_admission_leases`。每个上传请求必须先取得 `day_revision_submission` 的全局租约，才会解析或落盘 multipart；全部副本合计最多两个。闸门行锁串行计算有效租约，数据库不可用时返回 503 并失败关闭，全局满载时在读取请求文件前返回 429。

租约默认 15 分钟并每 60 秒续期；正常完成、校验失败、存储失败和请求取消都会在 `finally` 中释放。进程崩溃无法执行释放时，过期租约会在下一次申请时回收，避免永久占位。释放故障不会覆盖已经成功提交的 job 响应，残留租约仍有有界 TTL。Dev Lite 继续使用自身的本地资源闸门。

Schema 版本由 6 升至 7。新增 7 个测试场景；提交、额度、补偿和资源边界定向回归 131 项通过，完整 BFF 回归 545 项通过，0 失败。报告：`backend-database-admission-targeted-20261113.xml`、`backend-database-admission-full-20261113.xml`。

本批没有修改最终前端、正式 UI 或算法模型。尚未完成真实 PostgreSQL migration、多 BFF 副本并发压测、反向代理大请求验证、云端部署、Mac/Xcode、签名和真机验收；这些不能写成已完成。Daily Recap 与分享图片的全局渲染闸门仍需按相同原则逐项迁移。
