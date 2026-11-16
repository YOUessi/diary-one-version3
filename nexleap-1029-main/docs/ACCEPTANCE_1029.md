# Nexleap-1029 · 前端验收与发布记录

日期：2026-10-29。版本：1.1 / 1029.1。设计文件：`wAN41az3LOhcp2Jb1peZqv`。源码从 APP121 `9d0e000` 独立演进；原 App 工程与旧版本不受影响。

**状态：前端与选定原生验收通过，最终签名包已封存；手机安装待用户连接。** GitHub 发布回执在发布后补记，真实服务仍未接入。

## 原生验收

| 批次 | 范围 | 实际结果 | 证据 |
|---|---|---|---|
| Final2 | iPhone 16 Pro / iOS 18.3.1；选日失败和乱序恢复、元数据、偏好迁移、资料编辑、身份状态、媒体等 | 79/79 单元通过；参数化后执行92次 | `evidence-1029/core/Unit-summary.json` |
| Final2 UI | 日历空日期与返回、搜索键盘、Captured展开/关闭、Lifestyle来源返回、Chapter中英文编辑播放、圆盘、兴趣选择、存储方案 | 9/9 通过 | `evidence-1029/core/UI-summary.json` |
| Incremental media | 对最终poster/透明水印修复重编译；读取真实视频帧、原图透明度、媒体角色、循环协调、隔离与Recap | 6/6 通过，含2项新测试；与上批重复的4项不重复计数 | `evidence-1029/incremental/Media-summary.json` |
| Incremental UI | 两条Chapter、Captured、七页使用说明和退出重登、中文邮箱错误/返回、五类本机导入状态 | 6/6 通过，其中3条已在Final2覆盖 | `evidence-1029/incremental/UI-summary.json` |
| 最终小屏 | iPhone SE 3 / iOS 18.3.1；Chapter中英文、真实搜索提交/返回、圆盘，并复查主题还原 | 4/4 UI通过 | `evidence-1029/small-screen/UI-summary.json` |
| VisualFinal | 最终搜索模型回归；明暗Hero遮罩、原位播放和返回、搜索规范标签 | 13/13搜索单元，3/3针对性UI通过 | `evidence-1029/visual-final/` |

Final2、增量和最终搜索回归合计覆盖94个不同的选定单元测试、12条不同UI流程（79＋2个新增媒体测试＋13个搜索测试）；这是本批选择范围，不等于所有历史测试或全部生产场景。真机、性能、真实权限环境、真实服务均需继续验收。Core测试时显式安装实际Internal包，并核对可执行文件、debug动态库和Info.plist，不以Runner构建成功推断被测App已更新。

构建中的 AppIntents metadata skipped 警告来自工程未依赖AppIntents；不得写成“所有编译警告为零”。通过结果的运行时警告列表为空。

## 本轮发现并修正

- Splash尚未结束时测试提前点击：改为等待实际遮罩消失，再断言目标页面。不是靠固定坐标跳过点击失败。
- 两个设置半窗的容器标识覆盖了子按钮标识：增加明确的可访问性分组，Save/Close/模式项独立可定位。
- 骑行素材自动生成缩略图时出现绿色：使用对应批准的明确poster，仍播放原始MP4；原生解码检查0/2/9秒有有效画面。
- Figma白色字标含黑色mat：按原字形亮度生成真实透明遮罩，观看及照片导出共用，未重画标志。
- 英文日历1天的单复数错误已修正，中文保持本地化。
- 小屏搜索首次选用旧素材词`streets`，当前素材只有`street`，按既有字面检索无结果正确；测试改为当前标题的`city`并要求真实结果，未放宽检索规则。该首轮未封口结果包不作为最终通过证据。
- Chapter保留系统状态栏颜色，通过安全区局部浅/深遮罩提供Hero对比；无效的toolbarColorScheme与UIKit trait桥已撤销。最终截图确认Hero对比、正文及返回Life/Account主题正常。尚未为所有滚动素材建立通用状态栏对比保证，此项继续纳入真机视觉检查。
- 搜索双语别名仅用于检索，演示结果显示当前语言的规范标签；真实用户与服务标签不被翻译。英文/中文参数测试和真实搜索结果截图已通过。

通过批次的完整原始结果已另存本机忽略目录 `artifacts/qa-1029/`；12张精选截图、摘要、包身份及源码清单在 `docs/evidence-1029/`。此前失败、诊断与放弃方案的日志另保存在本机 `artifacts/qa-1029/diagnostics/`（原始来源为 `/private/tmp/Nexleap1029Acceptance-*`）。它们是过程证据，不是已通过记录。根布局、零半径模糊等试验没有被证明是统一根因；相关结论已更正。

## 接口与职责

[后端算法交接](BACKEND_ALGORITHM_HANDOFF_1029.md)包含状态、权限、来源、版本、失败恢复及接入顺序；[接口草案](API_CONTRACT_1029.json)保留可空元数据、无UI数量限制、服务排序、角色与来源分离、设备确认回执及账户隔离。

有限契约校验通过：49个定义、107处引用、10个正例/场景、6个负例。当前没有完整Draft2020元模式依赖，报告明确为LIMITED。此检查不调用真实接口，不证明后端已实现。

## 发布与手机

- 新私有仓库 `https://github.com/Nexleap-Tech/nexleap-1029` 已创建并回读private=true。最终push和commit/tag验证待补。
- 本机最终1.1 / 1029.1签名包已冻结并通过strict codesign核验，位于 `artifacts/releases/nexleap-1029-1029.1/Nexleap.app`；版本、可执行文件校验值与245个生产输入的指纹见 `evidence-1029/PHONE_PACKAGE_1029.json`。安装包和签名配置不上传GitHub。
- 用户表示稍后连接iPhone，当前没有本次安装回执。届时原位升级，不卸载，不清空旧资料。
- [手机测试指引](PHONE_TEST_GUIDE_1029.md)给出Demo入口和首次小规模检查步骤。

## 仍然分开的验收门槛

后端与算法尚未接入；演示素材、演示账号、设备预览、生活方式示例数字、预制Recap均不代表真实处理结果。真实上传、购买、OTA、账号隔离、硬件捕获、电量存储和算法输出须按交接文档逐项接入并取得真实回执。安装成功也不会自动解除这些门槛。

## 回滚

保留基线`9d0e000`及命名标签、当前版本标签和构建包；通过兼容签名原位更新或有记录的代码回退，禁止卸载清库。兴趣偏好v2写入前保留`memory-preferences.pre-1029-v1.json`；回退旧程序前先保全当前v2数据再恢复v1备份，不能直接让旧版覆盖新格式。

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


## Verified phone installation - 2026-10-29

GD iPhone (iPhone 16 Plus, iOS 27.0) was updated in place over USB from 1.1 / 1023.41 to **1.1 / 1029.1**. Installation, version readback and launch succeeded; a subsequent process query confirmed the same launched process remained running. The sealed package passed signature and hash checks. The release tag and production code have not changed.

No uninstall or data-reset command was used; Bundle ID is unchanged. The old Demo-off preference was retained. When the user reported missing samples, a targeted read of the app preference confirmed `NexleapDemo040.enabled=false`. The installed package contains Hiking, Cycling and Citywalk media. The user was directed to Device > Explore demo content, then Life; completion of that toggle has not yet been verified. Private media was not read or uploaded. Full archive/note integrity remains a user-interface acceptance item rather than an inference from successful installation.

This supersedes earlier waiting-for-connection/installation status without rewriting the historical records. Successful installation/launch does not imply exhaustive physical-device UI acceptance or backend integration. See the [phone installation receipt](evidence-1029/PHONE_INSTALL_RECEIPT_1029.json).
