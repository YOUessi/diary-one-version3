# Diary One · 版本4

2026-11-13 最新为生产 MobileCLIP 语义分析增加 PostgreSQL 全局单槽租约，生产路由显式唯一注册，Dev Lite 保持本地模式。定向回归 75 项、完整后端回归 571 项通过，正式前端及算法模型未改，未部署云端。详见 [全局语义分析闸门](../nexleap-native-integrated/docs/V4_DATABASE_SEMANTIC_ADMISSION_20261113.md)。

2026-11-13 最新将生产 worker 心跳改为每实例独立 Redis TTL 键，BFF 有界聚合全部有效副本的在途量与并发容量，并兼容滚动升级旧单键。定向回归 149 项、完整后端回归 565 项通过，正式前端及算法模型未改，未部署云端。详见 [多 Worker 心跳聚合](../nexleap-native-integrated/docs/V4_WORKER_HEALTH_AGGREGATION_20261113.md)。

2026-11-13 最新为生产 Apple／Google OAuth 增加 PostgreSQL 全局校验租约，多 BFF 副本合计最多 16 个外部 token 校验；Dev Lite 保持本地模式。定向回归 76 项、完整后端回归 561 项通过，正式前端及算法模型未改，未部署云端。详见 [OAuth 全局校验闸门](../nexleap-native-integrated/docs/V4_DATABASE_OAUTH_ADMISSION_20261113.md)。

2026-11-13 最新为生产 Daily Recap、拼图和插画增加 PostgreSQL 全局渲染租约，多 BFF 副本合计最多 1 路视频和 2 路图片任务；Dev Lite 仍只用本地闸门。定向回归 90 项、完整后端回归 555 项通过，正式前端及算法模型未改，未部署云端。详见 [全局渲染闸门](../nexleap-native-integrated/docs/V4_DATABASE_RENDER_ADMISSION_20261113.md)。

2026-11-13 最新为生产 day-revisions 上传增加 PostgreSQL 全局并发租约，多 BFF 副本合计最多两个大 multipart 请求；保留本地闸门，数据库故障失败关闭，崩溃租约可过期回收。定向回归 131 项、完整后端回归 545 项通过，正式前端及算法模型未改，未部署云端。详见 [全局提交闸门](../nexleap-native-integrated/docs/V4_DATABASE_SUBMISSION_ADMISSION_20261113.md)。

2026-11-13 最新将生产邮箱 OTP challenge、重发冷却、错误尝试预算和全局发送限流迁移到 PostgreSQL；现有前端接口和 Dev Lite 文件模式保持不变。定向回归 122 项、完整后端回归 538 项通过，正式前端及算法模型未改，未部署云端。详见 [生产 OTP 数据库共享](../nexleap-native-integrated/docs/V4_DATABASE_OTP_20261113.md)。

2026-11-10 最新收紧 V08 后端发布校验，绑定对外封面、代表帧、选图事实、主题组与最终结构，保留合法部分完成结果。完整后端回归 287 项通过，正式前端及算法生成逻辑未改，未部署云端。详见 [后端发布校验对齐](../nexleap-native-integrated/docs/V4_BACKEND_PUBLICATION_ALIGNMENT_20261110.md)。

2026-11-10 最新修复章节重新组织后的高光父章节映射，归属缺失或歧义时保存诊断并标记未完成，保留有效候选。受影响算法回归 614 项通过，正式前端未改，未部署云端。详见 [高光归属修复](../nexleap-native-integrated/docs/V4_HIGHLIGHT_PARENT_ALIGNMENT_20261110.md)。

2026-11-09 最新修复章节合并、拆分和最终封面审核后的主图角色一致性，保留 DETAIL、CONTEXT 等配图用途。受影响算法回归 603 项通过，正式前端未改，未部署云端。详见 [封面角色修复](../nexleap-native-integrated/docs/V4_CHAPTER_COVER_ROLES_20261109.md)。

2026-11-09 最新算法修复将风貌分类输入限制到已选画面绑定的事实，防止同一视频不同画面相互借用事实，保留章节其他证据。受影响算法回归 596 项通过，正式前端未改，未部署云端。详见 [画面分组修复与验证范围](../nexleap-native-integrated/docs/V4_THEME_FRAME_EVIDENCE_20261109.md)。下列各批“算法未改”仅描述对应历史批次。

2026-11-09 后续新增 worker 结果检查点，恢复时复用原结果并重新校验，减少数据库完成提交失败后的重复生成。完整后端回归 269 项通过；worker 模块现为四个，消费进程入口仍只有一个。正式前端及算法未改，未部署云端。详见 [结果检查点与边界](../nexleap-native-integrated/docs/V4_WORKER_RESULT_CHECKPOINT_20261109.md)。

2026-11-09 后续修复 worker 重新取得任务时的 ORM 状态刷新及临时目录创建失败处理。完整后端回归 262 项通过，正式前端和算法未改，尚未部署云端。详见 [worker 修复与验证边界](../nexleap-native-integrated/docs/V4_WORKER_EXECUTION_RECOVERY_20261109.md)。

2026-11-09 后续补齐算法部署容量检查，/ready 要求算法容量不低于当前 BFF，扩容 worker 补查窗口数及大特征文件。后端完整回归 257 项通过，正式前端未改，未部署云端。详见 [容量与就绪检查](../nexleap-native-integrated/docs/V4_ALGORITHM_CAPACITY_READINESS_20261109.md)。

2026-11-09 最新算法修订为 REGION_ACTIVITY_THEME_GROUPS_V08_R6_03，修复超过 200 条合法事实引用时整章被拒绝的问题。新增 11 项测试，受影响算法回归共 589 项通过。正式前端未改，尚未部署云端；初步四章预算未变。详见 [事实引用容量修复](../nexleap-native-integrated/docs/V4_REFERENCE_CAPACITY_20261109.md)。

2026-11-09 后续修复范例读取遗漏，算法修订号 REGION_ACTIVITY_THEME_GROUPS_V08_R6_02。协作数据库章节和独立标注 JSON 进入编辑参考，镜像去重并按来源轮取。受影响编辑链路回归 578 项通过；算法未部署云端。详细记录见 [范例覆盖修复](../nexleap-native-integrated/docs/V4_CHAPTER_EXAMPLE_COVERAGE_20261109.md)。当前正式打包入口是同级 nexleap-native-integrated，原始 nexleap-1029-main 保持不变。

## 2026-11-09 正式原生前端接入

同日后续加入 Apple／Google 原生授权代码和公开配置工具，Apple 后端受众改为显式配置并加强必要声明、已验证邮箱检查。完整后端回归更新为 213 项通过，配置脚本 4 项测试通过。平台未配置、原生 SDK 未编译、真实授权未验收；没有替用户开通平台能力或部署云端。

后续正式前端为同级 nexleap-1029-main，集成工程为 nexleap-native-integrated。下方 Expo 历史说明不作为新的原生打包入口。生产 BFF 的 15 个接口、worker 的 3 个模块及算法服务的 7 条内部路径已逐项登记，见 [机器可检查的接口清单](docs/native-backend-capabilities.json)。本次修复语义分析排序与容量限制，新增 worker 心跳及就绪检查，后端完整回归 202 项通过。原生适配、仅接口可调用、缺少页面入口与未配置平台登录有明确区分，不代表所有能力已在手机上开放。本轮未部署云端、未签名打包。

## 2026-10-25 继续测试与 UI 补修

重新读取 Figma 后，补修通知、隐私、语言、帮助、设备设置、原件图库、Memory 首页和 Daily Recap 的尺寸、字体、对齐及开关素材。移动端核心 236 项、BFF 143 项、ONNX 与视频等专项 46 项通过，iOS Metro/Hermes 导出成功。范围、原稿节点与验收限制见 [继续测试与 UI 补修记录](docs/releases/version4/ui-test-followup-2026-10-25.md)。全页 iPhone 截图仍待验收，本轮没有更新 TestFlight 或云服务器。

## 2026-10-25 插画分享链路补修

补充生成前后的离页与账号检查、失败说明、响应校验和真实成品验证脚本。前端 236 项、BFF 143 项测试通过。云端配置文件尚无插画专用 Key 和接口地址，本地验证返回未配置，尚无真实插画成品。见 [插画链路修改与验收条件](docs/releases/version4/illustration-completion-2026-10-25.md)。

## 2026-10-25 前后端与算法复核

已继续修复云端失败提示、Worker 模型就绪检查与健康请求等待、Google 凭据校验、Apple 验签阻塞，以及参考库实体元数据检查。前端 233 项测试通过，BFF 全套 138 项通过，后续登录调整相关 18 项再次通过。算法只读资产检查通过，新增故障用例仍有运行权限缺口。详见 [本轮复核与剩余问题](docs/releases/version4/full-stack-audit-2026-10-25.md)。本地代码已更新，本轮未部署云服务器或上传 TestFlight。

## 2026-10-25 前端逐页对照更新

本地前端继续按 Figma 修改，覆盖搜索结果缩略图、Chapter 和主题详情、设备使用指南、账户与设置、问卷、笔记编辑与删除、分享提示及视频控件。Daily Recap 的控制条已移入画面，原视频使用独立进度与操作区，照片保持静态。保留本地批量导入。修改及验证见 [前端对照记录](docs/releases/version4/frontend-figma-2026-10-25.md)。尚未取得逐页 iPhone 截图，不代表已完成 100% 像素验收；TestFlight 需要重新构建。

## 2026-10-24 全量设计清单与分享预览更新

已导出 Figma 全部 153 个手机画板基准图，并继续调整设备、日历、搜索、设置和记忆编辑页。照片拼图改为手机本地准备素材，完整预览卡由原生视图直接导出，保存和系统分享复用同一个 PNG。插画预览已使用独立版式。Daily Recap 已接入匹配原件的原声，有声与无声预览及导出使用对应文件；缺少匹配音轨时开关禁用。原生组件 `react-native-view-shot 5.1.0` 已加入依赖和锁文件，需要重新构建 iOS 包。

完整范围与未完成项见 [全量设计还原核查](docs/design/figma-20261024/README.md)，本次分享实现见 [分享与记忆编辑更新](docs/releases/version4/share-ui-2026-10-24.md)。配对状态、真实插画调用和原声音轨代码已继续补齐，详见 [剩余功能更新](docs/releases/version4/pairing-illustration-audio-2026-10-24.md)。配对仍缺厂商协议或 SDK，插画仍缺有图像编辑权限的服务配置，全页 iPhone 截图仍未验收；没有更新 TestFlight 或部署云服务器。

## 2026-10-24 导入队列与真实云端链路

本地取消相册固定 6 个选择限制，新增按日期和证据帧预算分批的持久队列、失败重试与结束导入操作，修正首页空日记导入入口。通过现有云端 BFF、Worker 和真实模型生成 1 个 Chapter，并通过 App 输入绑定校验与映射。Figma 原始图标及设备状态卡素材已接入，尚未完成全页面真机验收。

详见 [本轮修复、云端验证和 Figma 状态清单](docs/releases/version4/import-chain-and-figma-2026-10-24.md)。本轮没有替换线上服务或上传新 TestFlight。视频单项仍限 120 秒，云端每日 8 批额度仍保留。

## 2026-10-24 后端与接口修复

已在本地修复默认匿名鉴权、Dev Lite 任务隔离、验证码重发试错、同机并发状态覆盖、上传证据校验、任务输入绑定及存储失败退款等问题，新增 `/ready` 检查。BFF 122 项、移动端核心 195 项测试通过，类型检查通过，lint 无错误。详细范围、配置兼容及未完成事项见 [后端与接口修复记录](docs/releases/version4/backend-interface-fixes-2026-10-24.md)。默认不再接受共享实验令牌；本次未部署云服务器。

## 2026-10-24 地点、家庭与运动参考库

已在本地建立 26 类场景与地标参考试验库，55 张参考照片生成 110 条 MobileCLIP 向量，另有 23 张整图留出测试。云端按地标、家庭环境、公共场所和运动分别检索，身份与场景使用不同核验规则。手机内置 104 条向量的小库，辅助抽帧仍默认关闭。

实际覆盖、测试结果和部署步骤见 [参考库首版交付](docs/features/scene-reference-library-v1.md)。家庭场景区分仍不足，公共场所候选尚未通过当前保守门槛，另外 8 类处于补充状态。本次未部署云服务器、未生成签名安装包，不能将该试验库视为已完成商用识别验收。

## 2026-10-23 本地功能更新

当前源码已在 build 4 基础上新增 MobileCLIP 地标参考检索试验功能。视频复用已有特征，照片补充一次特征提取；BFF 转发绑定素材的特征文件，算法在 CPU 上检索参考库。已准备 Google Landmarks v2 的三个地标小样本，核验通过的名称可进入 Chapter。端侧小参考库辅助选帧为可选试验开关。

使用与验证见 [地标检索接入说明](docs/features/mobileclip-reference-retrieval.md)。本次改动尚未更新云端或生成新 iOS 安装包。下方 build 4 签名归档与源码哈希记录属于更新前的发布证据，不代表新增功能已随归档发布。

## 更新前的 build 4 发布记录

本分支 `版本4` 保存 **iOS 1.0.0（构建4）** 的打包源码，来源于 2026-10-21 已完成的签名归档。App 构建入口：`apps/mobile`。

- 包含 Chapter 首页摘要、章内高光与原视频定位、历史 Aha 展示，以及完整比例预览、独立控制栏、全屏播放和退出时保留进度。
- 包含此前照片格式/尺寸归一化与视频导入反馈修复。
- 保留 **MobileCLIP-S0 FP16 v07**、云端 **R5_18 / qwen3.8-flash** 和公网 BFF 配置。
- 仓库提供 App、BFF、云端算法源码。源码上传不代表云端已重新部署或 TestFlight 已更新。

请先阅读 [版本4说明与验证记录](docs/releases/version4/README.md)，构建按 [Xcode 内测步骤](README_build.md) 操作。本分支来自原 `version3.0` 提交，目录使用清理后的结构，原分支保持不变。

---

以下为 2026-10-21 **初次清理源码目录时的历史说明**；其中无提交/远端、模拟器构建与待完成状态均为当时记录。版本4当前范围和限制以上方链接为准。

# Diary One version3 · 干净源码目录

更新：2026-10-21。当前工作目录是 `Diary_one_version3_clean`，App 唯一构建入口为 `apps/mobile`。

来源为 `Diary_one_main_algorithm` 的 `version3.0` / `b5eb6118c306281ba680a8652967a5903999fa48` 加本地未提交修复（包含 R5_18）。本目录独立初始化为 `version3.0-clean`，尚无提交或远端。原目录保留；本次未推送或覆盖 GitHub 分支。

## 项目结构

| 目录 | 用途 |
|---|---|
| `apps/mobile` | Expo / React Native App，MobileCLIP-S0 FP16 v07 |
| `services/bff` | BFF、Worker、鉴权、上传和结果保存 |
| `services/algorithm/algorithm` | qwen3.8-flash 云端 Chapter / Aha 算法，当前 R5_18 |
| `docs` | 合同、交接和历史决策；带日期文件保留其当时结论 |
| `scripts` | 构建、检查与团队辅助工具 |

已经移除另一套顶层旧项目、旧导出及10个无调用文件；清理范围、保留理由和回归证据见 [清理记录](docs/CODE_CLEANUP.md)。测试日志和安装产物在工作区 `work_logs/evidence/rebuild-audit-20261021-045231`，与源码分开。

## 从干净环境运行检查

当前实测工具为 Node.js 22.23.1、Python 3.13.13、Xcode 26.6。依赖由锁文件或安装声明重新安装；不复制旧 node_modules、Pods 或虚拟环境。

```sh
cd apps/mobile
npm ci
npm run typecheck
npm run lint
npm run test:core
npm run test:evidence
npm run test:onnx
npm run test:video-evidence
npm run test:native-config
```

在仓库根目录准备 Python 环境（不需要云端密钥即可执行本地回归）：

```sh
python3 -m venv .venv
.venv/bin/python -m pip install -r services/bff/requirements.txt -e 'services/algorithm/algorithm[test]'
(cd services/algorithm/algorithm && ../../../.venv/bin/python -m pytest tests -q)
(cd services/bff && PYTHONPATH=. ../../.venv/bin/python -m pytest tests -q)
```

## 构建与服务

公网 BFF 配置保持 `https://bff.diary.luxe`，App 只使用用户会话；DashScope、SMTP、API_TOKEN 不进入 App 或本目录。云端 R5_18 上一轮已部署，本次目录清理没有部署或修改服务器。

本次重新构建的目标是 **iOS arm64 模拟器 Release 包**。构建、安装和数据保持结果以 [清理记录](docs/CODE_CLEANUP.md) 为准；不等同于真机 IPA 或 TestFlight。真机分发可按 [TestFlight 步骤](docs/TestFlight打包详细步骤.md) 完成 Apple 签名与公司项目配置，目录统一使用当前 `apps/mobile`。

保留 S0 FP16 v07 与 qwen3.8-flash，不更换模型。部分内容拒绝会显示部分交付；历史25份私有素材缺失，不能计为通过。文案事实准确性、独立 Aha 选图展示、内容重生成入口、Android 原生抽帧、真机和签名分发仍有未完成项，源码清理及自动测试不代表这些能力全部验收完成。
