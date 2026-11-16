# Nexleap-1029 · GitHub 发布前只读审计

日期：2026-10-29。目标：拟新建私有 `Nexleap-Tech/nexleap-1029`。本次仅检查本机checkout、可达Git历史、待提交文件和已记录认证工具；**未创建仓库、未提交、未推送、未读取任何凭据值**。最终发布及远端私有性回读由主任务执行并另记。

## 1. 当前结论

在本次已检查的范围内，未发现私人相册素材、真实高置信凭据、完整原始长片、安装包或运行归档进入可发布集合。现有历史不需要因为私人Demo bundle而剥离：该bundle没有出现在任何可达历史路径中。保留既有历史有利于回滚。

这是有范围的扫描，不是对未知格式、隐写信息或所有未来提交的绝对保证。代码仍在并行修改；最终stage与push前应对实际候选提交重新检查一次，不能用本记录替代后续新文件审核。

## 2. 历史与当前工作树

| 检查项 | 实际结果 |
|---|---|
| 审计时基线 | `9d0e000` / APP121；新实现尚未提交 |
| 可达历史 | 62个commit、844个独立blob |
| blob累计原始大小 | 11.57 MiB |
| 历史最大blob | 0.697 MiB，品牌设备渲染 `D1NexleapDevice.imageset/nexleap-one.png` |
| 历史视频/长片 | 未发现 `.mp4/.mov/.m4v` |
| 历史图片 | 22个媒体/归档候选路径实际均为品牌资产或APP118/119界面验收图；抽看两张APP119图为偏好半窗和搜索键盘画面，没有相册内容 |
| 当前旧私人bundle | `DiaryOneInternal/Resources/NexleapDemoMedia.bundle/`不存在、tracked为0 |
| 旧私人bundle历史 | 所有可达历史路径为0 |
| 当前运行/私人目录 | `RuntimeData/`、`Fixtures/Private/`、`Config/Local.xcconfig`均未进入可发布集合 |
| 当前完整源片目录 | `assets/sources/`实际文件为0；清单中可保留来源路径文字，但未打包原始长片 |
| 当前归档 | 未发现待发布 `.ipa/.xcarchive/.xcresult/.zip/.tar/.gz`或archives运行目录 |
| 单文件≥100 MiB | 历史0、当前可发布文件0 |

历史存在旧的设计/测试截图和文档，属于已命名检查点，不是活动设计基线。不能将它们导回1029页面；也不需要为了“干净设计文件”重写已保存Git历史。最新规范仍以本轮design/traceability文档为准。

## 3. `.gitignore` 与媒体包

`.gitignore:20` 精确覆盖旧私人bundle路径；`artifacts/`、运行资料、私人fixtures、签名配置、`.p12/.mobileprovision`已有排除。忽略规则只保护未追踪文件，所以本次额外扫描了全部可达历史，不能仅凭规则存在下结论。

新包 `DiaryOneProductUI/Resources/NexleapDemoMedia1029.bundle/`是有意发布的061展示衍生资源，应与旧私人bundle明确区分：

| 内容 | 实际值 |
|---|---|
| Chapter | hiking、cycling、citywalk三类 |
| 源网站 | manifest中记录的来源host均为 `www.pexels.com` |
| 文件总数 | 32：13个MP4、18张JPG、1个JSON清单 |
| 当前总大小 | **121.01 MiB**；已包含新增30秒Recap，因此高于此前约107MB的估计 |
| 最大文件 | cycling/video-01.mp4，19,931,900 bytes（19.01 MiB） |
| Recap | recap.mp4，19,900,151 bytes（18.98 MiB） |
| 其他较大文件 | citywalk/video-01.mp4 15.34 MiB；hiking/video-01.mp4 14.40 MiB |
| 100MiB检查 | 每个文件均小于100MiB，可按本次指定的普通Git单文件检查线继续，不需要把总包误当单个blob |

包内是选定衍生片段、封面和来源清单，没有assets/sources原始整片目录。源地址/哈希/裁剪说明留在manifest，便于追溯；相对`../UI-DEV-060/...`只是源材料记录，不意味着该长片已被打包。

建议本次只stage已经审查的代码、文档、品牌资源和这个新bundle，不使用会将临时产物一并带入的宽泛复制。总包大小虽不是单文件超限，但后续频繁修改视频会增长Git历史；将来是否拆独立资源包/LFS是工作流决定，本次不擅自改仓库策略。

## 4. 凭据扫描

检查当前tracked＋非忽略untracked文本，以及可达历史blob。扫描范围包含常见GitHub token、模型API key、云access key、私钥BEGIN标记、带口令URL、长literal secret赋值、凭据类扩展名。

仅命中3个既有安全测试中的带userinfo URL（当前与历史各出现一次）：

- `DiaryOneTests/InternalCloudConnectionStoreTests.swift:19`
- `DiaryOneTests/JobServiceClientTests.swift:26`
- `DiaryOneTests/ResearchSubmissionTests.swift:28`

均使用 `example.invalid` 测试“拒绝带用户信息URL”的行为，已确认属于负向fixture，不是可用凭据。没有将其值写入本报告；未发现其他高置信token/私钥命中。品牌PNG、测试日志和文件路径不被误报为密钥。

本次没有调用credential get/fill、没有读Keychain条目、没有打印环境中的token，也没有把认证值放入命令参数或仓库。

## 5. 已核实的认证工具路径

常用路径检查未找到`gh`可执行文件（/opt/homebrew、/usr/local、~/.local、~/bin、cache、/private/tmp等已检查范围）。存在：

- Git：`/Applications/GitHub Desktop.app/Contents/Resources/app/git/bin/git`
- Git Credential Manager：`/Applications/GitHub Desktop.app/Contents/Resources/app/git/libexec/git-core/git-credential-manager`
- Desktop helper：`/Applications/GitHub Desktop.app/Contents/Resources/app/git/libexec/git-core/git-credential-desktop`

规划仓库 `APP-ENG-017_github_private_remote_publication_2026-09-01.md` 记录了用户批准自带GCM标准OAuth的历史；APP-ENG-054记录了Desktop与原生Git的后续发布方法。它们说明可用工具路径和既有授权背景，**不证明当前token仍有效或新仓库已创建**。

主任务可走标准Desktop/GCM认证创建并推送私有仓库，无需输出认证值。仓库创建后需回读组织、名称、private、默认分支、commit/tag是否精确相等；不force push，不推无关refs，不改旧仓库。

## 6. 接口/代码审计与修复项

### 已修文档

- `UserStoryMutation`改为显式`upsert/delete`；upsert需非空白text，delete用null text及已有版本；空串不隐式删除。与本机`save/remove`分离一致。
- 增加`x-nativeAdapterMap`以及后端交接13.1：manual_video↔VM.video、ms↔seconds、bytes↔GB、scopeId↔独立namespace、版本映射、来源映射、远端资源下载层、偏好词表迁移等。
- 草案是未来服务合同，不是当前Swift ViewModel可直接Codable导出的承诺。

### 交给主任务核实/修复

| 优先级 | 位置 | 发现与要求 |
|---|---|---|
| 本次UI小修 | `Screens/Nexleap1029SettingsViews.swift` Left Dial Save（审计时47–55行） | 未加`.disabled(!dirty)`；057状态矩阵要求“未修改不可保存”。主任务已收到提醒；本报告不代替修复回读 |
| 接入前门槛 | `Models/MemoryDetailModels.swift` | MemoryReference无scope字段；VM角色video与wire manual_video不同，时间单位不同。应通过适配层，不静默改语义 |
| 接入前门槛 | `Models/LocalMemoryPreferencesStore.swift` | 当前静态catalog拒绝未知ID；生产词表替换前要版本化/保留废弃ID，不能把既有用户记录突然判坏 |
| 接入前门槛 | `ArchiveMemoryDetailRepository.swift` | 旧archive输出尚未填新presentationKind/poster/duration/hasAudio/Hero loop；不会凭空得到新角色。旧结果兼容可降级，但真实1029结果需专门映射 |
| 接入前门槛 | 本地播放器/`ResourceRef` | 当前播放器要求本地文件；真实远端资源须经授权下载/cache适配，不直接塞远端URL后声称已接 |
| 已确认保护 | `DiaryOneInternalApp.swift` | `.task`中的cloudJobs.start受FrontendReviewBuild控制，profile内部云入口也关闭；本次未引入新自动上传路径。真实联调前仍需网络/恢复测试 |

手动拍摄来源映射目前没有把相册导入误判为manual：Archive按`.diaryOneManual`，061只将明确标记的三个演示视频计入manual-demo。演示日期/时刻明确是编写展示值，不是EXIF/GPS事实；本次素材不能成为算法效果证明。

## 7. 推送前最终复核

本记录由只读审计生成，发布者在最终提交后补：候选commit、实际stage清单、最大blob及凭据扫描复查、远端private回读、推送commit/tag相等校验。不得把本报告改成“已推送”而不附这些证据。


## 最终候选复扫补充（2026-10-29，不覆盖前述初审）

主任务正在准备最终commit/push。本次按 `git ls-files --cached --others --exclude-standard` 重新读取当前实际候选，结果保存在 [PUBLICATION_FINAL_CANDIDATE_SCAN_1029.json](PUBLICATION_FINAL_CANDIDATE_SCAN_1029.json)。检查是只读，不读取Keychain/凭据存储、不操作index/远端、不打印凭据值。

- 当前基线仍为 `9d0e000ead4b5193ce4de516c5d757197ea939cf`，候选759个现存普通文件；包含tracked和nonignored untracked，不把忽略的工作资料自动纳入。
- 高置信度凭据模式复扫只有既有3个 `example.invalid` URL负向测试命中；报告只列文件/行/规则和测试分类，没有打印其值。未发现真实密钥模式命中。
- 无RuntimeData/Private/DerivedData/artifacts、签名文件、IPA/xcarchive等候选路径；旧私人 `NexleapDemoMedia.bundle` 当前不存在且候选为0。
- 1029公开来源短片包仍为32文件、126,888,547字节；最大19,931,900字节。没有≥100MiB单文件。未纳入完整原始长片或归档包。
- 新增057规范快照和Final2摘要属于文本交接证据；原 `.xcresult`、构建目录、私人媒体不随这些摘要复制。
- 主任务报告新私有库 `https://github.com/Nexleap-Tech/nexleap-1029` 已API创建并确认private=true，但尚未push；本子任务未发起远端请求，最终commit/上传结果以主任务发布收据为准。

此扫描没有改变初审历史结论。它是某一候选时点的有界模式检查，不能保证识别一切秘密或图像隐私，也不能覆盖之后的新增文件；提交前需核对最终diff与实际发布清单。报告中的inventory hash用于这一候选目录清单，不冒充最终Git tree ID。

## Verified private publication - 2026-10-29

Published to https://github.com/Nexleap-Tech/nexleap-1029 (`private=true`).
Release code commit: `09edfd02befc1a7332546a1fb69005f02a7131d2`.
API readback verified remote main matched the local commit. The remote release
tag `nexleap-1029-build-1029.1` resolves to the same commit; the preserved baseline
tag is `baseline-app121-1023.41`. No force push, mirror or unrelated refs were used.

`PUBLICATION_RECEIPT_1029.json` preserves this first publication receipt. A following
documentation-only commit saves the receipt without moving the release tag or
changing the signed package. This section supersedes earlier publication-pending
notes. Physical iPhone installation remains pending the user's later connection.
