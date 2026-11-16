# 任务结果公开响应预算

日期：2026-11-13

原生客户端对普通 JSON 响应执行固定 16 MiB 上限。X02 算法入站结果本身同样最多 16 MiB，但 worker 在其上增加 `_publish`，任务查询还会增加 job、状态及版本字段；因此刚好接近算法上限的合法 JSON 过去可能在服务端成功持久化，却必然被 App 作为超大响应拒绝。

生产 worker 与 Dev Lite 现在对最终公开 result 执行 15 MiB 紧凑 UTF-8 JSON 预算，保留至少 1 MiB 给发布回执、任务响应包装和未来兼容字段。超过预算、包含非有限数值或无法稳定 JSON 序列化的结果会转换为小型失败回执，`publish_admit=false`、`fail_job=true`，不会保存或返回原始超大内容，也不会进入成功状态或结果检查点。

生产与 Dev Lite 的任务查询同时保护历史数据：升级前已经存在的超大或不可序列化结果会按稳定失败状态返回，省略 `result` 与 `publish`，避免旧数据继续制造超过客户端边界的响应。账号归属和历史 Mock 隔离规则保持不变。

验证结果：新增 3 个结果边界场景，覆盖新结果降级、生产旧结果隔离和 Dev Lite 旧结果隔离。相关定向回归 81 项通过；完整 BFF 回归 513 项通过，0 失败。报告：`backend-job-result-boundary-targeted-20261113.xml`、`backend-job-result-boundary-full-20261113.xml`。

本批没有修改最终前端、正式 UI 或算法模型。真实 PostgreSQL 历史数据规模、生产响应压缩／代理行为、云端部署、Mac/Xcode、签名、TestFlight 和真机尚未验收。
