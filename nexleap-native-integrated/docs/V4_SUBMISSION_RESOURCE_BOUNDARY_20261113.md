# Day Revision 主上传资源门禁

日期：2026-11-13

正式主链路 `POST /v1/day-revisions` 现在会在调用 `request.form()`、解析 multipart、创建临时上传文件及读取最多 128 MiB 证据之前取得提交槽。生产 BFF 单进程最多同时处理 2 个提交，Dev Lite 保留其单提交串行一致性；队列最多等待 5 秒，饱和时统一返回 429 `day_revision_submission_busy` 和 `Retry-After: 5`。

槽位覆盖 multipart 解析、输入校验、幂等判定、额度处理、对象存储／本地存盘和持久化提交的完整请求生命周期。正常完成、解析失败、校验失败、存储异常及请求取消均通过 `finally` 释放槽位；生产链路原有的不可取消对象存储线程排空、未知数据库提交结果保护、额度补偿和证据清理逻辑保持不变。

验证结果：新增 4 个提交资源边界测试，分别覆盖生产与 Dev Lite 的“饱和时不调用 multipart 解析器”和“解析失败释放槽位”。相关定向回归 112 项通过；完整 BFF 回归 502 项通过，0 失败。首次并行生成定向 JUnit 时，既有三进程会话文件原子替换测试在 Windows 出现一次 `WinError 5`；新的独立临时目录串行重跑 112 项全部通过，全量回归中的同项也通过。有效报告：`backend-submission-resource-boundary-targeted-20261113.xml`、`backend-submission-resource-boundary-full-20261113.xml`。

本批没有修改最终前端、正式 UI 或算法模型。提交门禁仍是单 API 进程边界；反向代理连接限额、多副本全局上传调度、真实对象存储吞吐、生产压力、云端部署、Mac/Xcode、签名、TestFlight 和真机尚未验收。
