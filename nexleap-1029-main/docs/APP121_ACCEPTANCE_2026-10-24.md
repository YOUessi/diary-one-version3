# APP121 / Nexleap 1.1（1023.41）验收与安装收据

日期：2026-10-24，北京时间。结论：**本批前端修复通过；已在 GD iPhone 原位安装、启动、回读版本及查看真机画面。不是生产上线验收。**

## 版本身份与不可混用的证据

- 修改前基线：`71654ff6e821afd3e70537bb3a0d7807732813bb`，手机版本 1.1 / 1023.40。
- 入口、账号演示、反馈和导航代码提交：`9be10f69ec1693921a61589edcdd31530c1a5f41`。
- 最终 App 源码提交：`60474fa2a2b469f214b915cb1eaed595c6e37e3f`，补零尺寸过渡保护；后续提交只补构建配方、文档和收据。
- 发布标记：`nexleap-1.1-1023.41`；目标仓库仅 `Nexleap-Tech/NEXLEAP-1.1-1023` 的 main。旧 origin 不更新、不强推。
- Bundle ID 不变：`com.nexleap.diaryone.internal`；显示名 Nexleap；Release 构建使用 `DIARY_ONE_INTERNAL NEXLEAP_FRONTEND_REVIEW`。没有开启云任务恢复。
- 工程保护检查通过，`project.pbxproj` SHA256 仍为 `fb49828304491f1d3c1b01500593c731a1df017a4e681ca3f3fb97513e86dcce`。

## 最终验证结果

最终有效结果：本地 `artifacts/APP121/release-1023.41/final-gate-zero-warnings/`。

| 验证项 | 结果 | 证据与边界 |
| --- | --- | --- |
| 实际 App 与 UI runner 构建 | 通过 | 同一 DerivedData；显式安装 Internal，而非只构建 runner |
| 二进制身份 | 前后均一致 | executable、debug.dylib、Info.plist 三份哈希；测试后安装路径变化，但文件内容一致 |
| 数据/会话/布局单元测试 | 10 / 10 | 无失败、跳过、预期失败或运行警告 |
| 原生界面回归 | 27 / 27 | 无失败、跳过、预期失败或运行警告；iPhone 16 Pro / iOS 18.3.1 |
| iPhone Release 构建及签名 | 通过 | 非 Debug UI 测试包；`codesign --verify --deep --strict` 通过 |
| 黑色系统启动背景 | 通过 | 既有启动背景检查脚本通过；启动动画时序仍由 App 实现 |
| 真实 iPhone | 安装与启动通过 | GD iPhone / iPhone 16 Plus / iOS 27.0，回读 1023.41；进程持续运行；实际截屏显示 Life 深色演示内容 |
| Figma 文件 | 已另存并检查结构/关键视觉 | 文件 DoARRcFhRnF4wotYRwSe09；31 页；本批新增区域可编辑；不是 Player 全路径实点验收 |

27 项 UI 测试按范围：导入状态 4、设置 5、B 组图标 1、半屏与键盘 5、演示内容/编辑/播放/分享交接 6、本批登录/首次使用/退出/导航/反馈/补记 6。

具体覆盖：导入中/成功/已在本机/失败/取消/重复、无无解释转圈、黑色开屏不在回前台重现、EN Light/ZH Dark 设置、通知选项本机保存、搜索文案/返回及键盘下无浮起底栏、半屏编辑与未保存草稿、动态大字操作可达、六个 Chapter 和 Aha/收藏、补记重开保存和本机检索、视频/竖版图浏览、系统分享面板交接、Apple/Google 演示入口、邮箱错码及返回、七步说明、退出取消/确认/重进、Chapter 反馈重开保存、五行展开折叠、My story 不自动包含在分享文字中。

**没有把分享面板打开当作第三方成功收件或发布。没有把模拟器截图当作真机全路径通过。** iOS 27 真机本轮只做安装、启动、进程和 Life 画面核对，全部交互仍需使用者试用及后续真机专项。

## 失败与修复历史（保留，不冲掉）

| 历史证据 | 当时结果 | 后续处理 |
| --- | --- | --- |
| history/RC-timeout.xcresult | 16 项中 4 项超时 | 驱动/快照等待异常，根因没有完全证明；保留原报告，受限时长复查 4 / 4 通过 |
| history/SE-initial-layout.xcresult | 小屏 6 项中 3 项失败 | 反馈操作固定区、底栏点击区域及操作手势分别排查 |
| history/SE-old-installed-binary.xcresult | 小屏 6 项中 2 项失败 | runner 更新但实际 Internal 仍旧；不算新代码验收。增加显式构建/安装和三文件指纹保护 |
| history/SE-verified-app.xcresult | 确认新包后 5 / 6 | 仅邮箱测试的全屏滑动从键盘开始，未滚到内容；调整为可见内容区手势，不删断言 |
| history/SE-email-gesture.xcresult | 定点 1 / 1 通过 | 其余 5 项与此复查合看，不声称这是同一轮 6 / 6 |
| final-gate/ | 9 单元 + 27 UI 通过，但有 3 条非法 frame 警告 | 不作为最终零警告结果；补零尺寸边界保护和第 10 个单元测试 |
| final-gate-zero-warnings/ | 10 单元 + 27 UI，运行警告为零 | 本批最终有效自动化验收 |
| checks/device-install.json | 首次安装请求被 CoreDevice 4016 拒绝 | 只读确认配对、有线、解锁/开发模式；旧包仍为 .40。未改安全设置，随后最终包安装成功 |

小屏专项发生在固定反馈操作区修复后、最后的几何保护修复前；最后几何修复包未在 SE 重新跑完整套件。全套最终结果使用用户指定的 iPhone 16 Pro 模拟器。不能把多个阶段的测试加成一个虚构的一次全通过。

## 安装与资料保护

本次执行 install 覆盖同 bundle 的旧版本，没有调用 uninstall、容器清空、数据库重建、相册扫描或云端请求。退出演示只删除 `NexleapDemo041/session.json` 会话标记；APP120 的 `NexleapDemo040` 演示素材、补记、星标及本机资料命名空间不迁移、不清空。

手机回执：`checks/device-before.json` 为 .40；`device-install-final.json` 成功；`device-after.json` 为 .41；`device-launch.json` 与 `device-process-check.json` 成功；`screenshots/iPhone27-installed-entry.png` 为实际 Life 画面。截图可能包含私人素材和系统状态，只留在忽略目录，不进 Git。

本轮没有逐项导出并比对手机全部资料，因此结论是“未执行清空、命名空间保持、演示内容可见”，不是声称手机每个文件都做过完整校验。

## 发布与回滚材料

- 本地签名包：`artifacts/APP121/release-1023.41/Nexleap-1.1-1023.41-iPhone.app.zip`。
- SHA256：`6c61013ae2f54c0faa7af8687742d4b35e471b90c70852b37b465fb5503844c1`。
- 最终 Release 主可执行文件：`489a596650408ee63e991e60354362b710c3821d7582f8f4b7b8c904b447f885`。
- 旧包保留：`artifacts/APP120/release-1023.40/Nexleap-1.1-1023.40-iPhone.app.zip`。本批未安装的早期候选包移入本批 history，不删除旧证据。
- 回滚用旧包原位安装；签名过期时从已保存代码重新签名。不要卸载、清空资料、移动既有 tag 或对 GitHub force push。
- 可提交的脱敏索引：[evidence-index.json](checkpoints/evidence/APP-ENG-121/evidence-index.json)。实际媒体、安装包、截图、xcresult、设备标识/诊断回执不进 Git。

最终门槛脚本增加了测试后指纹比较；本次已手工完成同样的三文件比较，记录于索引。后续新增脚本尾段只做语法和等价命令验证，不重复宣称跑过一个不同脚本版本的整套测试。

## Figma 与交接

[nexleap-1023-1.1](https://www.figma.com/design/DoARRcFhRnF4wotYRwSe09/nexleap-1023-1.1) 从 vPm5LsOkWxCNpeV93Qzyex 完整复制，旧文件不动。新增区 `6012:22491`；1,948 个后代节点、703 文本、244 实例；50 个不同目的地均存在。原始回执、逐项变更、节点备注和截图证据在规划仓库 UI-DEV-041。

仍需明确的原型限制：少量中文浅/深色生命周期路径使用代表性页面，首次介绍之后连接现有英文 Life 示例；系统分享为交接示意；政策 Figma 画面与原生半屏说明的呈现容器不同；没有完成 Figma Player 全路径实点测试。原生的语言/主题不得跟随这些示例跳转改变。详细映射见设计交接，不以节点存在性冒充功能验证。

[后端/算法接口交接](APP121_FRONTEND_IDENTITY_HANDOFF_2026-10-24.md) 已定义 gateway、session/scope、邮箱挑战、取消和迟到响应、退出失败、数据隔离、政策/同意、反馈载荷与失败策略。**当前都不是已部署的真实账号/算法服务。**

未完成生产门槛：真实认证与账号隔离、安全审计、正式政策、真实设备/云/算法、推送、账号删除/导出、30 秒 Daily Recap、已暂缓 Collage/Illustrated/Try another、第三方分享最终到达、完整 VoiceOver/能耗/长时间和全设备验收。这些不因本批 UI 测试通过而自动变绿。
