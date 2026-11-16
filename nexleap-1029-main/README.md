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
