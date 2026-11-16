# 产品结果版本与最终前端契约对齐

日期：2026-11-13

最终前端 `V4ChapterRepository` 只接收 `DIARY_ONE_X02_PRODUCT_PREVIEW_V01` 与 `EXPERIENCE_HIGHLIGHTS_NATURAL_COPY_V08`。生产健康检查已经要求算法声明该版本，但 worker 的通用结果准入仍可验证历史产品策略；若算法健康响应与实际结果发生漂移，后端可能保存成功，前端随后拒绝结果。

生产 worker 和 Dev Lite 产品任务现在对非 mock 结果执行精确产品契约门禁：schema 与 policy 必须同时匹配冻结前端。错误版本转为稳定失败 `native_product_contract_mismatch`，不发布为成功任务。历史研究 schema 和显式未归属实验 mock 仍按原边界保留，未伪装成产品结果。

验证结果：新增 2 个场景，覆盖旧 V07 拒绝和精确 V08 继续进入输入绑定。定向回归 78 项通过，完整 BFF 回归 527 项通过，0 失败。报告：`backend-native-result-contract-targeted-20261113.xml`、`backend-native-result-contract-full-20261113.xml`。

本批没有修改最终前端、正式 UI 或算法模型。真实模型输出、云端部署、Mac/Xcode、签名、TestFlight 和真机尚未验收。
