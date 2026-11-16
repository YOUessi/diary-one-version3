# Nexleap 1.1 前端登录与导航交接

本批 APP121 / UI-DEV-041，目标构建 1.1（1023.41）。用户已批准补齐前端演示登录、首次使用、退出，并要求预留后端接口。**这是可交互的本机演示，不是真实账号服务。** 不发送邮件或验证码，不向 Apple、Google、算法或云端上传内容。

## 版本身份与范围

- 修改前代码：`71654ff6e821afd3e70537bb3a0d7807732813bb`；手机原位安装基线：1.1 / 1023.40。
- 修改前 Figma：`vPm5LsOkWxCNpeV93Qzyex`，Nexleap-1.1-1023，保持原文件不变。
- 本批完整副本：[nexleap-1023-1.1](https://www.figma.com/design/DoARRcFhRnF4wotYRwSe09/nexleap-1023-1.1)，新增区域 `6012:22491`。
- 不改算法、云服务、硬件 SDK、已批准首页编排、B 组图标形状或素材授权范围。底栏只补齐原有按钮矩形点击区域。
- 素材仍为 APP120 已授权文件夹 1 与生成示例；不读取手机相册新增内容，不提交私人媒体到 GitHub。

## 本批变更

| 位置 | 修复或补齐 | 数据影响 |
| --- | --- | --- |
| 启动后入口 | Apple / Google / 邮箱演示登录、恢复中、错误、取消、重发倒计时、首次介绍 | 只保存本机演示会话标记，不保存邮箱、口令或第三方凭证 |
| 首次使用及 Help | 七步设备说明可前进、后退、关闭、重复打开 | 不触发配对、系统权限或上传 |
| Account 末尾 | 退出演示的确认、取消、失败保留会话 | 只删除会话标记，不删除资料 |
| Life / Memory 搜索 | 从哪个入口打开就返回哪个入口 | 不改搜索索引及本地搜索策略 |
| Help 反馈 | 未保存内容返回时提醒 | 临时草稿，用户主动系统分享；无自动提交 |
| Device name | 下滑关闭有未保存更改时也提醒 | 保存规则不变 |
| Chapter AI 文段旁 | 小叹号反馈：三种原因、选填说明、本机保存、失败重试、重开读取 | 按不可变记忆引用保存；不改变 AI 文段、不重跑算法 |
| Chapter 反馈弹窗 | 标题/关闭和保存区固定，中间表单滚动；输入时扩展 | 小屏键盘下操作可达；保存完成后回到初始高度 |
| My story | 超过实际五行才折叠，可展开收起 | 全文仍完整保存、参与本机搜索 |
| 媒体与首页卡片过渡 | 容器临时为零时，扣减边距不得产生负宽高；原有效尺寸及 3:4 比例不变 | 消除导航/播放器过渡的非法 frame 警告，不改素材或设计布局 |
| 分享预览 | 展示将分享的 AI 文字；不自动包含 My story | 修正 APP120 的自动带入补记行为，隐私边界以本批为准 |
| Figma | 补齐帮助/隐私/语言/许可/退出入口、七步说明、登录及错误状态 | 原文件保留；不将画面截图当可编辑 UI 导入 |

## 已实现的接口边界

入口为 `Models/NexleapIdentity.swift` 的 `NexleapIdentityGateway`。界面只能接收以下描述，不接触 access token、refresh token、密码或 provider 原始凭证。

| 方法 | 输入 | 输出与责任 |
| --- | --- | --- |
| restore | 无 | 当前有效 `NexleapIdentitySession?`；无会话返回 nil；不能假装成功 |
| signIn | apple / google | 适配器完成 provider 授权及后端兑换后返回会话；取消可恢复入口 |
| requestCode | 用户输入邮箱 | challenge id、脱敏邮箱、resendAfter、expiresAt；演示附 demonstrationCode |
| verify | 六位 code + challenge | 后端校验挑战与有效期后返回会话；错误保留当前界面 |
| signOut | 当前会话 | 成功后才切回入口；失败不伪装已退出 |
| cancelAuthentication | 无 | 取消正在进行的授权，禁止迟到回调重新提交凭证 |

会话字段：`id`（不透明会话 ID）、`scopeID`（服务端授权账号范围）、`mode`（demonstration/authenticated）、`provider`。`scopeID` 不能来自客户端任意指定的邮箱或昵称。Controller 校验 mode、非空 id/scope，并以请求代次拒绝迟到回调。

错误映射：invalidEmail、invalidCode、expiredCode、rateLimited、offline、cancelled、expiredSession、persistence、unavailable。中英文提示已有实现。不要把网络失败显示成“密码错误”；日志不得记录 code、token 或完整邮箱。

当前 demo：固定码 `123456`，30 秒后可重发、300 秒过期，挑战替换后旧挑战失效。**这些只是演示参数，不是生产安全策略**；生产时必须由服务端返回限流、有效期与服务端时间依据，客户端倒计时不决定授权。

## 后端实现任务与验收契约

以下是待后端实现的语义契约，不代表已部署接口；HTTP 路径可由后端命名，界面无需依赖路径。

1. **Provider 登录**：客户端授权、nonce/state/PKCE（按 provider 支持的授权流）由适配器管理；服务端验证签发方、受众、有效期与重放，映射稳定账号。Apple/Google 账号合并、绑定或解绑不得静默实施，需要独立产品规则。
2. **邮箱挑战**：申请返回 challengeID / maskedEmail / expiresAt / resendAt；验证同时绑定 challenge 与尝试次数。服务端限流、去重和过期拒绝，错误不要泄露某邮箱是否注册。
3. **会话恢复**：服务端核验/刷新；凭证进入 Keychain，不进 UserDefaults、JSON、普通日志或 SwiftUI model。恢复失败禁止先展示上一账号内容。
4. **退出**：取消当前请求、后台任务、订阅/推送账号绑定并按服务端策略撤销会话。只有真正完成当前适配器退出才报告成功。离线退出的服务端撤销策略需后端明确；目前界面遇失败保留会话并允许重试。
5. **会话过期**：适配器先使持久凭证失效，再调用 `sessionDidExpire()`；立即撤下受保护页面、取消进行中授权，不因迟到响应重新登录。
6. **账号隔离是启用真实账号的阻断门槛**：不能只替换 gateway 就上线。需要按 scopeID 重建 diary/detail/search/profile/preferences/stars/notes/feedback/media/cache 仓储和后台任务；关闭旧页面、清理内存缓存、验证任何旧响应不能落入新账号。本批 `.id(session.id)` 仅用于清空导航，不等于数据隔离。
7. **旧本机资料归属**：当前演示只有 `local-owner-demo`。真实登录前，本机已有素材是否绑定、迁移、同步，必须显式设计并经用户确认；不可自动认领或上传。退出保留本机内容与账号删除是两件事。
8. **法律与支持页面**：本批 Terms / Privacy / Licenses 为明确的内部说明，不记同意。启用真实登录前需提供有效版本号、政策 URL、同意记录规则、第三方依赖许可和真实客服目的地。

必须补齐的后端联调测试：有效/过期/撤销会话，错码/过期码/旧挑战/频繁重发，断网及恢复，双击幂等，取消后迟到回调，写入失败，退出失败，账号 A→B 数据隔离，刷新期间退出，卸载/恢复/Keychain 状态。任何一项未通过，保持演示标记，不得宣称真实登录完成。

## 前端状态与返回规则

`restoring → signedOut → emailCode → setup → ready`；Apple/Google 演示直接从 signedOut 进入 setup。已完成介绍的本机再次进入 ready；介绍仍可在 Help 重看。验证码页返回入口不保存挑战；错误保留输入，取消使在途响应失效。退出确认取消回 Account，确认成功回入口，不保留可访问旧界面的返回栈。

前端 `Nexleap041.introductionComplete` 当前是本机级设置；生产是否改为账号级或说明版本级，需在账户适配接入时统一。它不表示用户同意条款或硬件配对成功。

## 反馈与算法交接

`ChapterFeedbackStore.load(for:) / save(_:)` 当前只有本机文件实现。载荷为 `MemoryReference(day/result/revision/chapter)`、`reason`、`note`、`savedAt`。三种 reason 为 inaccurateStory、wrongTimeOrPlace、other。旧文件损坏时失败关闭，禁止覆盖；写入原子化、文件保护并排除备份。

本批没有服务器反馈状态，不可显示“已发送给算法”。将来增加明确提交授权、请求 ID/幂等、提交中/成功/失败/重试后，才能调用远端接口。不要自动附带素材、地理信息、My story 或所有历史记忆。反馈不是当天重新生成入口；一天只总结生成一次的规则不变。

Help feedback 与 Chapter feedback 不同：前者为未保存临时草稿，可主动调用系统分享；后者在本机保存原因与说明。不要混用接口或把系统分享面板打开当作客服收到。

算法与后端仍解耦：分类、权重、排序、聚类策略由算法另行确认；前端继续消费稳定结果引用。Hero 2 秒静音循环，Live 2～5 秒静音循环，入选手动视频保留整段并点击有声播放；素材数不含 Hero。本批不执行这些算法。

## 文件与回滚

- 会话：Application Support 中 `NexleapDemo041/session.json`；退出只删除此文件。
- 演示内容、补记、星标和 ChapterFeedback：原 `NexleapDemo040` 命名空间，保留 APP120 资料，不移动旧文件。
- 真实本机导入仍为 `DiaryOneInternal`；任何演示登录不改变其归属或上传权限。
- 测试使用 UUID 命名空间，不清空实际资料。私人 bundle、截屏、xcresult、安装包留在 gitignored `artifacts/`。
- 回滚到 71654ff 或 APP120 原签名包，原位安装，不卸载、不清空资料、不强推或移动已有 tag；若开发签名已过期，按保存代码和团队重新签名。旧版不读取新会话/反馈文件，不需删除它们。
- 原 Figma 文件是修改前快照，新文件保存增补稿；具体 nodeId、操作回执及已知原型限制见 UI-DEV-041。

## 测试流程防误判

本工程 UI runner 在 `DiaryOne` scheme，但实际被测 bundle 为 `com.nexleap.diaryone.internal`。**只构建 runner 不会更新 Internal App**，`test-without-building` 可能启动模拟器里的旧包。本批增加 `Scripts/test_frontend_review_041.sh`：构建 Internal 与 runner → 显式安装 Internal → 比对构建/已安装二进制 SHA256 → 执行测试并保留成功/失败证据。不得用旧包通过证明新代码通过。

初次小屏检查暴露反馈保存区/键盘可达性问题；修复固定顶部关闭和底部保存区域，并加底栏完整点击区域。一次中间复查仍使用旧 Internal 包，不计作修复验收；保留该失败记录。最终测试结果和安装状态单独记录在 `APP121_ACCEPTANCE_2026-10-24.md`，不以此交接文档替代结果证据。

第一轮完整回归 9 个单元测试、27 个界面测试均通过，但报告仍有 3 条无效 frame 尺寸警告，因此不是最终零警告验收。随后为首页双列和素材浏览的边距计算增加非负/有限尺寸保护及第 10 个单元测试；最终脚本还必须检查 runtimeWarnings 为空，不能仅凭 passedTests 宣告交付。此前候选包和报告保留为历史，不覆盖。

## 仍未完成的生产条件

真实账号/安全及数据隔离、政策正式文本、真实设备与云算法、推送、账号数据删除/导出、30 秒 Daily Recap、已搁置的 Collage/Illustrated/Try another、第三方接收发布及完整 VoiceOver/能耗/长时间测试均需独立验收。Figma 的静态节点、目的地存在及截图合格，不等于所有 Player 点击已通过。
