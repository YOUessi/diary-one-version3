2026-11-12 最新补齐[任务查询归属与历史 Mock 隔离](V4_JOB_VISIBILITY_20261112.md)：账户会话只读自己的任务，实验凭证只读无归属任务；升级前已经持久化的账户 Mock 按失败返回且不再下发结果。新增 7 个测试情形，完整后端回归 412 项通过。算法生成逻辑与正式前端未改；最新源码包为 `交付包_20261112_R1/DiaryOne_NativeIntegration_Source_20261112_R1.zip`。未部署云端，未完成 Mac 编译、真机或真实模型质量验收。

最新追加见 V4_RECEIPT_RECAP_RELIABILITY_20261109.md。当前 BFF 为 16 个接口，后端全量回归 244 项通过；新增删除回执查询与数据库表尚未部署。下文较早批次测试数量保留为历史。

# 后端全部接口、worker 与算法入口接入清单

2026-11-10 最新补齐 [V08 发布前的一致性校验](V4_BACKEND_PUBLICATION_ALIGNMENT_20261110.md)，沿用现有 apply_admission 与检查点恢复路径，不新增接口、worker 或页面操作。完整后端回归 287 项通过，正式前端未改，未部署云端。

2026-11-10 最新算法补齐 [高光父章节映射及交付状态](V4_HIGHLIGHT_PARENT_ALIGNMENT_20261110.md)，没有新增接口、worker 或页面操作。受影响算法回归 614 项通过，正式前端未改，未部署云端。

最新算法补齐见 [封面角色对齐](V4_CHAPTER_COVER_ROLES_20261109.md)，没有新增接口、worker 或页面操作。受影响算法回归 603 项通过，正式前端未改，未部署云端。

最新算法修复见 [已选画面风貌分组](V4_THEME_FRAME_EVIDENCE_20261109.md)。收紧组织阶段的证据范围，没有新增接口、worker 或前端操作。受影响算法回归 596 项通过，正式前端未改，尚未部署云端。

最新新增 worker/result_checkpoint.py，worker 模块现为四个，消费进程入口仍只有 worker/main.py。检查点通过任务对象目录保存，绑定原清单摘要，恢复后重新执行发布校验；不新增手机接口或页面。当前完整状态见 V4_WORKER_RESULT_CHECKPOINT_20261109.md，下文三个模块为该历史批次记录。

同日最新容量对齐见 V4_EXPANDED_UPLOAD_20261109.md。单任务边界、容量兼容检查与最终测试结果已更新；本文件较早批次的测试数量作为历史保留。

当前完整回归为后端 229 项通过。接口登记测试本次再次执行，一项通过。最新接入与剩余边界见 V4_PENDING_UPLOAD_AND_RECAP_20261109.md；云端健康检查未取得响应，不能确认部署版本。下文 202 项为接口及 worker 批次的历史记录。Apple／Google 原生授权代码及配置工具已加入，平台仍未配置、未真机验证。

本次按 diary-one-version3--4 的实际代码核对，生产 BFF 有 16 个业务及诊断接口，worker 有 3 个执行模块，算法 HTTP 服务有 7 条内部路径。接口计数不含框架自动生成的文档与 OPTIONS。清单位于后端 docs/native-backend-capabilities.json，配套 tests/test_native_capability_coverage.py 从实际注册接口、worker 文件与算法路径检查遗漏。以后增加接口或 worker，未补充接入决定时测试会失败。

清单完整表示每项都有明确去向，不表示每项已经在手机上开放。原始 nexleap-1029-main 和正式 UI 仍不修改。所有原生新增代码尚待 Mac 编译及真机验收。

同日最新补充见 V4_SHARE_ARTIFACTS_20261109.md。拼图与插画已从请求适配补到 V4NativeUser.shares 的素材准备、生成和持久保存服务，正式页面仍缺少生成入口，未实际调用供应商。

## 生产 BFF 的 16 个接口

| 接口 | 原生接入位置 | 使用状态 |
| --- | --- | --- |
| GET /health | V4BackendServices.health | 已接到新任务前的 V08 兼容检查，读取算法及 worker 诊断 |
| GET /ready | V4BackendServices.readiness | 已接到新任务前的依赖检查；503 响应保留具体检查项 |
| POST /v1/auth/otp/request | V4IdentityGateway.requestCode | 复用现有邮箱登录页 |
| POST /v1/auth/otp/verify | V4IdentityGateway.verify | 复用现有验证码页，保存真实会话 |
| POST /v1/auth/oauth | V4IdentityGateway.signIn、V4PlatformSignIn | 原生授权代码已补；用户确认 Apple／Google 平台尚未配置，编译和真实授权验收未完成 |
| GET /v1/auth/session | V4IdentityGateway.restore、commit | 恢复和登录后确认服务端账号作用域 |
| POST /v1/auth/logout | V4IdentityGateway.signOut | 已由 AccountHomeView 的既有按钮，经 NexleapLogoutSheet、identity.signOut 调用；页面仍保留原稿“演示登录”文案，未做真机验证 |
| DELETE /v1/account | V4BackendServices.deleteAccountOnServer | 已补明确确认、云端删除、本机账号数据清理、凭据条件移除与已确认清理的中断恢复；按用户要求不增加页面入口，尚未编译或真机验证 |
| POST /v1/account/deletion-status | V4AccountDeletionService.recoverUnconfirmedDeletion | 使用独立随机凭证查询已提交的删除回执；登录失效不作为成功依据；不新增页面入口 |
| POST /v1/day-revisions | V4BFFClient.submit | 排队输入、原生特征、证据图上传及持久化任务 |
| GET /v1/jobs/{job_id} | V4NativeRuntime.startRunner | 任务查询、失败终止、已发布结果接收与原页面数据映射 |
| POST /v1/share/daily-recap/render | V4DailyRecapService | 使用原回顾卡片和播放器，独立于 Chapter 发布 |
| POST /v1/share/collage/render | V4ShareArtifactService.collage → V4BackendServices.collage | 已补素材准备、来源核对、并发合并和图片保存；冻结页面没有拼图生成入口 |
| POST /v1/share/illustrated/render | V4ShareArtifactService.illustration → V4BackendServices.illustration | 已补明确风格和标题、代表帧准备及结果缓存；冻结页面没有插画生成入口，也未实际调用付费供应商 |
| POST /v1/evidence/semantic-analyze | V4BackendServices.analyze | 新增可选远程诊断适配；不替换主链路的手机端固定模型向量 |
| POST /v1/evidence/semantic-route | V4BackendServices.auditRoute | 新增诊断回执适配；服务端目前只回显审计信息，不决定实际抽帧 |

拼图适配不静默截断第五张图片。插画只接受明确风格和有效 JPEG。语义分析检查返回项数、512 维有限向量、非零值及分类置信度；服务端模型身份与本机固定空间没有等价证明，因此远程结果不会自动写进 Chapter 证据包。这些适配不会自行上传素材、触发付费生成或创建额外页面。

## worker 的全部执行部分

worker/main.py 是唯一的生产消费进程入口。它处理 Redis 通知、数据库持久任务扫描、崩溃恢复及并发限制。本次增加循环心跳，每五秒续期一次，Redis 租期为三十秒。正在处理任务时仍续期。Redis 不可用时记录诊断问题，原有数据库扫描继续工作，不因心跳失败主动停掉处理。

worker/processor.py 对任务加数据库锁，读取当前任务的证据对象，调用算法并执行真实发布校验，随后写入成功或失败状态。worker/x02_proxy.py 先检查算法模型就绪，再原样转发清单、全部证据帧、可选客户端资料和 MobileCLIP 特征。手机通过上传和任务查询使用这三个模块，不持有 Redis、数据库、对象存储或算法服务的内部凭据，也不直接启动 worker。

新增离线联调实际执行 processor、发布校验和任务查询序列化。合法 V08 结果获得放行，损坏主题引用的结果进入失败状态。数据库、对象存储和模型传输使用替身，证据图片为合成素材，因此不能将这个结果写成真实云端全链路验收。

## 算法内部的 7 条路径

算法 /health 由 worker 与 BFF 使用。/x02/v0.4.1/preview 是当前主调用入口，须启用 product_v1 编辑器，健康响应须声明 V08。/x02/v0.4.1/run-sidecar 用于研究评审。/x02/v0.3/preview、/x02/v0.3/run-sidecar、/x01/v0.1/preview、/x01/v0.1/run-sidecar 保留给历史研究与评审工具。它们全部已经登记，但不应直接暴露到正式手机前端，也不应把旧接口结果冒充 V08 Chapter。

范例编目、地标与场景参考检索、视觉事实、地区及自然活动分章、主题分组和发布约束，仍从 worker 主链路进入。当前范例目录与编目核对一致。参考库覆盖范围、真实识别精度和个人长期记忆能力仍按原验收边界处理，接入清单不改变这些能力的成熟度。

Dev Lite 是本地替代运行方式，不是另一个需要手机直连的生产 worker。它目前没有生产端的 session、logout、account 删除及 ready 路由，因此不能拿 Dev Lite 的登录结果证明当前正式原生登录已经联通。

## 本次接口与就绪检查修复

语义分析原先按字符串排列 probe 字段，十二张输入可能把第十张放到第二张前。本次改为连续编号和数字顺序，拒绝重复字段、非文件、缺号及额外字段。单次最多十六张 JPEG，单张不超过 8 MiB，总计不超过 32 MiB。先检查图像，再在线程中初始化模型和推理，同进程推理串行执行。没有模型明确返回 501，推理失败不回传服务器路径或内部错误细节。诊断路由同时限制向量、分类及输入条数。

/health 增加 worker 存活、算法策略和 schema 信息。/ready 新增 worker 租期检查，worker 停止后最长三十秒内转为未就绪。Redis 不可达时无法确认租期，会保守报告 worker 未就绪，即使数据库恢复扫描可能仍在执行。这个信号只表示当前环境有可见的活跃消费循环，不证明每个任务或全部模型调用一定成功，也不提供多 worker 的拓扑和总容量统计。

原生新任务在提取或提交前检查四项依赖及 V08，成功状态短暂缓存十五秒。未就绪时保留输入，延后提交；已提交任务仍继续查询。版本不匹配时明确停止提交，不先消耗生成额度再把旧版结果丢弃。

## 验证与部署要求

后端完整回归 **202 项通过**，报告 backend-regression-20261109-capabilities.xml。新增原生类型、参数和兼容性测试尚未编译运行。算法核心没有在本轮修改，之前的算法回归记录不作为本轮重测结果。

本次 BFF 与 worker 必须成套部署，使用相同 Redis 地址和 queue_key；单独部署新版 BFF、继续运行没有心跳的旧 worker，会明确得到未就绪。原生包新增 V08 健康校验，因此还必须部署能返回对应策略字段的算法及 BFF。保留 ALLOW_MOCK_PREVIEW=false、ALLOW_LAB_AUTH=false，模型密钥只放服务端。部署后检查 /health 的 worker.available、x02.modelReady、x02.editorPolicy 和 /ready 的全部检查项，再用真实账号及素材联调。

本轮没有执行云端部署、Git 推送、签名打包或 TestFlight 发布。Apple／Google 配置、硬件同步、大批量跨任务汇总、缺少页面入口的功能，以及 Mac 编译和真机验收仍需完成，不能把完整接口登记等同于商用交付完成。
