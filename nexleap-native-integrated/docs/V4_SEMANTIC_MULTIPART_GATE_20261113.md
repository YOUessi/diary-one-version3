# MobileCLIP multipart 前置资源门禁

日期：2026-11-13

`POST /v1/evidence/semantic-analyze` 的单进程分析槽现在位于 multipart 解析之前。模型槽饱和时，生产 BFF 和 Dev Lite 会在调用 `request.form()`、读取探针或由 Starlette 创建临时上传文件之前，返回稳定的 429 `semantic_analyzer_busy` 和 `Retry-After: 5`。这补上了仅在推理函数内部限流时仍可能接收、解析或落盘最多 32 MiB 探针的资源缺口。

取得槽位后，multipart 字段检查、JPEG 读取、Pillow 解码、模型加载和推理都处于同一个槽位生命周期内。multipart 解析或字段校验异常、正常完成、模型异常和请求取消都会通过 `finally` 释放槽；不可取消的后台解码／推理线程仍按上一批规则安全排空后再释放。

验证结果：在上一批 13 个语义资源与合同场景上新增 2 个前置门禁测试，分别证明饱和时不会调用 multipart 解析器、解析器异常后不会泄漏槽位。相关定向回归 37 项通过；完整 BFF 回归 498 项通过，0 失败。报告：`backend-semantic-multipart-gate-targeted-20261113.xml`、`backend-semantic-multipart-gate-full-20261113.xml`。

本批没有修改最终前端、正式 UI 或算法模型本身。此门禁仍是单 API 进程边界；反向代理请求体上限、多副本全局队列、真实 MobileCLIP 模型质量、生产压力、Mac/Xcode、签名、TestFlight 和真机尚未验收。
