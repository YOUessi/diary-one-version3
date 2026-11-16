# 真实账户与 Mock 预览隔离

日期：2026-11-11

## 结论

生产 worker 与 Dev Lite 现在都把 Mock Chapter 回退限制为“显式开启 `ALLOW_MOCK_PREVIEW` 且任务没有 `owner_email`”的无归属实验任务。只要任务属于真实账户，即使部署环境误把 `ALLOW_MOCK_PREVIEW=true`，算法返回空结果或抛出异常时也不会生成、保存或发布合成 Chapter。

这项修改只收紧失败回退边界，没有改变 V08 R6_06 的算法生成、证据选择、章节组织或发布校验逻辑，也没有改变原生前端页面与接口字段。

## 行为边界

| 任务类型 | `ALLOW_MOCK_PREVIEW` | 算法空结果或异常 | 最终行为 |
| --- | --- | --- | --- |
| 有 `owner_email` 的账户任务 | `true` 或 `false` | 空结果 | 保留诚实空结果并进入既有准入/失败处理，不替换为 Mock |
| 有 `owner_email` 的账户任务 | `true` 或 `false` | 异常 | 保存既有终态失败，不替换为 Mock |
| 无 `owner_email` 的实验任务 | `true` | 空结果或异常 | 允许使用既有 Mock 预览回退 |
| 无 `owner_email` 的实验任务 | `false` | 空结果或异常 | 不使用 Mock 回退 |

生产 worker 和 Dev Lite 都在进入空结果替换、结果准入及异常回退前计算同一条件，配置误开不能越过账户归属约束。

## 修改位置

- `diary-one-version3--4/services/bff/worker/processor.py`
- `diary-one-version3--4/services/bff/dev_lite/app.py`
- `diary-one-version3--4/services/bff/tests/test_worker_execution_recovery.py`
- `diary-one-version3--4/services/bff/tests/test_dev_lite_native_parity.py`

## 验证

- 定向回归：31 项通过。
- 完整 BFF 回归：405 项通过，2 条既有 FastAPI `on_event` 弃用提示。
- JUnit 报告：`backend-mock-account-isolation-full-20261111.xml`。
- 覆盖生产 worker 与 Dev Lite 的四类新增情形：真实账户异常、真实账户空结果、无归属实验任务异常、无归属实验任务空结果。

## 未验证范围

- 本批未部署到云端，未验证线上环境变量与滚动部署。
- 未调用真实模型验证生成质量；算法生成逻辑本批未改。
- 未完成 Mac 编译、签名、TestFlight 或真机验收。
- 无归属实验任务的 Mock 能力只用于显式实验环境，不能作为真实账户成功结果或上线质量证据。
