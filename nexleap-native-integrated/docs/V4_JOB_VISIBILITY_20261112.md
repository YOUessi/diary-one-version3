# 任务查询归属与历史 Mock 隔离

日期：2026-11-12

## 结论

生产 BFF 与 Dev Lite 的 `GET /v1/jobs/{job_id}` 现在执行一致的查询归属规则：账户会话只能读取同一标准化邮箱拥有的任务；实验 API token 和开放实验调用只能读取没有 `owner_email` 的任务。即使误开启实验认证，实验凭证也不能读取账户任务。

查询出口同时隔离升级前已经持久化的账户 Mock 结果。账户任务只要带有当前 `dev_lite_fallback` 标记或历史 `_publish.is_mock_fallback` 标记，接口就按终态失败返回，不下发 `result` 或旧的发布准入信息。这样旧数据库或 Dev Lite 磁盘里的合成 Chapter 不会在升级后继续进入正式前端。

无归属实验任务仍保留原有显式 Mock 查询能力。本批没有改变模型调用、V08 R6_06 生成逻辑、上传接口字段或正式前端页面。

## 行为矩阵

| 调用者 | 任务归属 | 结果类型 | 查询行为 |
| --- | --- | --- | --- |
| 账户会话 | 同一账户 | 真实或诚实空结果 | 按持久化状态返回 |
| 账户会话 | 同一账户 | 历史 Mock | 返回 `failed`，不返回 `result` / `publish` |
| 账户会话 | 其他账户或无归属 | 任意 | 404 |
| 实验 API token / open | 有账户归属 | 任意 | 404 |
| 实验 API token / open | 无归属 | 显式实验 Mock 或真实结果 | 按持久化状态返回 |

404 统一隐藏任务是否存在，避免归属信息泄露。历史 Mock 隔离发生在响应出口，不把旧合成内容重新解释为真实算法结果。

## 修改位置

- `diary-one-version3--4/services/bff/shared/job_visibility.py`
- `diary-one-version3--4/services/bff/shared/result_admit.py`
- `diary-one-version3--4/services/bff/bff/routes/jobs.py`
- `diary-one-version3--4/services/bff/dev_lite/app.py`
- `diary-one-version3--4/services/bff/tests/test_refactor_safety.py`
- `diary-one-version3--4/services/bff/tests/test_dev_lite_native_parity.py`

## 验证

- 新增 7 个测试情形。
- 定向回归：56 项通过。
- 完整 BFF 回归：412 项通过，0 失败；2 条既有 FastAPI `on_event` 弃用提示。
- JUnit 报告：`backend-job-visibility-full-20261112.xml`。

## 未验证范围

- 未部署云端，未核对线上历史数据数量或实际环境变量。
- 查询时不会删除或重写历史 Mock 数据；接口仅阻止其继续发布。后续如需物理清理，必须先做数据库与对象存储备份和范围核对。
- 未调用真实模型验证质量；算法生成逻辑本批未改。
- 未完成 Mac 编译、签名、TestFlight 或真机验收。
