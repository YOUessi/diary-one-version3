# Nexleap-1029 · 设计—原生代码—接口—验收映射

日期：2026-10-29。本表是交接索引及验收清单，**不是全部页面已通过的声明**。实现仍在进行；文件存在、Figma 静态页面存在、浏览器 Demo 可点、原生运行和真实服务成功是不同证据。

## 1. 唯一当前基线

- 当前设计：[Nexleap-1029 文件](https://www.figma.com/design/wAN41az3LOhcp2Jb1peZqv)。文件名可能仍带 Copy，以 file key 为准。
- 历史过程文件：`zR1QKS1EdY2BD43rZiUwH0`，保留历史与回滚，不作为当前页面入口。
- 规范：[仓库内 DESIGN_STANDARDS.md](design-1029/standards-snapshot/DESIGN_STANDARDS.md)，S01–S57。原始来源为 `Nexleap-Diary-One/04_App/design_handoffs/UI-DEV-057_2026-10-29/DESIGN_STANDARDS.md`。
- 完整页面/状态清单：[仓库内 PAGE_COVERAGE.json](design-1029/standards-snapshot/PAGE_COVERAGE.json)，18 个页面族。
- 接口：[仓库内 Figma 规则回读](design-1029/standards-snapshot/evidence/figma-1029-contracts-render-content.json) 的 C01–C20；本工程进一步整理为 `BACKEND_ALGORITHM_HANDOFF_1029.md` 和 `API_CONTRACT_1029.json`。三份原样快照的源路径、源文件状态及校验值见 [SNAPSHOT_PROVENANCE.json](design-1029/standards-snapshot/SNAPSHOT_PROVENANCE.json)。
- 最新素材：UI-DEV-061，穿戴式向前第一视角；素材数量与类型组合属于 Demo 输入，不是产品输出上限。
- 原生工程从 `9d0e000` / APP121 分离，根检查点见 `IMPLEMENTATION_CHECKPOINT_1029.md`。新实现不改诊断 SDK、算法工程、固件、同步 `sources/`。

Figma 页面结构：Start here `0:1`；Standards `4:3`；Components `4:4`；Placeholder screens `10007:2`；Demo screens `4:5`；Boundary states `2393:2`；Interface contracts `4:2`。素材页后来加入 `10034:2`。占位页与演示页共用结构和行为，不建立两套产品逻辑。

## 2. 证据标记

| 标记 | 含义 |
|---|---|
| R | 已确认需求/规范，可用于实现 |
| F | 存在 Figma 节点或本地回读；不能代替播放/交互验收 |
| C | 代码接缝已发现；本表不因此宣称功能通过 |
| P | 1029 实现或适配计划，需根任务补实现证据 |
| V | 必须附本次 build、步骤、截图/测试结果才可标通过 |
| U | 定义未确认或真实服务未接，允许清晰边界状态，不能伪成功 |

以下节点 ID 来自 057 的实际复制/整理回读记录，部分主页面另有本次 `docs/design-1029/context-*.txt`。代码列使用项目相对路径，便于仓库交接；这些路径表示责任位置，不是每一行行为都已实现。

## 3. 全页面与状态矩阵

| ID / 页面族 | 当前 Figma 定位 | 已确认规则与必测状态 | 原生责任位置（C/P） | 接口 / 证据门槛 |
|---|---|---|---|---|
| T01 开屏/入口/身份 | section `8011:23478`；开屏 `2484:649`；EN入口 `6013:22498`；ZH入口 `10012:41464` | S47–49；2.5秒黑白开屏无Enter；恢复会话/已退出/Apple/Google/邮箱/验证码错误过期/取消/首次简介/教程/退出返回；同语言主题 | `Components/NexleapLaunchSplash.swift`、`Screens/NexleapEntryView.swift`、`Models/NexleapIdentity.swift`、`Root/DiaryOneProductRootView.swift` | C11；Session/EmailChallenge。演示不创建真实账号；V需冷启动和取消迟到结果；真实身份U |
| T02 Life | `2541:14928` / dark `2546:31580`；ZH `10012:41699`/`10012:41891`；placeholder `10009:24239`/`10009:24431` | S03,23,24；固定日期、无logo/search/重复Sunday；服务时间顺序；无内容/单章/多章/部分完成/失败/下一页；静态封面与图内tags；轻量日分隔 | `Screens/DiaryHomeView.swift`、`Components/DemoEditorialTimeline.swift`、`ChapterBlock.swift`、`Models/DiaryPresentationStore.swift`、`DiaryReadingPosition.swift` | C01–05；DayTimeline。V必须包含超过旧5章数量、滚动日期、空/未知区别 |
| T03 Calendar | section `8011:23480`、日期回读 `8076:12884`；示例 `8081:12790`/`8081:13401` | S16,25；从缩画向下展开、原页面模糊；有记忆/无/未知/未来/选中；选择/取消；定位后不残留旧图片 | `Components/MemoryCalendar.swift`、`Screens/DiaryHomeView.swift` | C02–03；CalendarPage/dayPresence。V查焦点/背景点击/返回读日/下一月 |
| T04 Chapter详情 | `2541:15493` / dark `2546:32021`；placeholder `10009:42823`/`10009:42958`；section `8011:23481` | S26,28；2秒静音Hero贴顶、渐白/渐黑、title26/33、显性tags；正文任意数量；My story五行折叠；保存/取消/冲突/反馈 | `Screens/MemoryDetailView.swift`、`DemoMemoryDetailView.swift`、`Components/CollapsibleStoryText.swift`、`YourStoryEditor.swift`、`ChapterFeedbackSheet.swift` | C06,08–09；Chapter/MemoryReference/UserStory/Feedback。V真资源播放和数据持久化；AI质量另验 |
| T05 Chapter内联素材 | T04中的媒体；section `8317:31822`；本次context-chapter-1/2/3 | S18,21,27,55；Live静音循环、照片静态、手动完整视频点击有声；3:4只是裁切；右上唯一入口→分享/保存；无正文放大层；失败仍可返回 | `Components/InlineMemoryVideo.swift`、`LocalAVVideoDriver.swift`、`DemoLoopingClip.swift`、`DemoSharing.swift`、`Models/InlinePlaybackController.swift` | C06,17；Media/ExportRequest/Receipt。V单有声、离屏/后台、减少动态、取消、无素材和真实产物 |
| T06 Memory/搜索/收藏 | Memory `2541:15391` / dark `2546:31921`；placeholder `10009:34413`/`10009:34798`；section `8011:23482` | S30,31,35；Find your memories→Captured by me→My lifestyle→次要Starred；空查询/输入/清除/无匹配/选中结果/返回；本机搜补记；不抬底栏 | `Screens/MemoryHomeView.swift`、`MemorySearchView.swift`、`Models/MemorySearchPresentationStore.swift`；integration `ArchiveChapterSearchSource.swift`、`BasicChapterSearchService.swift` | C09；本机搜索无API/重模型。V键盘开闭、正确目标、账号scope；历史Aha收藏兼容U |
| T07 My lifestyle | 钓鱼 `2541:15983`；Citywalk `8319:33469`；跑步 `8319:33609`；section `8317:31822` | S33–34；已形成图鉴、统计覆盖、活动次数、地点/领域观察/证据列表；未形成/指标未知/证据缺失/加载更多/返回；不是兴趣标签 | `Screens/MemoryHomeView.swift`、`DemoMemoryCollection.swift`、`LifestyleAtlasViews.swift`、`Models/LifestyleSeriesVM.swift`、`Models/ProductViewModels.swift` | C07；LifestyleCollection。样例统计明确编写；算法形成、健康授权与真实统计U |
| T08 Captured by me | section `8011:23483`、dark `8121:15406`；示例删除 `8121:15407`、空 `8121:15590` | S18,32,54；仅manual；All/Photos/Videos；来源放大、照片无时间条、播放/分享/保存/失败；永久删App副本确认/取消/已删返回 | `Screens/DemoMemoryCollection.swift`、`Components/NexleapMediaOverlay.swift`、`DemoSharing.swift`、`Models/ProductViewModels.swift` | C06,17–18；captureOrigin独立importSource；DeleteAppCopy。V不删除相册/云/设备、保留生成内容 |
| T09 Daily Recap | sections `8011:23489`,`8134:16449`,`8148:31312`；准备 `184:2213`、失败 `184:2262`、无资格 `184:2282` | S29,55；已就绪才有播放入口，30秒条件自动生成、不强行；原声默认关且预览导出一致；加载/暂停/拖动/结束/失败/返回 | `Components/NexleapMediaOverlay.swift`、`DemoSharing.swift`、`Screens/DiaryHomeView.swift`、fixtures | C04,06,17；Recap。V真实产物30秒、音轨；算法资格/生成服务U |
| T10 Device主页 | `2541:16613`；当前新增状态section `8330:22900`；placeholder `10009:36500` | S36–38；无齿轮/Settings/引线；clean产品图；居中连接电池→型号→连接/同步→轻量存储→自动拍摄→Left Dial→固件/测试导入；未知/断开/连接中/失败/新素材/同步/中断/低电/充电/满 | `Screens/DeviceDisconnectedView.swift`、`Components/DeviceIdentityStatusRow.swift`、`Models/DevicePreviewController.swift`、`DeviceIdentityPresentation.swift` | C12–15；DeviceSnapshot。演示点切换不能成为生产真实状态；V未知容量、短屏；真机协议U |
| T11 Left Dial | half-sheet `8240:30642`；placeholder `10009:60276`；section `8239:30762` | S39；四档循环/20°、长视频120/300；reported/draft/pending分开；未改不可保存/保存/离线/未ACK/错误/放弃确认 | `Screens/Nexleap1029SettingsViews.swift`、`Models/Nexleap1029Settings.swift`、`LocalDevicePreferences.swift` | C13–14；DeviceCommand/DeviceAck。V本机选择不报已应用；真实ACK/录像中切换U |
| T12 固件 | `2487:482`、`8354:23639`/`8354:23763`/`8354:23887`；section `8354:23515` | S40；页尾版本、可用更新弹窗；准备/进度/失败/恢复/完成均由真实协议；不重建Settings入口 | `Screens/DeviceDisconnectedView.swift`、对应firmware演示弹层（P） | C15；FirmwareUpdate。1.0.3是假数据；真实OTA/阈值/回滚U |
| T13 本机测试导入 | section `8330:22900`；source sheet `10007:35744`、断开 `10007:35936`、ZH `10007:36707`；Life状态 `4029:42162`/`4029:42324` | S24,40,50,54；相册/Files/取消/读取/存储/失败；窄状态条；时间GPS来源；本机成功≠上传/处理；不读整库 | `DiaryOneInternal/InternalMaterialImportView.swift`、`ImportMetadataPreview.swift`、`LifeImportStatus+Internal.swift`；UI `LifeImportStatusBanner.swift`、`LifeImportStatus.swift` | C02,05–06,18；LocalImportBatch。V数据实际写入/原子取消/无网络；云联调U |
| T14 Account/资料 | `2541:15666`、scroll `2541:15669`、dark `2546:32194`；编辑 `2541:16309`、ZH `2541:17038` | S41–42；原横排头像/姓名/Edit；固定顺序；选图/移除/名称/无效输入/加载/保存失败/未保存退出；本机保留 | `Screens/AccountHomeView.swift`、`LocalProfileEditorView.swift`、`Models/LocalProfileEditorModel.swift`、`LocalProfilePresentationStore.swift` | C09,11；当前Local test profile不是认证证据。V重开持久化/取消保旧/语言不改用户文本 |
| T15 What matters to me | catalog `2541:16182`；section `8245:31379`；no-match `8245:31525`→editor `4043:22478`→saved `8249:31642` | S42；tag先选/搜索/无匹配才自定义/已有自定义/编辑删除/保存失败/未保存确认；不是一上来Add | `Screens/Nexleap1029SettingsViews.swift`、`Models/Nexleap1029Settings.swift`、`LocalMemoryPreferencesStore.swift` | C10；InterestCatalog/PreferencesMutation。Vlocal保存；正式词表/算法生效范围U |
| T16 Storage plan | `8243:31166`；section `8243:31165`；读到实际context | S43；免费60/500GB$5月/1TB$8月；选择/Review/取消/交接/错误；当前方案不因选择改变 | `Screens/Nexleap1029SettingsViews.swift`、`Models/Nexleap1029Settings.swift` | C16；PlanCatalog/Entitlement/PurchaseReceipt。商业其余规则与支付U |
| T17 App settings | EN通知 `2541:16260`、语言 `2541:16287`；ZH通知 `10007:25058`/dark`10007:25202`；水印ON `10007:33629`/OFF`10007:33845` | S44–45；Notifications/Language/Appearance/Photo watermark顺序；双语/明暗/权限拒绝/持久化失败；水印lowercase one A | `Screens/AccountDisplaySettingsViews.swift`、`AccountLocalSettingsViews.swift`、`Models/LocalDisplayPreferencesStore.swift`、`LocalNotificationPreferencesStore.swift`、`Nexleap1029Settings.swift`、`Components/NexleapOneMark.swift` | C17,19–20；DisplayPreferences。V全部系统文案/主题；水印生产范围默认与推送U |
| T18 Privacy/Help/About/退出 | Privacy `2541:16217`/ZH`10007:25014`；Help `2541:16340`/ZH`10007:25114`；sections `8011:23487`/`8011:23488`；ZHlogout `10012:41576` | S46,48；紧凑统一内页、FAQ/教程返回来源、反馈草稿、法律/账号导出删除边界、版本/许可证、退出确认/保留本机资料 | `Screens/AccountLocalSettingsViews.swift`、`Components/NexleapLogoutSheet.swift`、`Screens/NexleapEntryView.swift`、identity controller | C11,18–20；账号删除不是删除App原件。V返回/焦点/取消/无假发送；真实法律/支持/数据服务U |

补充：占位映射完整表保存在 057 `evidence/FIGMA_PLACEHOLDER_SCREEN_MAP.json`。本表列举的节点不是全部状态的唯一入口；验收需结合18族的完整 `PAGE_COVERAGE.json`，不能只点主画面。

## 4. 全局设计令牌与交互回归

| 主题 | 1029约束 | 原生责任位置 | 验收证据待补 |
|---|---|---|---|
| 文字 | 系统SF/中文；date28/34 600、辅助12/18；页面30/38、Chapter26/33、图鉴28/35、封面22/28；正文15/24（中文Chapter15/25）；time与Day end16/22 600；input16 | `DesignSystem/`及共用Typography；不从旧052覆盖最新057 | EN/ZH长短文本、字号/行高/截断截图 |
| 边界 | 页面20；Device/Account内16，393宽阅读轴x36–357；分隔线不出头；storage按icon起点对齐 | Device/Account/shared containers | 375/393/430宽、长文本；不硬撑一屏而压缩触区 |
| 图标 | 已选B：Life四格/Memory叠卡/Device连接环/Account既定人像；常规22、返回18–22、素材18–20；≥44触区 | `Components/AppTabBar.swift`及设计资产/共用图标 | 不越界、线宽一致、搜索/分享真实图形、VoiceOver标签 |
| 主题 | 黑底分级灰，图片文字蒙版不反转；水印母标不重绘 | shared colors、NexleapOneMark | 所有弹层、输入、状态、禁用/错误，而非仅四主屏 |
| 动效 | 不弹簧过冲；tap160ms、tab140、详情240、半窗入280出240、日历240/220、同源媒体280/220–280 | root导航、calendar、settings sheets、media overlay | 录屏/状态验证；快点、中断、后台与减少动态 |
| 背景/焦点 | 弹层背景虚化/不可点不可聚焦；退出回来源；未保存二次确认只关顶层 | D1SettingsSurface、editors、overlays | VoiceOver/键盘焦点/外点/Cancel/系统返回 |
| 键盘/Tab | 搜索专页隐藏底栏；其他输入隐藏而不抬起；键盘退出恢复 | D1KeyboardVisibilityObserver、root、search | 原始问题真机/模拟器键盘复现与修复前后 |
| 播放 | 一个有声；最可见Live；离屏/后台/分享暂停；图片无播放控件 | InlinePlaybackController、LocalAVVideoDriver、NexleapMediaOverlay | 真实片段、未混叠声音、返回恢复/结束不跳转 |
| 读位/分页 | 返回保留来源、筛选、日期、滚动；无UI数量上限；无数据不同于失败 | repositories/presentation/reading position | 多页与>5章/>5素材、来源消失回退 |
| 内容诚实 | 演示、占位、真实本机导入三域不混；无授权不传输；无服务回执不显示成功 | FrontendReviewBuild、dependency root、stores | 网络请求清单/隔离测试与本机持久化测试 |

这些是统一执行值，不应转换成模型阈值、设备能力、收费承诺或强迫用户系统字号不生效。无障碍放大时允许自然重排和滚动，而不是缩小字体挤回设计稿。

## 5. C01–C20 与接口模型

| Figma合同 | 对应本合同JSON与后端交接 | 关键约束 |
|---|---|---|
| C01 身份/版本/所有权 | MemoryReference、Chapter、DayTimeline | stable IDs + scope + revision，用户内容独立 |
| C02 时间/地理/归日 | CaptureMetadata、LocationMetadata、CalendarDay | source/null；importedAt非capturedAt；未知坐标系不猜 |
| C03 数量/顺序/分页 | Continuation、DayTimeline、Chapter.materials | 无min/max条数，服务排序、cursor快照 |
| C04 一次总结/Recap | JobSnapshot、Recap | 条件自动、固定30秒、不强制、不Run Again |
| C05 导入/上传/任务 | LocalImportBatch、UploadConsent、UploadSession、JobSnapshot | 本机stored≠upload verified≠published；幂等/取消/恢复 |
| C06 媒体/来源/可用性 | ImportedAsset、Media、ResourceRef | importSource独立captureOrigin、角色资源、实际时长 |
| C07 生活方式证据 | LifestyleCollection/Event/Metric | 活动去重、可选指标、覆盖与证据；不定门槛 |
| C08 内容/补记/反馈 | UserStoryMutation/Receipt、FeedbackSubmission/Receipt | 独立写域、显式upsert/delete、空串不删除、版本冲突、反馈不改AI结果 |
| C09 资料/收藏/账号 | Session、StarMutation；本机profile adapter | scope隔离；本机保存不是同步授权 |
| C10 偏好 | InterestCatalog、PreferencesMutation | tag先选、ID版本、未匹配再自定义、无重生成 |
| C11 身份/退出 | Session、EmailChallenge、identity操作 | 演示与真实区分、迟到响应防护、退出保留当前本机资料 |
| C12 容量/新鲜度 | DeviceSnapshot、StorageReading、Entitlement | 未知≠0，设备数据≠云数据，过期可识别 |
| C13 圆盘确认/顺序 | DeviceCommand/Ack | accepted≠applied；当前device/epoch/command/version |
| C14 长视频/物理行为 | DeviceSnapshot、longVideoSeconds | 120/300已定；重启/录像切档/按钮/隐私协议未定 |
| C15 固件/自动拍摄 | DeviceCommand/Ack、FirmwareUpdate | 上报/草稿/待确认；无定时器假成功 |
| C16 套餐权益 | PlanCatalog、Entitlement、PurchaseReceipt | 已定显示价格；购买/权益须验证；其余商业规则未定 |
| C17 导出/原声/水印 | ExportRequest/Receipt、DisplayPreferences | 预览导出一致；真实产物；水印默认/范围待定 |
| C18 授权/删除 | UploadConsent、DeleteAppCopyRequest/Receipt | 主动范围；只删App原件副本，账号删除另议 |
| C19 通知/反馈 | DisplayPreferences、FeedbackSubmission/Receipt | 用户偏好≠OS权限≠实际送达；不自动附带私有内容 |
| C20 双语/主题/验收边界 | locale/theme、下述Gate表 | 全状态覆盖；静态/Figma/Web/Native/真服务分别验收 |

## 6. 必须从活动实现退场的历史元素

- 旧 Diary 首页、首页品牌/搜索、重复 Sunday/Today 标题、All memories/Starred 行、Calendar 大按钮/文字。
- Aha 可点击卡片、Aha-only日、Aha收藏/分享主入口；旧存储数据保留。
- Chapter 正文素材重复放大窗口；不能误删 Memory / Recap 的有效放大层。
- 巨大灰色存储卡、可点击storage箭头、Device Settings与右上齿轮、产品引线/热点。
- 被拒绝的居中Account头像、出头分隔线、大写ONE/未选logo版本、页尾Just Explore。
- “Three moments”“每天最多五章”等基于旧Demo样例的限定；固定素材类型配额只可留在fixtures中。
- 由定时器假造的连接、上传、算法、支付、OTA完成。UI可以演示，但必须与真实服务域隔离。

旧 `SmallMemory`、`DeviceSettingsView` 等代码文件存在不自动等于活动导航问题；必须审计依赖注入与可达路径。若为数据兼容保留，记录用途并确保当前界面不可达，不为删除旧文件破坏历史资料。

## 7. 本轮已回读证据与待补齐账本

本子任务只读核对了主任务运行的 `/private/tmp/Nexleap1029Acceptance-Final2`。仓库内保留 [原始单元摘要](evidence-contract-review-1029/final2/Unit-summary.json)、[原始UI摘要](evidence-contract-review-1029/final2/UI-summary.json)、[二进制哈希](evidence-contract-review-1029/final2/binary_identity.txt) 以及 [有界回读记录](evidence-contract-review-1029/final2/READBACK.json)。这些是该测试批次的证据，不代写最终发布、真机或后端验收结论。

Final2：iPhone 16 Pro **模拟器** / iOS18.3.1 / arm64，版本1.1、build1029.1。单元摘要 **79/79**（设备层含参数化实际92次运行），UI **9/9**；失败、跳过、摘要运行时警告均0。Internal及runner构建各有2条 `AppIntents metadata extraction skipped` 工具警告，不能写成全部构建警告为0。

| Gate | 已回读的具体证据 | 当前边界 / 仍待补充 |
|---|---|---|
| G01 代码身份 | 测试输入HEAD `9d0e000ead4b5193ce4de516c5d757197ea939cf`＋工作区修改，分支`codex/nexleap-1029`；Internal bundle `com.nexleap.diaryone.internal`；review编译条件；三项二进制哈希；源为057/061 | V仅指Final2记录的构建身份。`input_changes.txt`只是diff-stat，未完整快照未跟踪文件；最终commit及收尾后构建身份由主任务补齐。Final2脚本记录测试前安装包cmp，没有测试后cmp收据。 |
| G02 Figma一致性 | 本次context节点和冻结规范已入库；UI脚本保留Life/Calendar/Chapter/Memory/Captured/Lifestyle/Device等截图，覆盖部分EN浅色及ZH深色路径 | 部分证据。审计未查看截图像素；不是全部页面EN/ZH×light/dark，也不是375/393/430全宽度验收。Hero状态栏、Captured显式poster、透明水印收尾变化在Final2之后，需新验证。 |
| G03 编译/静态验证 | Internal与runner `TEST BUILD SUCCEEDED`；79项单元、9项UI通过；工程保护通过；API有限校验7正例＋3场景＋6负例、107引用 | 有界通过。4条AppIntents构建工具警告记录在READBACK；完整Draft2020元模式未运行。此批不含所有历史测试，也不自动覆盖收尾之后代码。 |
| G04 核心导航 | 9条UI：Chapter内联视频/中文补记、日历空日回最新、Captured展开关闭、Lifestyle→Chapter→原图鉴、Memory搜索返回、Device圆盘、套餐预览、兴趣优先；身份恢复/退出等由APP121Identity单元覆盖 | 已运行路径V。没有据此确认每个首次使用/登录页面、所有弹层分支、每项权限或全部异常导航；真实登录未接。 |
| G05 状态与输入 | 七项选日失败/乱序恢复均有passed行；Profile保存失败/冲突/取消/异步头像测试；兴趣保存失败保原字节；搜索键盘不抬底栏；明确空日；购买预览不改权益 | 已测项V；断网/后台/系统权限等所有组合不能由这些用例推导。日历长列表与>5条真实接口适配仍待联调。 |
| G06 媒体 | 打包资源可读、角色组合、2秒Hero、片段时长、静音30秒Recap、单Live选择单元通过；内联视频播放/暂停、单角标动作面板、照片无视频控件UI通过 | 分享/保存按钮存在与打开面板V；这9条UI没有完成实际系统分享或照片写入，不能写导出全链路通过。透明水印/新poster/状态栏后续修改另验；真实有声及服务产物未接。 |
| G07 数据保护 | demo notes/stars按会话隔离及重开、退出保留无关本机资料、旧偏好迁移、导入时间/GPS保守转换测试通过；代码静态review开关隔离；当前候选未含私人旧bundle | 部分V。真实旧iPhone原位升级未验；未进行网络抓包，不能将静态无新增上传路径写成全面网络审计。真实账号scope隔离、迁移与云授权仍是接入门槛。 |
| G08 GitHub | 发布初审与最终候选复扫已记录；主任务报告已通过API创建并回读新私有库 [Nexleap-Tech/nexleap-1029](https://github.com/Nexleap-Tech/nexleap-1029)，private=true | 仓库创建由主任务提供回读结果；本子任务没有再请求远端。尚未push，最终commit、远端分支/标签及内容回读待主任务发布收据。 |
| G09 iPhone | 无本批物理iPhone安装/运行收据 | 未完成；不以模拟器通过或历史手机安装记录替代。原位安装后记录设备/OS/build/hash/步骤与保留数据结果。 |
| G10 后端/设备/算法 | 契约草案与本机演示可供交接 | 未接通，不在此次前端演示通过范围；待接收方签收、真实任务/ACK/产物及失败恢复证据。 |

当前源码仍在收尾。Final2之后的Hero状态栏、Captured明确poster及透明水印修改必须与新的构建/针对性验证对应；本表不把旧通过结果自动迁移到新二进制。机器可读摘要保存了来源文件hash与测试名称，完整 `.xcresult` 留在原证据目录。

文档内接口草案完成只证明交接内容存在；签收、真实服务实现、算法质量与量产发布各需后续独立证据。Wire/原生字段差异见后端交接13.1及JSON的`x-nativeAdapterMap`，尤其manual_video↔video、毫秒↔秒、字节↔GB、scope与存储域、补记save/remove，不得直接把当前ViewModel当网络载荷。

## 8. 回滚与后续对接要求

1. 保留原1024过程和旧APP121检查点；本工程独立维护，不用重写历史来制造“从来都正确”。
2. 对每个新增/修改页记录对应 Txx、Sxx、Cxx、实现文件、截图及测试结果；规则变更必须给 supersedes 关系。
3. 接口冻结后将 draft.1 升为新版本并记录兼容映射；不原地更改已经签收的字段语义。
4. 上线真实网关前仍保留demo/local fallback，启用开关必须不会自动上传旧素材或恢复旧任务。
5. GitHub代码/受控演示素材/私人实验素材分别审核打包；用户允许内部展示不等于允许将私人素材放入新远端仓库。
6. 手机更新保持原bundle/data，不以卸载清空解决迁移问题。先验证迁移和备份，再升级。

## 9. 文档自身验证记录

- `API_CONTRACT_1029.json`：49个数据定义，29个语义操作，7个脱敏样例；JSON解析及107条本地`$ref`目标检查通过；未定义列表数量上下限。补记操作使用明确的upsert/delete，非隐式空字符串清除。
- 七个样例通过本次有限关键字检查（类型、required、额外字段、引用、oneOf/anyOf/allOf/if/then、enum/const、数值范围、时间/日期格式）；空字符串/纯空白upsert、带正文delete和无版本delete的负例须拒绝。这不替代完整JSON Schema元规范校验或适配器跨字段验收。
- 可重复脚本 `scripts/validate_api_contract_1029.py` 已保存。2026-10-29复核指定runtime Python3.12.14没有jsonschema/referencing/fastjsonschema；未安装依赖。7个原例＋3个数量/排序场景通过有限检查，6个负例被拒绝；107处引用解析通过。完整Draft2020元模式仍未运行，结果见 `CONTRACT_VALIDATION_1029.json`。
- 三项新增场景包含6章与每章7/1/0/2/9/6段、单章7段及零章；字典序不同的ID保持服务给定数组次序。不能将fixture序列化通过声称为真实适配器或原生视觉验收。JSON中的`x-invariants`仍须验收设备ACK时序、真实授权和文件时长。
- 本文未修改Figma、代码、后端或固件；节点映射来自本地回读证据，不是本子任务的新一轮Figma点击验收。


## 10. 最终实现复核补充

见 `IMPLEMENTATION_CONTRACT_REVIEW_1029.md`。`DemoLifestyleFixtures` 仅接入演示分支，统计明确标记为示例，真实资料仍经repository提供。`Nexleap1029DiarySelectionTests` 增至7项，第7项补充从今天快速连续选日失败后应恢复今天。此前本子任务只做语法检查；现已回读Final2单元日志，七项均有passed记录（含第7项）。以第7节Final2证据为准，不能将该结果推导为未运行的新代码或真机通过。
