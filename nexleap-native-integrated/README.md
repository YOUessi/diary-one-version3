2026-11-13 最新补齐 [生产 MobileCLIP PostgreSQL 全局语义分析闸门](docs/V4_DATABASE_SEMANTIC_ADMISSION_20261113.md)：生产语义路由显式唯一注册，读取 multipart 前取得本地槽位和数据库全局单槽租约；Dev Lite 不连接生产闸门。定向回归 75 项、完整后端回归 571 项通过；最终前端、正式 UI 和算法模型未改。最新源码包为 `交付包_20261113_R19/DiaryOne_NativeIntegration_Source_20261113_R19.zip`。

2026-11-13 已完成 [产品结果版本与最终前端契约对齐](docs/V4_NATIVE_RESULT_CONTRACT_20261113.md)：生产 worker 与 Dev Lite 只把前端固定的 PRODUCT_PREVIEW_V01 + V08 非 mock 结果发布为成功。完整后端回归 527 项通过。

2026-11-13 已完成 [语义分析返回与最终前端契约对齐](docs/V4_SEMANTIC_FRONTEND_CONTRACT_20261113.md)：从 Swift 产品调用点核对 16 条路由，并固定 MobileCLIP 512 维、有限、非全零返回门禁。完整后端回归 525 项通过。

2026-11-13 已完成 [生产每日上传额度数据库原子化](docs/V4_DATABASE_QUOTA_20261113.md)：生产 Day Revision 额度改为 PostgreSQL 事务内原子 upsert，多 BFF 副本共享 UTC 日计数；上传失败可回滚，账号删除同步清理额度。定向回归 129 项、完整后端回归 521 项通过。

2026-11-13 已完成 [多进程本地状态原子写入](docs/V4_ATOMIC_STATE_WRITE_20261113.md)：会话、OTP、本地额度、删除回执和 Dev Lite 任务状态改用进程唯一 staging、刷盘、原子替换与有限权限重试；三进程压力测试连续 5/5 轮通过。定向回归 102 项、完整后端回归 515 项通过。

# Diary One 正式前端接入工程

伙伴接手请先读 [本次唯一打包与联调说明](../交付伙伴_原生集成版打包与联调_20261110.md)。本批统一 iOS 17 依赖声明，补齐源码、依赖锁、模型与归档内容检查；归档必须显式填写未使用过的 `DIARY_ONE_BUILD_NUMBER`。辅助脚本 16 项测试及 17 个 subtest 通过，Mac 脚本语法检查通过；这些不是 Swift 编译、云端部署或真机验收回执。

2026-11-10 最新补齐 [V08 后端发布校验](docs/V4_BACKEND_PUBLICATION_ALIGNMENT_20261110.md)。后端核对封面、代表帧、选图事实、角色及最终结构，合法部分完成状态经过 worker 和任务查询后保留。完整后端回归 287 项通过，正式前端未改，尚未部署云端。

2026-11-10 最新补齐 [章节重新组织后的高光归属](docs/V4_HIGHLIGHT_PARENT_ALIGNMENT_20261110.md)。明确唯一新父章节，缺失或歧义时保留诊断并标记部分未完成，不留下旧章节关系或自动转为 Aha。受影响算法回归 614 项通过，正式前端未改，未部署云端。

2026-11-09 最新补齐 [合章、拆章后的封面角色](docs/V4_CHAPTER_COVER_ROLES_20261109.md)。每章主图标记与当前封面一致，保留其他图片的细节图、场景图用途。受影响算法回归 603 项通过，前端保护通过；本批未部署云端、未完成原生编译或真机验收。

2026-11-09 新增 [已选画面风貌分组修复](docs/V4_THEME_FRAME_EVIDENCE_20261109.md)。同一视频其他画面的事实不再进入当前展示画面的分组依据，章节其他事实保留。受影响算法回归 596 项通过，前端保护通过；未部署云端、未完成原生编译和真机验收。

本目录由正式 `nexleap-1029-main` 复制，使用接入层连接 version4 后端。原始前端保持不变，正式 UI 目录保持原始哈希。仅新增导入页的说明文字按用户授权修正。

**当前是本地集成代码，尚未完成 Mac 编译、真机联调和云端部署，不能直接视为完成验收的商用包。**

在 Mac 的本目录运行 `pod install`，先执行 `bash scripts/verify_native_integration_mac.sh` 验证。它显式使用 `NativeIntegratedDebug.xcconfig`，导入 CocoaPods 与可选登录签名配置。归档使用 `bash scripts/archive_native_integration_mac.sh`。手动打开 `DiaryOne.xcworkspace` 时选择 `DiaryOneNativeIntegrated` scheme，并配置对应的 Debug／Release xcconfig 输入。它使用原有 `DiaryOneInternal` target，原来的 `DiaryOne` scheme 不是本次真实接入入口。

后端地址是 `https://bff.diary.luxe`。本次新增邮箱登录、Keychain 会话、手机端 MobileCLIP 推理代码、证据上传、幂等重试、任务恢复和真实 Chapter 数据适配，复用原来的首页和详情。后端新增 V08 地区与自然活动分章、主题分组、范例编目和发布校验。第三方平台 SDK、超大批次汇总及其他尚未完成的模块均在接入说明中列明。

* [11 月 9 日接入进展与交付边界](docs/V4_NATIVE_ALIGNMENT_20261109.md)
* [正式页面、后端及算法逐项接入对照](docs/V4_FRONTEND_BACKEND_ALIGNMENT.md)
* [全部 16 个接口、4 个 worker 模块及算法内部路径清单](docs/V4_ALL_BACKEND_CAPABILITIES_20261109.md)
* [Apple／Google 原生授权与平台配置说明](docs/V4_NATIVE_PLATFORM_SIGN_IN_20261109.md)
* [退出接入更正、会话保护与尚未开放的功能](docs/V4_SESSION_BINDING_20261109.md)
* [特征复用、无效素材日期隔离及大批量边界](docs/V4_FEATURE_REUSE_20261109.md)
* [单任务 240 素材、512 帧容量对齐与部署要求](docs/V4_EXPANDED_UPLOAD_20261109.md)
* [失败任务幂等重传与本机恢复一致性](docs/V4_RECOVERY_CONSISTENCY_20261109.md)
* [连续导入登记、账号隔离与重开恢复](docs/V4_IMPORT_REGISTRATION_20261109.md)
* [素材提交后尚未通知接入层时的中断恢复](docs/V4_IMPORT_COMMIT_RECOVERY_20261109.md)
* [连续导入旧输入处理、回顾补生成与当前全部剩余项](docs/V4_PENDING_UPLOAD_AND_RECAP_20261109.md)
* [首页 Hero、详情 Live 与原视频接入](docs/V4_DETAIL_MEDIA_ALIGNMENT_20261109.md)
* [失败任务重开提示、重试保护与历史日期对齐](docs/V4_FAILURE_HISTORY_ALIGNMENT_20261109.md)
* [视频缓存损坏重建与原件错误区分](docs/V4_DERIVED_CACHE_RECOVERY_20261109.md)
* [完整上传请求容量、临时文件与异常响应处理](docs/V4_WIRE_RELIABILITY_20261109.md)
* [任务状态回退、迟到响应与同日版本保护](docs/V4_JOB_TRANSITIONS_20261109.md)
* [单任务异常查询隔离与循环退出时的重试唤醒](docs/V4_POLLING_ISOLATION_20261109.md)
* [协作标注范例进入编辑链路的遗漏修复与 578 项回归](docs/V4_CHAPTER_EXAMPLE_COVERAGE_20261109.md)
* [大批事实引用校验修复与 589 项算法回归](docs/V4_REFERENCE_CAPACITY_20261109.md)
* [算法容量与后端就绪检查对齐，257 项后端回归](docs/V4_ALGORITHM_CAPACITY_READINESS_20261109.md)
* [Worker 状态刷新与临时目录失败处理，262 项后端回归](docs/V4_WORKER_EXECUTION_RECOVERY_20261109.md)
* [Worker 结果检查点与恢复复用，269 项后端回归](docs/V4_WORKER_RESULT_CHECKPOINT_20261109.md)
* [删除成功回执恢复、回顾素材校验与清理](docs/V4_RECEIPT_RECAP_RELIABILITY_20261109.md)
* [账号偏好隔离、删除确认及后台任务收尾](docs/V4_ACCOUNT_LIFECYCLE_20261109.md)
* [插画与拼图的素材准备、生成、来源回执和保存服务](docs/V4_SHARE_ARTIFACTS_20261109.md)
* [初始接入说明与历史未完成项](docs/V4_NATIVE_INTEGRATION_20261101.md)
* [最新后端回归报告，244 项通过](docs/backend-regression-20261109-receipt-recap.xml)
* [本轮算法完整回归报告，含 Windows 符号链接权限失败记录](docs/algorithm-regression-20261109-capacity.xml)
* [前端源码保护核对](docs/V4_FRONTEND_INTEGRITY_REPORT.json)
* [算法回归 JUnit 报告](docs/algorithm-regression-20261101.xml)
* [原始前端说明](docs/UPSTREAM_FRONTEND_README.md)
* [模型资产来源说明](docs/MobileCLIP_ASSET_SOURCE.md)

Mac 上先执行 `bash scripts/verify_native_integration_mac.sh`，再用真实账号和素材联调。新增原生 XCTest 尚未执行。后端和算法位于同级 `diary-one-version3--4`，新接口、V08 算法和契约需要一起部署。下面保留的是原前端的历史记录，不是本轮集成版的发布或验收记录。

## 原前端历史记录

# Nexleap-1029

**2026-10-30 / 063 当前检查点：** [本机网页 Demo](http://127.0.0.1:8280/WebDemo/index.html?skipSplash=1) · [素材、首页 Live 与交接记录](docs/DEMO_MEDIA063_HANDOFF.md)。已补齐海钓、园艺、桌面拼装模型，与徒步、骑行、Citywalk 组成四天六个 Chapter；首页封面静音循环，首页短介绍与详情全文分离。本批未安装实体 iPhone。以下早期发布/安装记录保留为历史。

**Published:** [private GitHub repository](https://github.com/Nexleap-Tech/nexleap-1029). Release tag: `nexleap-1029-build-1029.1`; code commit: `09edfd0`. [Verified receipt](docs/PUBLICATION_RECEIPT_1029.json). Installed in place and launched on GD iPhone (iPhone 16 Plus) on 2026-10-29: **1.1 / 1029.1**. [Phone install receipt](docs/evidence-1029/PHONE_INSTALL_RECEIPT_1029.json). The old Demo-off preference is retained; tap Device > Explore demo content to show the bundled samples. This status supersedes any earlier publication-pending note below.

Nexleap 的 iOS 原生前端工程，采用最新 **Nexleap-1029** 设计基线，内置可编辑、播放和分享的穿戴式第一视角演示素材。SwiftUI 原生实现，不是网页 Demo 的包装。

**本版本仍是前端接入准备阶段：没有接通真实账号、后端、算法、设备、云存储购买或固件升级。** 演示画面、单元测试、模拟器测试、手机安装和真实服务联调是不同验收项，具体完成情况以本批收据为准。

发布目标是新私有仓库 [Nexleap-Tech/nexleap-1029](https://github.com/Nexleap-Tech/nexleap-1029)。[本批验收记录](docs/ACCEPTANCE_1029.md)保留实际测试与安装状态；[手机测试指引](docs/PHONE_TEST_GUIDE_1029.md)说明 Demo 入口。本次手机原位安装和启动已取得独立回执，完整真机交互验收继续进行。

## 设计与版本入口

- [当前 Figma 设计副本](https://www.figma.com/design/wAN41az3LOhcp2Jb1peZqv/Nexleap-1029)：文件编号为准；文件名可能仍显示原副本名。UI-DEV-057 的 S01–S57 页面和 C01–C20 规范记录当前已批准规则；UI-DEV-061 提供本批演示素材。
- `docs/design-1029/` 保留本次读取的 Figma 节点上下文及素材核验记录。
- 仓库内已包含 [S01–S57 规范](docs/design-1029/standards-snapshot/DESIGN_STANDARDS.md)、[页面与状态清单](docs/design-1029/standards-snapshot/PAGE_COVERAGE.json)、[C01–C20 Figma 规则快照](docs/design-1029/standards-snapshot/evidence/figma-1029-contracts-render-content.json)，以及 [来源/校验值](docs/design-1029/standards-snapshot/SNAPSHOT_PROVENANCE.json)。只获取本仓库也可阅读完整基线要求；原规划工程路径保留作历史来源。
- [实施检查点](docs/IMPLEMENTATION_CHECKPOINT_1029.md)：输入版本、负责范围、回滚入口与验收边界。
- [设计与原生实现对照](docs/DESIGN_TRACEABILITY_1029.md)：页面、状态、规则、代码及仍需补充的验收证据。
- [后端与算法交接](docs/BACKEND_ALGORITHM_HANDOFF_1029.md) 和 [机器可读接口草案](docs/API_CONTRACT_1029.json)：字段来源、单位、空值、状态、确认回执、失败恢复及尚未定案项。
- [Chapter / 素材实现记录](docs/implementation-chapter-media-1029.md)、[Device / Account 实现记录](docs/implementation-device-account-1029.md)、[发布前内容审计](docs/PUBLICATION_AUDIT_1029.md)。

本仓库从 APP121 检查点 `9d0e000`（1.1 / 1023.41）独立演进，工作分支为 `codex/nexleap-1029`。原 1023 原生工程、旧 Figma 修改过程及旧仓库保留。旧 `docs/APP*` 文档是对应历史阶段的记录；旧通过结果不替代 1029 验收。

## 当前前端范围

| 模块 | 1029 行为与边界 |
| --- | --- |
| Life | 固定日期与可展开月历、随阅读日期变化、按时间呈现 Chapter、日间分隔与空/处理/失败状态。首页封面 2 秒静音循环，按可见性择一播放，首页不再放品牌标志或搜索入口。 |
| Chapter | 2 秒静音 Hero 循环；正文 Live 静音循环、照片静止、手动视频点击播放；正文素材直接在当前位置展示，分享/保存使用局部入口。补记、收藏及反馈沿用本机持久化。 |
| Memory | 本机文字检索、Captured by me 与 My lifestyle。Captured by me 根据拍摄来源区分，不把所有导入内容自动称为手动拍摄。My lifestyle 等待结构化服务结果，不从几个标签伪造长期生活方式。 |
| Device | 紧凑连接/电量及设备与云存储状态、Automatic capture、Left Dial 四档配置和底部固件标识。实体圆盘每档 20°、循环切换；长视频档为 2/5 分钟择一。无真实设备时保持明确的演示或未连接状态。 |
| Account | 本机头像/昵称、标签优先的兴趣选择、Storage plan、App settings、隐私与帮助、中文/英文、浅色/深色及本机照片水印设置。 |
| 首次使用 | 黑底白字 2.5 秒启动呈现，演示登录/使用说明/退出。演示登录不创建真实账号，退出不删除本机素材与补记。 |
| 导入 | Device 底部“导入素材（测试）”，仅处理用户主动选择的相册/文件素材，保留可用时间与位置及其来源，展示本机导入结果。后续云处理需另外接入。 |

Aha、Photo collage、Illustrated memory 与 Try another 在本版本暂缓。Daily Recap 由服务在满足条件时自动发布，不强制生成；前端不根据 Chapter 数量自行决定是否生成。每日 Chapter 数量、Chapter 素材数量均不在 UI 中设定产品上限；示例数量只是演示夹具。

## 内置演示素材

`DiaryOneProductUI/Resources/NexleapDemoMedia1029.bundle/` 是当前包，来自 UI-DEV-061 的公开来源 POV 衍生片段，来源记录在包内 manifest 中。

- 六个 Chapter：船上海钓、园艺采摘、桌面拼装模型、徒步、骑行、热闹街区 Citywalk。前视行动视角；来源的具体相机固定方式未经核实，不宣称 Nexleap One 实拍。
- 每个示例包含 2 秒 Hero、两段 3 秒 Live、两张照片和一段 10 秒视频。Hero 不计入正文数量。
- 旧三组为 1080 × 1920；海钓为 540 × 960，园艺及拼装为 720 × 1280，均未放大冒充高清；另有一段 720 × 1280、30 秒、静音的预制 Daily Recap，用于播放交互演示，不是当前算法生成结果。
- 当前总计 80 个文件，约 148.8 MiB。只包含短片、照片、海报与 manifest，不包含完整原始长片。
- 演示日期与说明文字是人工组织的夹具，不能当作源素材 EXIF、真实 GPS 或真实用户活动统计。
- My lifestyle 的三套图鉴为明确标注的设计示例；活动次数、地点数及覆盖月份是示意数字，不是由这些片段推导的真实统计。真实资料路径只展示服务提供的结果。
- 演示使用独立本机命名空间 `demo1029-pov-061-v1`，不覆盖真实档案；补记/收藏等只作用于对应演示记录。
- 海钓、园艺和桌面拼装模型已完成本地包；滑板、足球未包含，遛狗不在本批。桌面 Folder 1 的私人素材、旧私人演示包及被否定的素材方案均不随仓库上传。

演示来源记录不等于对外商业发布许可；将本仓库改成公开或把演示媒体用于商业发布前，应重新核对每项素材的来源及使用范围。不要通过补交私人素材来“修复”演示缺失。

## 工程与构建

打开 `DiaryOne.xcodeproj`。最低部署版本为 iOS 17.0，使用当前安装、支持目标运行系统的 Xcode。共享 Scheme：

- `DiaryOneInternal`：本批研发前端与单元测试；Bundle ID 保持 `com.nexleap.diaryone.internal`，显示名称 Nexleap。
- `DiaryOne`：consumer target 及 UI 测试 runner。部分 UI 测试通过 Bundle ID 启动 Internal App，必须与实际 Internal 二进制成套验证。

本批构建必须带上 `NEXLEAP_FRONTEND_REVIEW`。这个编译条件关闭旧内部云工具入口和启动时云任务恢复，保留显式本地导入；它不清空旧数据。普通研发配置不自动等于本批离线前端配置。

先运行工程保护检查：

```sh
bash scripts/check_xcode_project_guard.sh
```

仅构建模拟器 Internal App 的示例（将路径及 UUID 替换为本机实际值）：

```sh
xcodebuild build -project DiaryOne.xcodeproj -scheme DiaryOneInternal \
  -destination 'platform=iOS Simulator,id=SIMULATOR_UUID' \
  -derivedDataPath /absolute/path/to/DerivedData1029 \
  CODE_SIGNING_ALLOWED=NO \
  'SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG DIARY_ONE_INTERNAL NEXLEAP_FRONTEND_REVIEW' \
  MARKETING_VERSION=1.1 CURRENT_PROJECT_VERSION=1029.1 \
  INFOPLIST_KEY_CFBundleDisplayName=Nexleap
```

构建手机包使用本批专用脚本，默认构建号为 `1029.1`，也可显式传入经记录的新构建号：

```sh
bash scripts/build_frontend_review_1029.sh \
  DEVELOPMENT_TEAM /absolute/path/to/DeviceDerivedData1029 1029.1
```

该脚本使用本机签名并保留 `NEXLEAP_FRONTEND_REVIEW`。签名团队在本机配置；证书、私钥、provisioning profile 不提交。手机原位升级必须保留 Bundle ID，不通过卸载或清空容器完成更新。

## 自动化验收

先启动目标 iPhone 模拟器；本批首选 iPhone 16 Pro，再补小屏与中英文、浅深色检查。使用新的证据目录运行：

```sh
bash scripts/test_frontend_1029.sh \
  SIMULATOR_UUID \
  /absolute/path/to/DerivedData1029 \
  /absolute/path/to/new-evidence-directory
```

脚本在同一 DerivedData 内构建 Internal App 和 UI runner，显式安装 Internal，核对主可执行文件、Debug 动态库及 Info.plist，然后运行本批选定的单元与 UI 流程并输出 `.xcresult` 和摘要。它记录输入 commit/变更及日志，不卸载 App。脚本覆盖的是所列测试门槛，不等于所有历史测试或所有真机状态均已验收。

必须保留以下证据，不能只记录 “build succeeded”：

1. 目标模拟器/系统、构建号、源码 commit 与未提交差异、构建路径。
2. 实际安装包的二进制与构建包一致性，尤其 Debug 实现可能位于 `.debug.dylib` 中。
3. 单元和 UI 测试结果、失败与未测项目、必要截图；阶段前后重新核对安装身份。
4. 真实手机安装和首次人工检查另记收据，不能由模拟器结果推断。

新选日状态测试 `Nexleap1029DiarySelectionTests` 覆盖失败后恢复原阅读日期、重试、连续选择乱序返回及返回今天。受控响应建立先后顺序，不依赖等待几秒的偶然时序。

契约可以脱离 Xcode 单独检查：

```sh
python3 scripts/validate_api_contract_1029.py --output /absolute/path/to/contract-report.json
```

已有 `jsonschema` 时脚本使用 Draft 2020-12 验证器；没有依赖时明确输出 LIMITED，仅检查已实现的关键字、引用和正反例，不安装依赖。当前有限检查通过记录见 [契约验证结果](docs/CONTRACT_VALIDATION_1029.json)；实现复核见 [最终契约对照](docs/IMPLEMENTATION_CONTRACT_REVIEW_1029.md)。

## 后端、算法与数据边界

- UI 只消费稳定 ID、服务排序、可空来源元数据和明确阶段。算法聚类、权重、数量、Lifestyle 成形门槛及 Recap 资格由服务负责；不把演示样本数固化为算法阈值。
- `importSource`（从相册/文件/设备进入）与 `captureOrigin`（手动/自动/未知拍摄）是不同字段。相册导入不意味着手动拍摄，缺失时间/地点不伪造。
- 本机选择与导入不构成云上传授权。当前前端构建不会自动恢复旧云任务；实际上传、处理、删除、设备设置、购买、OTA 均需要对应服务回执。
- 登录接口必须提供真实账号隔离与会话生命周期。演示命名空间不能被当作真实账号；私人补记不会默认为云端输入或导出正文。
- 购买展示的已确认方案为 60 GB 免费、500 GB / US$5 每月、1 TB / US$8 每月。支付产品 ID、税费、地区价格、续订/取消/退款等商业规则仍需服务确认；当前选择方案不触发扣款或虚假扩容。
- 契约 JSON 是可评审的接口草案，不是已部署 OpenAPI。示例与局部 schema 规则已核对；完整 Draft 2020-12 元模式验证、真实接口、数据隔离及失败恢复必须在联调时单独验证。

详细阶段、ACK、空值与来源、版本冲突、重试、范围删除及 wire/native 适配表见上述交接文档。尚未确认的规则保持待确认，不由前端偷偷决定。

## 发布与回滚

只将审计后的当前分支发布到新私有仓库 `Nexleap-Tech/nexleap-1029`，不执行 mirror/all、不覆盖旧仓库。发布前复核 [内容审计](docs/PUBLICATION_AUDIT_1029.md)，尤其当前未提交文件与新增媒体；历史审计结论不能替代最终提交清单检查。

`.gitignore` 排除旧 `NexleapDemoMedia.bundle/`、`artifacts/`、构建产物、运行时数据、私有夹具和本机配置。`NexleapDemoMedia1029.bundle/` 刻意纳入本批演示，单文件均低于 100 MiB。不要将完整视频、私人相册或凭据提交到新库。

每个关键节点记录 commit、输入来源、版本/接口变化、验证证据和未完成项。回滚使用可追溯分支/revert及兼容签名包；保留本机数据、演示隔离和历史 Figma，不通过卸载或覆盖资料来回滚。
