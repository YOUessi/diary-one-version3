# 同事打包入口

R31 继续补齐 R30 中被后续合并覆盖的算法链路。正式打包入口仍是同级 `nexleap-native-integrated`，最终前端基线仍是同级 `nexleap-1029-main`；两者相对 R30 均未修改。R31 本机结果：BFF 696 项通过、7 项跳过；Direct VLM/容量/Sydney 55 项通过；Windows 检查点 31 项通过、2 项跳过；原生脚本 17 项及 24 个 subtest 通过；静态预检 9/9。算法全集 1449 项通过、28 项跳过、10 项失败，10 项共因“乃胜”源包漏交 `tests/fixtures/product_phase10_media_boundary_r518.json`，不得对外宣称算法全仓零失败。完整边界见包根目录 `R31_VERIFICATION_STATUS_20261114.json`，原始“乃胜”787 文件覆盖证据见 `NAISHENG_COVERAGE_MANIFEST_R31.json`。

R30 已完整收录“乃胜”787 个文件。`reference_only/naisheng_snapshot_20261114` 仅用于来源核查，不能构建、部署或替代正式前端；逐项覆盖证据见包根目录 `NAISHENG_COVERAGE_MANIFEST_R30.json`。

R29 新增完整隔离算法 SDK：`sdk/DiaryOne_Algorithms_Only_20261112`。该 SDK 不是 BFF、不是正式前端，也不是 Xcode 打包入口；它用于后端算法复用和差异追溯。主产品继续使用同级 `services` 中的已验证实现。

R28 本机结果：BFF 全量 696 项通过、7 项外部环境用例跳过；Direct VLM/容量闸门/Sydney 前置裁剪 55 项通过；原生预检 9/9、辅助脚本 17 项通过；最终前端 982 个文件逐哈希未变。算法探索性全集仍有 86 个前瞻实验测试未通过，不能把源码交付描述为算法全仓或商用发布验收完成。详细边界见包根目录 `R28_VERIFICATION_STATUS_20261114.json`。

2026-11-14 最新完整源码包为 `交付包_20261114_R28/DiaryOne_NativeIntegration_Source_20261114_R28.zip`。实际 App 打包入口仍是包内 `nexleap-native-integrated`，最终前端基线 `nexleap-1029-main` 同包保留用于完整性核验；本目录只承载后端、Worker 与算法。已合并“乃胜”后续可靠性和 Direct VLM 可选能力，但最终 Swift 产品默认仍使用精确匹配的 `native_v08` 合同。未完成 Mac 编译、签名、真实云端或真机验收。

2026-11-13 最新完整源码包为 `交付包_20261113_R19/DiaryOne_NativeIntegration_Source_20261113_R19.zip`。生产 MobileCLIP 语义分析增加 PostgreSQL 全局单槽租约，完整 BFF 回归 571 项通过；正式前端、UI 和算法模型未改。未完成真实多副本压测、MobileCLIP 质量与容量、Mac 编译、签名、云端部署或真机验收。

2026-11-13 最新完整源码包为 `交付包_20261113_R18/DiaryOne_NativeIntegration_Source_20261113_R18.zip`。生产 worker 使用每实例 Redis TTL 心跳并由 BFF 聚合容量，完整 BFF 回归 565 项通过；正式前端、UI 和算法模型未改。未完成真实 Redis 多 worker 压测、Mac 编译、签名、云端部署或真机验收。

2026-11-13 最新完整源码包为 `交付包_20261113_R17/DiaryOne_NativeIntegration_Source_20261113_R17.zip`。生产 Apple／Google OAuth 增加 PostgreSQL 全局校验租约，完整 BFF 回归 561 项通过；正式前端、UI 和算法模型未改。未完成真实平台账号、真实 token、多副本压测、Mac 编译、签名、云端部署或真机验收。

2026-11-13 最新完整源码包为 `交付包_20261113_R16/DiaryOne_NativeIntegration_Source_20261113_R16.zip`。生产 Daily Recap、拼图和插画增加 PostgreSQL 全局渲染租约，完整 BFF 回归 555 项通过；正式前端、UI 和算法模型未改。未完成真实多副本压测、付费插画、Mac 编译、签名、云端部署或真机验收。

2026-11-13 最新完整源码包为 `交付包_20261113_R15/DiaryOne_NativeIntegration_Source_20261113_R15.zip`。生产 day-revisions 上传入口增加 PostgreSQL 全局租约，完整 BFF 回归 545 项通过；正式前端、UI 和算法模型未改。未完成真实数据库迁移、多副本压测、Mac 编译、签名、云端部署或真机验收。

2026-11-13 最新完整源码包为 `交付包_20261113_R14/DiaryOne_NativeIntegration_Source_20261113_R14.zip`。生产 OTP challenge 与反滥用预算已改为 PostgreSQL 多副本共享，完整 BFF 回归 538 项通过；正式前端、UI 和算法模型未改。未完成真实数据库迁移、真实 SMTP、Mac 编译、签名、云端部署或真机验收。

2026-11-12 生产 BFF 与 Dev Lite 已统一任务查询归属并隔离历史账户 Mock。完整后端回归 412 项通过，算法生成逻辑和正式前端未改。最新完整源码包为 `交付包_20261112_R1/DiaryOne_NativeIntegration_Source_20261112_R1.zip`；未部署云端，未完成 Mac 编译、真机或真实模型质量验收。

2026-11-10 先读 [唯一原生打包与联调说明](../交付伙伴_原生集成版打包与联调_20261110.md)。正式打包工程是同级 `nexleap-native-integrated`，不再使用本目录 `apps/mobile` 或旧 Expo／EAS 步骤。最新完整后端回归 287 项通过，算法上一批受影响回归 614 项通过；打包辅助脚本 16 项及 17 个 subtest 通过。未部署云端，未完成 Mac 编译和真机验收。

2026-11-09 最新后端完整回归 269 项通过，新增结果检查点恢复，详见 [说明](../nexleap-native-integrated/docs/V4_WORKER_RESULT_CHECKPOINT_20261109.md)。部署 worker 时需包含新增 result_checkpoint.py，更新后的 worker 模块已全部登记。正式前端未改，尚未部署云端；对象存储与数据库同时失败时仍可能重复生成，须保留真实故障恢复验收。

2026-11-09 后端完整回归更新为 262 项通过，包含 worker 状态刷新和临时目录创建失败保存，见 [修复说明](../nexleap-native-integrated/docs/V4_WORKER_EXECUTION_RECOVERY_20261109.md)。正式前端未改，最新后端尚未部署云端，PostgreSQL 多 worker 实际并发仍需验收。

2026-11-09 后端完整回归更新为 257 项通过，新增算法容量与就绪检查，见 [验证说明](../nexleap-native-integrated/docs/V4_ALGORITHM_CAPACITY_READINESS_20261109.md)。部署后必须分别核对 /health 与 /ready，存活不代表容量匹配。当前仅为本地修改，尚未部署云端；正式前端仍保持基线。

2026-11-09 后续算法更新为 REGION_ACTIVITY_THEME_GROUPS_V08_R6_03，事实引用容量修复后受影响回归 589 项通过，见 [修复与验证](../nexleap-native-integrated/docs/V4_REFERENCE_CAPACITY_20261109.md)。仅为本地代码状态，未部署云端。正式原生工程仍从同级 nexleap-native-integrated 编译和联调。

2026-11-09 最新正式前端接入与验证以同级 [集成工程](../nexleap-native-integrated/README.md) 为准。范例读取已修复至算法 REGION_ACTIVITY_THEME_GROUPS_V08_R6_02，受影响算法测试 578 项通过，尚未部署云端；原生接入未完成 Mac 编译和真机验收。下文 Expo、历史 UI 和旧打包记录不代表最新原生工程已经发布。

2026-10-25 最新 UI 补修和测试结果见 [继续测试与 UI 补修记录](docs/releases/version4/ui-test-followup-2026-10-25.md)。请从当前 version4.0 源码重新构建，新增的本地开关素材已通过 iOS 导出。导出不是签名包，全页真机截图仍需验收。账号、删除恢复及资源控制的待修项见 [商用准备复核](docs/releases/version4/commercial-readiness-review-2026-10-25.md)。

2026-10-25 本地前端、后端和算法继续修改。请先阅读 [最新复核记录](docs/releases/version4/full-stack-audit-2026-10-25.md) 和 [前端 Figma 对照记录](docs/releases/version4/frontend-figma-2026-10-25.md)。现有 TestFlight 和线上服务不因本地修改而自动更新；不要将历史 build 4 的归档证据当作这些修改已经发布的证明。

2026-10-24 默认索引已更新为地点、家庭与运动首版试验库。请优先阅读 [参考库首版交付](docs/features/scene-reference-library-v1.md)，其中包含实际启用的 26 类、待补充类别、质量限制、服务器拷贝目录和开关。现有线上服务和 build 4 不包含本次新增内容。

2026-10-23 新增了 [MobileCLIP 地标检索试验功能](docs/features/mobileclip-reference-retrieval.md)。请先按该文档部署并核对 BFF、算法和参考库，再构建新包。已有 build 4 不包含本次改动，不能直接拿旧包测试新接口。

2026-11-10 最新修改及验收边界请先阅读 [当前正式接入现状](../README_正式前端接入现状.md)、[V08 后端发布校验](../nexleap-native-integrated/docs/V4_BACKEND_PUBLICATION_ALIGNMENT_20261110.md) 和 [高光归属对齐](../nexleap-native-integrated/docs/V4_HIGHLIGHT_PARENT_ALIGNMENT_20261110.md)。最新完整后端回归 287 项通过；算法上一批受影响回归 614 项通过，本批未改算法生成逻辑。正式前端未改，未部署云端；原生编译与真机验收尚未完成。此前修复记录保留。

请阅读当前 [README](README.md) 和 [TestFlight 打包详细步骤](docs/TestFlight打包详细步骤.md)。本文件仅保留为旧链接入口；当前版本状态、云端版本和未完成验收以最新正式接入现状为准，旧打包步骤不能替代当前接入工程说明。
