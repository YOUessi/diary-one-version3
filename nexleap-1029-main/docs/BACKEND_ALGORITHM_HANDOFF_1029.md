# Nexleap-1029 · 后端、算法与设备交接

版本：2026-10-29 / draft.1。状态：**前端需求已整理；接口提案待接收方共同冻结；不代表服务已部署或联调通过。**

本文件与 `API_CONTRACT_1029.json`、`DESIGN_TRACEABILITY_1029.md` 一起使用。JSON 是可验证的载荷草案，不是已经上线的 OpenAPI，也不指定真实服务地址、账号、密钥或支付通道。

## 1. 本次交付的位置

当前工作是在独立工程 `Nexleap-1029` 中，按干净 Figma 文件 `wAN41az3LOhcp2Jb1peZqv` 实现原生前端。设计基线为 UI-DEV-057 的 S01–S57、C01–C20；UI-DEV-061 只补充最新演示素材，不重写产品规则。文件在源端可能仍显示旧名称附加 Copy，以 **file key** 识别，不能仅按名称识别。

基线原文已随原生仓库保存：[S01–S57 规范](design-1029/standards-snapshot/DESIGN_STANDARDS.md)、[页面/状态清单](design-1029/standards-snapshot/PAGE_COVERAGE.json)、[C01–C20 Figma 规则回读](design-1029/standards-snapshot/evidence/figma-1029-contracts-render-content.json)。[来源与 SHA256](design-1029/standards-snapshot/SNAPSHOT_PROVENANCE.json) 记录原规划工程 `Nexleap-Diary-One/04_App/design_handoffs/UI-DEV-057_2026-10-29/` 的逐文件来源；不要求接收方另有整个规划工程。

三种证据必须分开：

| 类别 | 本文件的含义 | 不能推出的结论 |
|---|---|---|
| 已确认产品规则 | 来自用户确认并整理进 057 的行为、范围、视觉要求 | 不等于已有后端、设备或算法实现 |
| 接口提案 | 为实现规则而提出的稳定 ID、字段、ACK、版本和失败协议 | 字段名、枚举、地址、阈值尚未由各方共同冻结 |
| 当前前端/演示 | 本机可观察的页面、选择、播放、编辑和存储能力 | 不等于真实登录、上传、聚类、支付、OTA 或商业上线 |

本工程保留 `NEXLEAP_FRONTEND_REVIEW` 隔离。旧代码中存在云任务客户端，不代表本版本启用了它；不得自动恢复历史云任务。默认使用演示或本机适配器，新增服务适配器必须通过后述接入门槛再启用。

## 2. 已确认的规则与所有权

| 范围 | 已确认规则 | 负责输出/决策的一方 |
|---|---|---|
| 内容数量 | 每天 Chapter、每章正文素材均不由 UI 设置上下限；不截断、不复制凑数。Hero 独立，不计正文数量 | 后端/算法输出有序列表，前端完整呈现及分页 |
| 内容形成 | 不强行生成；Aha 本版暂缓，旧数据不删除。Photo collage、Illustrated memory、Try another 暂缓 | 算法判断资格；服务发布状态；前端隐藏暂缓入口 |
| 同日生成 | 不给用户“同一天重新生成”入口；一次总结式生成 | 产品与服务进一步定义日界线、一次的对象、晚到素材及失败恢复，UI 不自行决定 |
| Daily Recap | 满足条件后自动生成，固定 30 秒，主要复用 Chapter 素材；无资格不强行生成。原声默认关闭，预览与导出一致 | 算法/媒体服务判断资格与产片；前端只展示有效结果 |
| Life | 固定两行日期＋右侧缩略日历及灰色箭头；无首页 logo、搜索、重复 weekday、All/Starred 行。日期随阅读位置变化 | 前端；阅读日依据服务给出的 dayId |
| Chapter | 首页封面与详情 Hero 为 2 秒静音循环；正文 Live 2–5 秒静音循环，有 LIVE 角标；手动视频保留实际完整时长，点击播放有声；照片静态 | 媒体服务给角色及资源，前端按角色播放 |
| Chapter 媒体操作 | 正文直接内联，不再另开重复放大层；右上一个紧凑入口打开分享/保存 | 前端和本机导出适配器 |
| 通用媒体 | Memory 素材、Recap 从来源位置展开，背景虚化；图片没有时间轴/播放控件 | 前端 |
| 手动拍摄 | Captured by me 只展示经来源证明的手动拍摄；手动导入相册不等于手动拍摄 | 设备/来源元数据提供 captureOrigin；前端不猜 |
| 搜索 | 本机标题、叙述、标签、用户补记匹配；本阶段不调用搜索 API，不加大模型 | 前端本机索引；账号域仍须隔离 |
| My lifestyle | 跨日期生活方式图鉴，不是标签列表；次数是活动次数，不是素材数或 Chapter 数 | 算法给活动实体、统计、证据、覆盖区间；前端展示 |
| 导入 | Device 底部低调测试入口；只导入用户选中的相册/本地项；时间、地理元数据尽力保留及标明来源；**导入不是上传授权** | 本机导入器；云传输需另外的明确授权范围 |
| Device | 干净产品图；无引线/热点/设置齿轮/Settings 页面；连接、电池在型号上方；轻量两列设备/云存储；Automatic capture → Left Dial → 固件/测试导入 | 前端呈现，设备/服务报告真实状态 |
| 圆盘 | 配置左侧实体黑色圆盘，四档 Photo→15 秒→30 秒→长视频；默认 Photo；向上每 20°下一档、向下反向、循环；长视频默认 120 秒，可换成 300 秒 | 设备协议负责真实模式与确认；前端草稿不等于已应用 |
| 存储方案 | 免费 60 GB；500 GB 为 US$5/月；1 TB 为 US$8/月；Account 购买入口，Device 只读 | 商业规则中的这三项已定；权益、用量和购买结果由服务确认 |
| 偏好 | 先选已有 tag，可搜索；找不到后才出现自定义入口；用户保存不自动重写已有记忆 | 前端选择；服务/算法定义偏好版本和应用范围 |
| 个人内容 | My story、头像、昵称、收藏与生成内容分开；Save 才生效，未保存关闭确认；超过五行补记可折叠 | 本机用户内容存储，后续账号同步需独立合同 |
| 删除原件 | 确认后永久删除 **App 内副本**，无最近删除；保留生成记忆，不删除相册、设备、云端原件 | 本机资源层；不能扩大为远端删除 |
| 开屏/账号 | 黑底白 Nexleap＋Just Explore 约 2.5 秒，无 Enter；Apple/Google/邮箱演示流程、使用说明、退出；退出演示保留本机资料 | 前端演示；真实身份、会话、账号隔离由服务接入 |
| 双语/主题 | 中文、英文和明暗模式覆盖系统文案/状态/弹层；用户写的文字不自动翻译 | 前端；服务生成文案携带内容语言 |

### 2.1 禁止把演示数字变成算法规则

演示中的三天、每章五段（两 Live、两照片、一段 10 秒视频）、五次活动、64 GB 设备、82% 电量、1.0.3 固件、固定等待时间，以及旧浏览器的 8 项/500 MB 保护，都不是产品阈值或硬件承诺。缺少某类型素材时不填假素材；无数据不写 0。正式容量来自设备，正式状态来自确认。演示素材来源和原创/引用标识应留在素材清单中，不能当成用户真实经历或算法分析结果。

## 3. 端到端责任与阶段

```text
用户选择 / 设备明确同步范围
  → 本机读取与校验 → 原子保存本机副本与元数据
  → [另有明确上传授权 + 服务已接入]
  → 上传会话 → 校验到达 → 处理任务 → 算法候选与裁剪/聚类
  → 服务发布不可混淆的结果身份与状态
  → 前端按服务顺序阅读/播放
  → 用户补记/收藏/反馈分别存储
  → 明确的分享/保存动作 → 产物与系统回调
```

1. **手机**：系统选择器、原始元数据和可信度、本机文件保管、受控传输、播放、UI、本机搜索、用户编辑、分享/保存。固定算法是否下沉不是本次前端擅自决定的事项。
2. **后端**：身份与账号隔离、授权范围、传输/任务/资源生命周期、排序分页、版本与幂等、结果发布、权益/用量、错误恢复和审计。不能用 HTTP 202/上传完成替代算法已完成。
3. **算法**：Chapter 资格、聚类、排序建议、选片、Live/Hero/Recap 产物策略、生活方式形成与证据。前端提供需求约束，不冻结模型、权重、阈值或每天配额。
4. **设备/固件**：真实连接、存储/电量/录像清单、拍摄来源、圆盘当前状态、开关 ACK、升级状态。App 的演示状态切换不得进入量产通道。
5. **模型 API**：若算法方选择云模型，由服务侧调用和管理凭据。客户端不内嵌长期模型密钥，不把“接口返回”与“内容真实可靠”合并为同一验收。

## 4. 通用数据约定（接口提案）

### 4.1 身份、版本、排序

- `scopeId` 是服务确认的账号/演示域，不接受由任意客户端值切换他人数据；认证中间层必须校验所属关系。
- `dayId`、`chapterId`、`mediaId`、`generationId`、`revisionId` 稳定且不由标题/数组下标生成。所有关联保留所属域。
- `MemoryReference` 延续现有 `(dayID, resultID, revisionID, chapterID)`。正文、补记、收藏、反馈不能只用日期当键。
- 服务返回有序数组及 `orderKey`；同时间项仍有稳定顺序。前端不可为了排版重排或根据文件名推断顺序。
- 分页使用不透明 `cursor` 与 `snapshotId`，`nextCursor=null` 才是本页快照末尾。页面尺寸是请求/响应约束，不是内容生成上限。
- 增量读取区分未加载、明确空、部分结果、已完成快照。未知资源类型/枚举应走降级适配，不崩溃、不猜成成功。
- 内容版本变化不覆盖用户补记。用户修改携带 `expectedVersion`；冲突保留草稿，读取新版本后让用户处理，不静默覆盖。

### 4.2 时间和位置：不能补造

| 字段 | 来源 | null / 不可用含义 |
|---|---|---|
| `importedAtUTC` | 手机本次导入时钟 | 始终是导入时刻，不用于伪装拍摄时刻 |
| `capturedAtUTC` | Photos 资产日期或带明确时区偏移的内嵌时间 | 无可信绝对拍摄时刻 |
| `capturedLocalDateTime` | 文件内嵌民用时间，或可证实的原始当地时间 | 不用当前手机时区反推未知拍摄地点的当地时间 |
| `captureUTCOffsetMinutes` | 原始元数据明确偏移 | 不知道拍摄时偏移；不能拿导入时偏移替代 |
| `timeZoneIdentifier` | 明确元数据或标注为推导的来源 | 未知，不自行填 Asia/Shanghai |
| `timeSource/timeZoneSource` | 逐字段来源标签 | 来源丢失必须保留为 unknown，不提升可信度 |
| `location` | Photos / 内嵌定位 / 经授权设备定位 | 未提供、无权限、被移除等；不可用当前手机位置代替 |
| `coordinateSystem` | 来源明确提供的坐标系 | 未确认坐标系，不能自动声称 WGS84 |
| `dayId/dayAssignmentSource` | 服务归日决定 | 日界线/旅行跨时区规则待定，客户端临时展示归日不是正式归属 |

现有 `RawAsset.capturedAt` 非可选；`captureTimeTrust == IMPORT_TIME_FALLBACK` 时其值是导入兜底时间，出站 `capturedAtUTC` 必须为 null。现有 `ImportMetadataPreview.swift` 已有更保守的转换：Photos 绝对日期不证明原始 UTC 偏移；无偏移 EXIF 可保留当地时间但绝对时间为 null；坐标系不明时为 null。接入不能绕过该转换直接序列化 ledger。

坐标、时间、文件内容分别取得授权；读取相册元数据不等于授权将其发送到云端。Photos `localIdentifier`、本机路径、沙盒路径不得进入公共载荷、URL或日志；用本机资产 ID 与服务资产 ID 的受控映射。

### 4.3 `importSource` 与 `captureOrigin`

| 示例 | importSource | captureOrigin |
|---|---|---|
| 用户在系统相册中选择一段视频 | photo_library | unknown，除非有可靠设备来源证据 |
| 用户从 Files 选择素材 | local_file | unknown，不能因用户点击导入变成 manual |
| 设备自动录像同步 | wearable_transfer | automatic（设备事件/清单证明） |
| 设备按键拍摄同步 | wearable_transfer | manual（设备事件/清单证明） |
| 明确编写的演示素材 | bundled_demo | manual/automatic/unknown 可作为标注的样例，不声称真实设备记录 |

`Captured by me` 按 `captureOrigin == manual` 过滤，不能按“用户主动导入”“照片类型”“Hero 被选中”判断。旧 `RawAssetSource` 把来源合在一个 enum 中：`PHOTO_LIBRARY_TEST`/`LOCAL_FILE_TEST` 不推导拍摄来源；`DIARY_ONE_AUTO`/`DIARY_ONE_MANUAL` 才能在有设备来源保证的适配路径分别映射。

## 5. 导入、上传、处理、发布必须分层

### 5.1 状态与 UI

| 层级 | 状态提案 | UI 表达/成功依据 |
|---|---|---|
| 本机选择 | selecting / cancelled | 取消不启动任务、不生成素材记录 |
| 本机导入 | validating / importing / stored / failed | 实际读取/保存进度；持久化完成才“已保存到此手机” |
| 上传授权 | not_requested / granted / revoked | 当前默认未请求；没有授权不可建立云上传任务 |
| 上传 | pending / transferring / verified / failed / cancelled | 服务校验媒体内容/清单一致后才 verified |
| 算法任务 | queued / processing / publishing / succeeded / failed / cancelled | 服务器 jobId、revision 和真实阶段；无进度时不编百分比 |
| 日结果 | unknown / pending / published / no_content / failed | published 有可读结果；no_content 是已确定不形成，不等于请求失败 |

本版本本机导入成功后停在 `stored + integrationStatus=not_integrated`，不得显示真实“云端处理中”。Life 采用头部下方窄状态条；就绪内容不被阻塞；无无限孤立 spinner。演示任务必须独立命名空间，不能自动读取或上传真实导入内容。

### 5.2 幂等、取消与恢复

- 同一次用户动作生成并持久化 `clientOperationId`；重试保留幂等键，服务返回同一操作/资源。不同正文或资产范围不得复用键。
- 上传授权记录包含明确的资产 ID 范围、允许的元数据类别、目的、授权时间、撤销状态。服务确认的授权不能由客户端随意伪造为已授予。
- 断网/退出时停止客户端新传输；撤销已在服务处理的任务需要服务回执。关闭页面不是远端取消成功。
- 超时属于 `outcome_unknown`：先查询原 operation/job 状态，再决定重试，不能再次创建“当天总结”。
- 失败任务恢复与用户主动重新生成是不同操作。服务需给 `retryAction` 和原 `generationId`；前端不新建另一个生成身份来绕过“一次”规则。
- `requestId` 与当前 session scope、请求世代匹配；退出/切账号/取消之后迟到的响应不能重新打开页面、改写当前资料或导入到另一账号。
- 校验内容哈希，确认到达后再改变远端成功状态。本机去重不自动代表跨账号云去重许可。
- 恢复时核对保存清单与本机文件一致性；本机导入保持当前原子语义，取消/失败不发布半完成选择。

## 6. 算法输出与媒体契约

### 6.1 Chapter / 日结果

输出 `DayTimeline` 包括 `scopeId/dayId/generationId/revisionId/summaryState/dayPresence/orderedChapters/recap/continuation`。每个 Chapter 包括稳定身份、有序正文、时间区间及来源、标题、短叙述、显性 tags、静态封面、独立 Hero、可选领域证据。空、少、多均合法。

标题和叙述应贴近用户经历，不机械罗列检测标签，不虚构情感/动机。无法确认的实体/地点不作为事实输出。文案语言和来源要显式，UI 不能为固定行数切断事实或把算法输出改成别的故事；封面可有限行展示，全文在详情保留。字数阈值、模型 prompt 和评估标准由算法另行确认，本合同不编造字数配额。

### 6.2 媒体角色

`mediaType`（photo/video）和 `presentationKind`（photo/live/manual_video/hero_loop/recap）独立。资源至少提供 poster、playback、export 三种用途的引用及状态；缺少某一用途不等于其他用途也不存在。

- Hero：独立 2 秒静音循环资源，不能把任意长视频当 2 秒已裁剪产物。
- Live：2–5 秒循环片段，源素材/裁剪范围可追溯，静音，不以用户点击照片伪装视频。
- 手动视频：保留真实全长；可能 15/30 秒，也可能设备长视频档对应内容。前端不按演示 10 秒自动截短。
- 视图 crop 为 3:4，原始最终画面为 9:16；服务明确像素尺寸和方向变换。显示裁切不覆盖原件，导出版本单独定义。
- `durationMs` 读取真实资源；显示秒数与播放器来自同一资产版本。坏资源有明确不可用状态及返回/重试。
- 同时最多一个有声播放器，Live 仅当前最可见段运行；后台/离屏/系统分享暂停。手动视频结束不跳下一个。减少动态效果采用静态 poster/可手动操作，不依赖无限自动循环。

### 6.3 Daily Recap

算法/媒体服务输出资格（eligible/ineligible/undetermined）、reasonCode、30 秒有效资源、源 Chapter/素材引用、原声轨可用性、结果版本。前端不以“至少两章”判断资格，不放 Generate/Run again，不填满不够的素材。`originalAudioEnabled=false` 是已定初始设置；若用户打开，预览和导出请求使用同一选项。服务返回产物实际时长与音轨信息；导出后需验证，不能仅凭 UI 标记声称一致。

### 6.4 My lifestyle

算法输出领域 `domainId`、生活方式实体 `collectionId`、形成状态、标题/封面、统计区间、独立活动 ID、可选指标、证据列表、更新时间。示例：钓鱼的活动次数/鱼种/地点；Citywalk 的街道/城市/国家；跑步在用户授权下的 HealthKit 里程等。

每个指标提供 `value|null`、单位、来源类型、统计覆盖、证据 ID 与必要的不确定性。未知不能写 0；同次活动跨多 Chapter 不重复计数；撤回证据后的重算/合并由服务决定。UI 不从标签频率现场编出图鉴，不把“超过五次”示例冻结为统一门槛。

本批原生 `DemoLifestyleFixtures` 是独立设计夹具：仅 `DemoMemoryCollection` 调用，`isIllustrative=true`，详情明确显示示例说明，指标标签、来源与月份均注明示例。三套图鉴中的 6/7/8 次出行与 3 处地点不来自三个演示片段。真实 `MemoryHomeView` 分支使用注入 repository 的结果；示例不能写入真实档案、上传为行为记录或当作算法验收。

## 7. 用户数据、账号、偏好和反馈

### 7.1 接入前提

现有 `NexleapIdentityGateway` 提供 restore/signIn/requestCode/verify/signOut/cancelAuthentication。真实替换时返回经验证的 session、scopeId、provider 和 mode；UI 不保存 access/refresh token 或原始平台凭据，长期凭据由安全存储适配器管理。

演示验证码、重发倒计时、有效期都是 fixture。真实邮箱挑战须由服务返回 challengeId、expiresAt、retryAfter；错误区分格式错误、无效/过期、限流、离线、取消、会话过期。客户端倒计时不是有效性裁决。

当前 `.id(session.id)` 重建导航不等于账户数据隔离。接真实登录前必须统一 profile、notes、stars、search index、jobs、media cache 的 scope；演示资料导入真实账号、游客迁移、退出后离线可见性均待定，不能默认合并。

### 7.2 本机编辑与同步

用户补记与 AI 叙述独立存储。补记 mutation 带内容身份与 expectedVersion；保存成功才能更新展示。操作必须明确为 `action=upsert` 或 `action=delete`：upsert 的 text 必须有非空白内容，delete 的 text 必须为 null 且携带已有版本。**空字符串不隐式删除。** 原生适配分别调用 `UserStoryStore.save` / `remove`；保存失败保留草稿，取消恢复已存版本。偏好选择使用稳定 interestId 与 catalogVersion，展示标签可翻译，ID 不随语言改变。现有自定义文本保留原语言；保存偏好不触发旧内容重生成或删除。

照片/昵称本阶段只在本机保存。未来同步必须单独获得定义和授权，不能因为登录服务接通就自动上传已有头像/补记。搜索包含用户补记不意味着授权将其发送云模型。

Chapter feedback 带 MemoryReference、reason、可选 note；本机保存与远端已接收分开。General feedback 是另一条支持反馈流程，不能悄悄附带素材、GPS、补记。反馈不等于改写已发布 Chapter，更不自动再次生成当天。

## 8. 设备、圆盘与固件

### 8.1 数据新鲜度

`DeviceSnapshot` 包含 deviceId、连接状态、电量（nullable）、充电状态、设备总/已用字节、newRecordingsCount、firmwareVersion、reportedAt、snapshotVersion、freshness。连接断开后显示未知或明确的过期读数，不能用 fixture 代替。设备总量为 null 时不显示 0/64GB。云存储是另一个服务快照，不与设备连接状态混淆。

### 8.2 配置请求、ACK 与迟到消息

前端维护三个独立值：`reported`（设备上报）、`draft`（正在编辑）、`pending`（已发送待确认）。只有匹配设备/会话/commandId/configVersion 的 **applied ACK 或权威状态读回** 才更新 reported。

配置请求字段提案：`commandId/deviceId/connectionEpoch/expectedConfigVersion/desiredLongVideoSeconds/desiredAutomaticCapture`。每种命令只传对应字段，开关/时长不能随空值被误清除。

ACK 区分 accepted（收到）、applied（生效）、rejected、outcome_unknown。accepted 不能显示已应用。超时先读回；旧连接 epoch 的 ACK、旧版本 ACK、不同设备 ACK 不覆盖新值。断联保留草稿，说明尚未应用，不显示虚假成功。

圆盘实体上/下转事件应包含当前真实模式与事件序列或等价去重/排序保障；App 模拟转动只在演示。20°的手势/去抖、开机默认与持久化、录像中能否切档、左右实体按钮用途、隐私旋转状态映射需固件共同确认，本合同不发明硬件控制命令。

### 8.3 OTA

版本在页尾；检测到真实更新才提示。download/install/reboot/reconnect/confirmed 等状态由协议给出；电量门槛、联网条件、签名、回滚、断电恢复、升级窗口未定。前端不能通过等待若干秒宣称升级成功，也不能重新增加 Device Settings 页。

## 9. 云存储方案、导出与删除

### 9.1 方案与权益

确认的展示值只有 60GB 免费、500GB US$5/月、1TB US$8/月。服务 plan catalog 应包含稳定 planId、容量展示单位、计费周期、地区/币种价格、可售状态；实际 quotaBytes、usedBytes、entitlementVersion 来自服务。GB/TB 对应十进制还是二进制 quota、税、渠道价格、试用、自动续费、恢复购买、退款、欠费/降级与超限行为尚未确认。

购买点击只产生选择或结算交接，不改变当前权益。payment pending/cancelled/failed/verified 分开；只有可信权益服务回执可更新当前方案。不能在未定规则时写“自动续费”“可随时退款”等承诺。

### 9.2 分享、保存、水印

`ExportRequest` 指定 asset/revision、目的（share/save）、原声选项、裁切策略和明确选择的水印选项。`ExportReceipt` 返回实际产物的校验、尺寸、时长、音轨/水印状态。system share opened≠share completed；取消不报成功。Photos 权限拒绝、文件缺失、空间不足和导出失败分别处理。

照片水印开关及 Nexleap 母标＋小写 one A 已确认。生产默认、观看与导出作用范围、视频/Live 是否同规则、旧文件如何处理尚未确认。当前本机预览默认值不成为生产默认，渲染预览角标不代表已经烧录文件；不重复烧录已有水印。

### 9.3 删除范围

唯一已确认的 Delete Original 操作是 `deleteAppCopy`：显示明确不可恢复确认后删除 App 内原件副本。不能调用云端/设备/Photos 删除。生成结果、My story、stars 和可独立存在的衍生资源保留；引用原件已不存在时明确显示资源不可用，不删除整章伪装成功。资源引用计数、衍生资源保留策略与磁盘统计须由资源层核实，重复操作幂等。

Privacy 页“删除账号及数据”“导出我的数据”不是 Delete Original，属于尚未接通的服务能力与法律范围，不能用本机清空作为替代。

## 10. 接口操作清单与接入顺序

JSON 的 `x-operations` 定义语义操作名，不编造已部署 HTTP URL。建议按以下顺序共同冻结，每一步保留可回滚 feature flag：

| 阶段 | 操作/模型 | 主要接收方 | 启用条件 |
|---|---|---|---|
| I0 离线合同 | Media、Time/Location、MemoryReference、DayTimeline、Page、错误 | 前端＋后端＋算法 | 字段/nullable/版本校验、固定样例通过；无需上传 |
| I1 本机媒体 | LocalImportBatch、导入 receipt、导出资源 | iOS＋媒体 | 只选中项、元数据真实/缺失处理、取消/崩溃恢复 |
| I2 身份 | identity.*、Session、Challenge | 账号后端＋iOS | 账号域隔离、token边界、迟到结果取消、退出策略确认 |
| I3 受控传输 | authorizeUpload、create/resume/cancelUpload、JobSnapshot | 后端＋iOS | 明确授权、幂等、真实进度、重连、无自动整库上传 |
| I4 结果发布 | readDay/readChapter/readCalendar/readRecap | 后端＋算法＋iOS | once-summary定义、稳定排序、资源可用性、无数量截断 |
| I5 个人修改 | story/star/preference/feedback | 账号后端＋iOS | expectedVersion、独立所有权、应用范围、无自动重生成 |
| I6 设备 | snapshot、sync、command、ack、firmware | 固件/SDK＋iOS | 真机命令与ACK、未知容量、失败恢复；诊断SDK证据单独核实 |
| I7 商业/图鉴 | plans/entitlements、lifestyle、account/privacy | 各服务＋产品 | 商业/统计/权限定义确认，服务与UI状态验收 |

接口变更记录 schemaVersion、设计规则引用、迁移、回滚、兼容期、负责人、证据。不得因 UI 变化直接要求算法重训；先判断是展示适配、资源衍生还是算法语义变化。

## 11. 尚未确认项（不能由开发擅定）

| ID | 问题 | 在确认前的处理 |
|---|---|---|
| U01 | 一次总结的对象、日界线、旅行跨区、触发时机、晚到素材 | 无重新生成按钮；只消费明确的服务结果，不启动猜测式生成 |
| U02 | Chapter/Recap资格、聚类/权重/排序、失败恢复、正式时长容差 | 只要求角色/真实时长/有效状态，不把样例计数当门槛 |
| U03 | Lifestyle形成/合并/统计去重/更新，健康权限和证据置信度 | 可选指标＋证据，缺数据留空，不伪造分析 |
| U04 | 正式账户、游客迁移、退出缓存访问、隐私/法律/支持渠道 | 演示域与本机域隔离，未接服务如实表达 |
| U05 | 方案税费/渠道/续费/退款/降级/超限/恢复购买、字节配额单位 | 只显示已确认容量和月价，当前权益不由点击更改 |
| U06 | 设备协议、连接epoch、圆盘录像中切档/保持/事件顺序、隐私旋转 | 采用可替换命令适配层，真实 applied 状态等 ACK |
| U07 | OTA条件/签名/进度/回滚/恢复 | 保留状态/提示设计，不执行假升级 |
| U08 | 水印默认、观看/导出、photo/video/live、旧文件 | 本机预览选择明确标注，正式策略未冻结 |
| U09 | 通知事件、频率、默认值、远端推送与系统授权关系 | 保存本机偏好不声明已授权/送达 |
| U10 | 上传授权文案/有效期、撤回和在途处理、云保存/清理策略 | 默认不传输；仅明确范围才能接入 |
| U11 | 偏好正式词表、ID版本/弃用、算法应用时间、用户文案限制 | 目前本机选择；不静默改历史输出 |
| U12 | 历史Aha数据及收藏兼容；生成内容修订与一次生成关系 | 暂缓显示但不删历史记录；兼容适配单独迁移 |

## 12. 接入前必须补齐的验收证据

每项记录 build/commit、schemaVersion、服务版本、素材清单哈希、设备/系统、步骤、实际结果和失败日志（去除敏感数据）。不同层的通过不能互相替代。

- 时间：有偏移视频、无偏移 EXIF、Photos日期、无GPS、编辑过日期、跨日/跨区、未知坐标系。断言导入时间不会变成拍摄时间。
- 来源：相册导入但来源未知不得出现在 Captured by me；设备手动/自动来源分开；演示不进入真实算法队列。
- 数量：0、1、超过旧示例5章；0、1、超过旧示例5素材；多页、同时间稳定序、部分资源失败，不填假数据。
- 状态：本机导入成功但未接云、无授权、离线、取消、超时未知、重复请求、后台恢复，均不会宣称上传/算法成功。
- once-summary：同一操作重试仍为同 generationId；错误不能通过新建生成绕过；晚到素材处理由已批准策略决定。
- 媒体：Hero2秒、Live2–5秒、真实手动时长、内联、单有声、离屏暂停、减少动态；资源导出时长/声音/水印真实验证。
- 用户内容：补记取消/保存/冲突、收藏稳定、反馈本地与远端区分、切账号迟到响应、退出不删本机资料。
- 设备：未知容量、过期快照、不同设备/旧epoch ACK、accepted尚未applied、失败/重连读回；配置演示不假冒真机成功。
- 商业：选中方案≠购买完成；取消/失败/延迟权益/恢复购买；价格只按正式目录；未定政策不展示承诺。
- 导航/视觉：EN/ZH、light/dark、375/393/430宽、长文本、键盘底栏、背景不可聚焦、来源返回、空/未知/失败、登录与教程完整闭环。

## 13. 当前代码接缝与证据边界

以下是本次文档撰写时的代码读查结果，**存在文件不等于所有行为已验证**；最终实现和测试记录由主任务补入 `DESIGN_TRACEABILITY_1029.md`。

| 接缝 | 文件/类型 | 注意事项 |
|---|---|---|
| 原始资产 | `DiaryOne/Domain/RawAsset.swift` | 旧source枚举/非可选capturedAt需要保守转换，不改写历史ledger |
| 元数据预览 | `DiaryOneInternal/ImportMetadataPreview.swift` | 明确nullable、来源、坐标系未知，本机draft合同，未接上传 |
| 导入状态 | `DiaryOneProductUI/Models/LifeImportStatus.swift` | 本机结果；故意没有processing case，不能冒充服务进度 |
| 列表/详情 | `ProductViewModels.swift`、`MemoryDetailModels.swift` | `DiaryRepository`、`MemoryRepository`、`MemoryDetailRepository` 与 `MemoryReference` |
| 身份 | `Models/NexleapIdentity.swift` | 网关/控制器与request generation；账号隔离仍是接入门槛 |
| 个人编辑 | `UserStoryStore`、本机profile/preferences/feedback stores | 独立内容域，expectedVersion；不默认云同步 |
| 搜索 | `ArchiveChapterSearchSource.swift`、`BasicChapterSearchService.swift` | 本机检索与scope；不添加搜索API |
| 1029配置 | `Models/Nexleap1029Settings.swift` | 长视频120/300、本机水印预览选择、已定套餐与兴趣示例；不是设备ACK或服务权益 |
| 隔离 | `Models/FrontendReviewBuild.swift` | review关闭内部云工具；需验证根注入和任务恢复路径同样受控 |

当前合同未启用任何新网络调用、没有改动算法/固件/SDK，也没有上传用户素材。接收方签收和生产联调记录应另存版本，不应把本草案标题改为“已上线”而缺少证据。

### 13.1 Wire schema 与当前原生 ViewModel 的显式适配

当前 Swift ViewModel 是页面模型，不是网络 Codable 合同。以下差异是需要实现的适配接缝，不能直接序列化 VM 后宣称符合 JSON 草案。

| Wire 字段/语义 | 当前原生字段 | 必须执行的转换或门槛 |
|---|---|---|
| `presentationKind=manual_video` | `MemoryMediaPresentationKind.video` | 显式角色映射；video 是点击播放角色，是否本人手动拍摄仍由独立来源字段决定 |
| `hero_loop` / `recap` | `MemoryDetailVM.heroLoopURL` / `DailyRecapVM` | 单独映射角色，Hero不计正文数量；Recap资格不由前端计数判断 |
| `durationMs: Int?` | `durationSeconds: Double?` | 读入除以1000，输出明确舍入规则；保留null，拒绝无穷/NaN/负值 |
| `StorageReading.usedBytes/totalBytes` | `NexleapStorageReading.usedGB/totalGB` | 采用服务共同确认的单位换算；目前GB展示值不自动确定真实quota字节基数；未知和超额读数不丢失 |
| `scopeId`＋内容四元组 | `MemoryReference(dayID,resultID,revisionID,chapterID)`＋独立store namespace | 当前原生四元组没有scope；身份接入前所有store/cache/search/job必须按经服务验证的scope隔离；只重建导航不够 |
| `UserStoryMutation.action=upsert/delete` | `UserStoryStore.save/remove` | 非空白upsert映射save；显式delete映射remove；空字符串不触发隐式删除 |
| `expectedVersion: String?` | `UserStorySnapshot.version: Int` | Wire版本为不透明版本；维护远端/本地映射，不把任意字符串强转Int；仅核实记录不存在时，create-only null可映射本机初始版本0 |
| `captureOrigin`＋`importSource` | 旧`RawAssetSource`与`capturedByYou: Bool` | 相册/Files导入映射unknown；false不能反推已证实automatic；只有可靠手动来源可映射manual |
| `ResourceRef`可用性/远端locator | 可选本地`URL`、posterURL、当前local-only播放器 | 接入授权下载/缓存层再交播放器；刷新URL不换素材身份；不可用不伪装空内容 |
| `InterestCatalog.catalogVersion/IDs` | 静态`NexleapInterest.catalog`、schema2 `interestIDs` | 当前store拒绝未知ID；接服务前增加词表版本/废弃ID迁移，保留既有选择，不能换词表后把旧记录判坏 |
| LifestyleCollection与示例统计 | `LifestyleSeriesVM.isIllustrative`＋独立`DemoLifestyleFixtures` | 本机演示标识不等于网络字段；设计夹具只进入demo分支。真实指标需由服务给证据、覆盖与来源，不根据示例次数形成图鉴 |
| CaptureMetadata的null和来源 | `RawAsset`＋`ImportMetadataPreview` | 使用已有保守转换；导入兜底不变成真实拍摄时刻；绝对日期不证明原始时区；坐标系未知保留null |

JSON 同步包含 `x-nativeAdapterMap`。本表不要求现在把所有本机ViewModel替换成网络模型；它明确真实服务接入前应做的适配与验证，避免前端演示被误当成已完成网络层。


### 13.2 可重复的离线契约检查

运行 `python3 scripts/validate_api_contract_1029.py --output <新证据路径>`。脚本不安装依赖、不访问网络：已有jsonschema时运行Draft202012Validator及FormatChecker，否则明确使用有限关键字检查。当前环境结果见 `CONTRACT_VALIDATION_1029.json`，完整元模式验证仍未运行。

`contract-fixtures-1029/order-and-counts.json` 包含6章、正文数量7/1/0/2/9/6、单章7段及明确零章三项场景。ID故意不按字典序排列，期望顺序单独记录；schema接受该有序数组，前端不得自行按ID排序、截断或凑数。这是接口结构及序列化检查，不能替代真实适配器或原生长列表滚动验收；空素材允许表达缺失资源，不代表算法应生成空篇章。


### 13.3 Final2 证据与仍未接通的真实行为

2026-10-29只读核对主任务的Final2模拟器收据：79项单元、9项UI通过，包含7项选日失败/乱序恢复。完整有界清单见 [设计追溯第7节](DESIGN_TRACEABILITY_1029.md#7-本轮已回读证据与待补齐账本) 及 [READBACK](evidence-contract-review-1029/final2/READBACK.json)。本节只记录已有证据，不代写最终接受/发布结论；Final2之后视觉收尾仍需新验证。

水印目前的**本机暂定fallback为false**。照片导出读取这一显式本机选择：关闭时保留源字节，打开时生成带标记的新图片；观看叠层是展示层，不等于导出已烧录。视频/Live烧录范围、首次默认、旧文件及正式产品政策仍未冻结。`photoWatermarkPreviewEnabled` 是现有草案字段名，接收方须理解其当前本机实现也用于照片导出选择；不能将名字中的Preview当成忽略导出选择的理由。正式字段命名若调整，需升版本并保留映射。

当前演示资源本身无声，因此“原声开关已显示/传值”和“真实有声音轨预览与导出一致”不是同一证据。已有UI只打开分享/保存动作面板，没有完成系统分享结果或Photos写入；这些真实操作、跨App返回和权限拒绝必须独立验收。真实远程Media ResourceRef、结构化ExportReceipt、FeedbackReceipt、DeviceAck、PurchaseReceipt仍需要服务适配器，不能从本机函数调用推断远端已有回执。


## 063 增补 · 2026-10-30

用户本次批准首页主图改为 Live。复用 `Chapter.hero` 的 `hero_loop` 与封面海报，不要求算法另产一份视频，不计入正文素材数量。前端按可见性、页面/弹层、应用前后台及减少动态效果管理静音播放，同屏择一；资源缺失保留海报，不能因预览失败阻断进入详情。

新增可选草案字段 `Chapter.previewText` 对应 `ChapterSummaryVM.previewText`，仅首页短介绍；`narrative` 保留详情完整文字。本批六组短文案为人工 Demo 编辑，不是算法质量样本，不定义产品字符上限。旧结果没有新字段仍可解析；真实服务适配、缓存/网络/电量策略需联调验证。详见 [063 素材与首页交接](DEMO_MEDIA063_HANDOFF.md)。

## 064 增补 · 2026-10-30

本轮仅调整 Demo 内容和呈现。Tag 移到 Life 左侧时间下面；有具体地点时显示小定位图标与地点，无可靠地点时整项省略，不能用“At my desk”等推测地点填空。用户已允许本轮演示编造地点，manifest 用 `locationIsFictional=true` 明确标记；这些值绝不能进入真实 GPS、聚类证据或用户位置档案。

原生 Demo 新增的 `storageDay` 是保留旧补记/收藏引用的兼容字段，不是要求后端增加的网络字段。正式输出身份必须依合同保持稳定，不能通过改变显示日期重置用户内容。新纸艺 Chapter 使用新 ID，旧模型补记留存，不转移至新章。

人工选段现在兼顾环境、动作、细节、结果，并避开正文视频时间重叠。这是供算法侧讨论的质量参考，不是在本轮单方面冻结聚类、权重、去重阈值或排序策略。各章五个素材、四个演示日期仍不构成产品数量限制。Hero 继续独立于正文数量；只有有预制 Recap 的日期显示 Recap，不强行生成。

本轮海钓/园艺短视频含对应片源声音，纸艺无音轨；此前“当前演示资源本身无声”的描述仅适用于旧包，不覆盖 064。音轨存在与真实分享、保存到相册或后端导出完成仍是不同证据。完整来源、取段、兼容与回滚说明见 [064 交接](DEMO_MEDIA064_HANDOFF.md)。
