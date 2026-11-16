# 生产 Recap 与分享图片 PostgreSQL 全局渲染闸门

日期：2026-11-13

最终前端实际调用 Daily Recap 视频、拼图和插画三条分享接口。此前生产 BFF 已在解析 multipart 前使用本地 semaphore，但每个进程和副本拥有独立计数；扩容后可能同时启动多组 FFmpeg、Pillow 和付费插画请求。

本批没有新增或修改前端接口。生产 BFF 复用 PostgreSQL admission lease：`daily_recap_render` 在全部副本间最多 1 路，`share_image_compose` 在拼图与插画两条接口之间合计最多 2 路。请求必须同时取得本地槽位和数据库租约后才会读取 multipart；数据库不可用时返回 503 并失败关闭，全局满载时返回原有 429 busy 语义。

正常完成、校验失败、供应商失败和请求取消都会释放租约；进程崩溃时由 TTL 与心跳机制回收。生产 FastAPI app 有显式 `production_bff` 标记，Dev Lite app 明确标记为 false，因此 Dev Lite 即使共享模块也只使用自己的本地资源闸门，不依赖 PostgreSQL 渲染租约。

本批沿用 Schema 版本 7，没有新增表。新增 10 个测试场景；Recap、拼图、插画、供应商与资源边界定向回归 90 项通过，完整 BFF 回归 555 项通过，0 失败。报告：`backend-database-render-admission-targeted-20261113.xml`、`backend-database-render-admission-full-20261113.xml`。

本批没有修改最终前端、正式 UI 或算法模型。尚未完成真实 PostgreSQL 多副本压测、真实 FFmpeg 主机容量测试、真实付费插画验收、云端部署、Mac/Xcode、签名和真机验收；这些不能写成已完成。
