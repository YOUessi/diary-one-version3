# 语义分析返回与最终前端契约对齐

日期：2026-11-13

本批重新从实际打包入口 `DiaryOneNativeIntegrated -> DiaryOneInternalApp -> V4NativeRuntime` 和 Swift 调用点提取网络路径，再与生产 BFF OpenAPI 路由逐项比较。实际产品入口的 16 条网络调用均有对应生产路由；没有为本机能力或 Internal 调试协议虚构服务器接口。

逐字段检查发现一项真实返回契约缺口：最终前端 `V4BackendServices.SemanticAnalysis.validate` 只接受 512 维、全部为有限数且不能全零的 MobileCLIP 向量，后端原先允许 1–4096 维和全零向量。这会让异常模型适配器得到后端成功响应、随后被前端拒绝。

生产 BFF 与 Dev Lite 共用的语义分析校验现已固定为 512 维，并拒绝 NaN、无穷值和全零向量。正常 MobileCLIP S0 的 512 维输出保持不变；不兼容模型漂移会在后端转换成稳定的语义分析失败，不再把不可用结果发给客户端。

路由守护测试也从仅比较人工清单，补强为直接读取 `V4BFFClient.swift`、`V4BackendServices.swift`、`V4DailyRecapService.swift` 和 `V4NativeRuntime.swift` 的真实 `path:` 调用点，并与登记清单、FastAPI OpenAPI 路由集合保持一致。新增跨语言断言固定 512 维与非零规则。

验证结果：本批新增 4 个校验场景；定向回归 35 项通过，完整 BFF 回归 525 项通过，0 失败。报告：`backend-semantic-frontend-contract-targeted-20261113.xml`、`backend-semantic-frontend-contract-full-20261113.xml`。

本批没有修改最终前端、正式 UI 或算法模型。真实 MobileCLIP 模型质量、云端部署、Mac/Xcode 编译、签名、TestFlight 和真机仍未验收。
