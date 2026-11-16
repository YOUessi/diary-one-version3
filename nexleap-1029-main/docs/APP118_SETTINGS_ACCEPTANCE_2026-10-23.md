# APP118 设置页与搜索入口验收 — 2026-10-23

本记录只覆盖本批原生 Account 内页、通知本机偏好和 Memory 搜索入口。它不证明后端推送、云账户、正式隐私条款、完整数据导出、硬件连接或算法已接入。没有操作实体 iPhone，也没有提交或推送仓库。

## 实现范围

- Privacy & Data、Notifications、Language、Help 采用与 Device Settings 相同的 grouped surface、暖白/深色 token、行间距与系统导航栏。Privacy/Help 的说明页可进入；未接通的服务明确说明实际边界，不假报成功。
- Privacy 首项为 `My memories & captures` / `我的记忆与素材`，中文说明统一“生成新的记忆”。
- Notifications 的 Memories Ready、Important Device Alerts 可操作并原子保存本机选择，默认关闭。保存失败保留原选择；损坏、未知 schema、过大、符号链接记录不得静默覆盖。无系统通知权限申请、远程注册、定时通知或网络请求。
- Language 的英文/中文切换仍使用原本机显示偏好；不翻译用户原文。
- Help 可搜索、展示无结果并清除搜索恢复；反馈只在用户主动发起系统分享后交给选择的目标，不自动发送素材或补记。
- Memory 首页和搜索内页统一使用标准 `magnifyingglass`，提示为 `Find your memories`。旧 SVG 的手柄从 `(12.4697,14.4697)` 到 `(17.4194,9.51992)` 向右上倾斜，形状错误；现有 Swift callsite 已改为系统符号。旧素材保留供历史追溯，不用它绘制搜索入口。
- 原生 Device Settings 原本没有右上角装饰齿轮，不额外删除 Device 首页的有效设置入口。

## 测试环境与版本约束

- iPhone 16 Pro 模拟器：`5533BC47-F129-4D4B-9187-8301DF2AEC4D`，iOS 18.3.1。
- UI 测试 runner 位于 `DiaryOne` scheme；测试对象为通过 Bundle ID 启动的 `com.nexleap.diaryone.internal`。
- 必须将当前 `DiaryOneInternal.app` 与 UI runner 放在同一个 DerivedData 后显式安装，比较构建与安装目录中的 executable 和 Debug dylib SHA256。`DiaryOne` scheme 编译成功不等于 Internal 已更新；XCTest 还可能从 runner 的 built-products 目录再次覆盖预安装 App。操作步骤已写入根 README。
- UI 测试包含 Privacy 当前批准短句的英文/中文硬断言，用于发现旧 Internal 包；基线截图明确设定系统语言和标准动态字号，避免继承其他测试的显示配置。

## 保留的失败与修正记录

1. 初次通知 UI 测试定位到 SwiftUI 暴露的整行 `Switch`，点击行中心而非右侧实际 UISwitch，状态未改变。证据中整行 bounds 为 `{{20,211.3},{362,110.3}}`，实际控件为 `{{313,251},{51,31}}`。后续通过该行内实际原生控件进行点击，并仍严格断言值变为 1、返回重进后保存、另一开关不变、没有权限弹窗。**这不证明整行任意位置可点击，也没有把整行可点击写成产品合同。**
2. 初次失败后 Xcode 长时间采集诊断；仅中止本任务的测试进程，保留部分结果。后续关闭额外测试诊断采集，不影响截图附件或失败断言。
3. 一个 5/5 通过的 UI 批次，经截图复核发现 Privacy 仍是旧长句。核对显示 Internal 构建时间 13:37，Privacy 源码变更 13:42；UI runner 更新没有重装 Internal。该批次降级为**旧二进制行为证据，不是本批最终验收**。追加新文案硬断言及明确安装/双哈希流程后重新测试。
4. 13:57:54 显式预装最终 Internal 后，仍从另一个 SettingsDerived 运行 UI runner。测试前哈希相符，但测试启动后 XCTest 从 runner 的 built-products 目录找到旧 Internal 并重新安装；13:59:06 以 **3/5、2 项新文案断言失败**结束，正确抓到旧版本。安装容器从 `700F7008…` 变为 `B70E2A03…`，主 stub 哈希不变，实际代码 dylib 从 `520a3714…` 变为 `80d02660…`。这证明**只比主可执行文件或只预装均不足**。修复是将新 UI runner 编译到最终 Internal 相同的 LaunchDerived；未改产品源码、未弱化断言。

旧证据保留：

- `/private/tmp/Nexleap038Settings-UI.xcresult`：第一次部分结果，采集被中止，不能当作完整结果 bundle。
- `/private/tmp/Nexleap038Settings-UI-final.xcresult`：4/5，通过项仍须受旧包边界限制。
- `/private/tmp/Nexleap038Settings-Screens-final/36986DFF-851E-4A5B-9549-7964E77235D5.txt`：开关 AX bounds 证据。
- `/private/tmp/Nexleap038Settings-UI-verified.xcresult`：5/5，但 Privacy 截图仍为旧文案，已排除为最终验收。
- `/private/tmp/Nexleap038Settings-Screens-verified/58F6F983-D540-48E2-BECB-C4B1587A7133.png`：上述旧包可视证据。
- `/private/tmp/Nexleap038Settings-UI-current-source.xcresult` 及 `/private/tmp/Nexleap038Settings-ui-current-source.log`：预安装后仍被另一构建目录旧包覆盖的失败证据；不是最终通过记录。

## 单元测试

`APP118NotificationPreferencesTests` 实际为 **6 个测试方法、7 个参数用例**；2026-10-23 13:37:23 通过，无失败。覆盖默认不落盘、两个字段独立保存、多实例保存不覆盖另一字段、写入失败回退、损坏/未来版本保留、无路径保存失败、超大文件/符号链接拒绝。此后通知持久化 store 和测试源未再修改；后续界面短句、观察更新和测试定位修正不改变该单元测试范围。

- 日志：`/private/tmp/Nexleap038Settings-unit.log`
- 结果：`/private/tmp/Nexleap038Settings-Units.xcresult`

## 当前源码最终 UI 收据

### 安装身份（测试前已核对）

- 显式原位安装：2026-10-23 **14:00:34 +0800**；没有卸载、清空容器。
- 构建包：`/private/tmp/Nexleap038LaunchDerived/Build/Products/Debug-iphonesimulator/DiaryOneInternal.app`
- 构建条件：`DEBUG DIARY_ONE_INTERNAL NEXLEAP_FRONTEND_REVIEW`，Nexleap 1.1 / build 1023。
- 测试前安装包：`/Users/gordonhsing/Library/Developer/CoreSimulator/Devices/5533BC47-F129-4D4B-9187-8301DF2AEC4D/data/Containers/Bundle/Application/DBC4CE8B-F985-4720-8572-F940E383D13C/DiaryOneInternal.app`
- 当前 UI 测试编译产物：`/private/tmp/Nexleap038LaunchDerived`，与最终 Internal **同目录**；重新编译 UI runner 成功后 Internal dylib 哈希未变化。

| 文件 | 构建包及安装包 SHA256（相同） |
|---|---|
| `DiaryOneInternal` | `845ccb5b2819797b1a6f2873f41c8bd93511e7fa03408e0e0ab060412b1108e8` |
| `DiaryOneInternal.debug.dylib` | `520a371472caa9f2da86e2953d8485955b466e4b01aba7668f746850103982ed` |
| `Info.plist` | `2b412ce27df2547b69d9793f208da8c84f9c24de8da1f013570cb21726c61025` |

### 最终结果

- 执行时间：2026-10-23 **14:00:51.475–14:02:30.957 +0800**；5 项 UI 测试全部通过，0 失败，99.482 秒。`xcodebuild` 正常以 0 退出，`TEST EXECUTE SUCCEEDED`。
- 5 项分别为：Help 无结果及恢复、Memory 入口/内页搜索提示及最小点击高度、实际通知开关保存/重进/另一开关不变且无权限弹窗、四个设置内页中文深色、四个设置内页英文浅色。
- 中文 `我的记忆与素材` 和英文 `My memories & captures` 新短句硬断言均通过。
- 14:02:40 测试后再次查询安装路径为 `/Users/gordonhsing/Library/Developer/CoreSimulator/Devices/5533BC47-F129-4D4B-9187-8301DF2AEC4D/data/Containers/Bundle/Application/1E81BFBA-A5F1-4C04-B5B8-06DD1A4849C4/DiaryOneInternal.app`，随后核对三项文件哈希均与上表及测试前相同。容器标识因测试安装变化，但实际代码 dylib 未被旧包替换。
- 结果 bundle：`/private/tmp/Nexleap038Settings-UI-unified.xcresult`。完整本地日志 `/private/tmp/Nexleap038Settings-ui-unified.log`，持久副本见下方证据目录。
- 10 张截图均已逐张读取检查：隐私首项双语为新短句，导航标题没有换行，分组卡片、文本和开关没有相互覆盖；Memory 已使用正常的放大镜。截图不是全 App 或全部字号验收。
- **保留设计差异**：本批复用原生系统导航返回，当前仍显示 `Back` / `返回`，并非 Figma 的仅箭头；没有为了消字替换返回控件而未经验证地改变系统侧滑返回行为。此差异不可宣称像素级一致。Help 初始视口的末项需滚动查看，截图未把整页压缩到一屏。
- `git diff --check` 和两个本地化 strings 的 `plutil -lint` 均通过。

### 持久证据与截图

目录：[`docs/checkpoints/evidence/APP-ENG-118/settings/`](checkpoints/evidence/APP-ENG-118/settings/)。截图仅使用隔离预览数据，没有真实相册素材。

| 内容 | 文件 |
|---|---|
| Privacy EN / ZH | `privacy-en-light.png` / `privacy-zh-dark.png` |
| Notifications EN / ZH | `notifications-en-light.png` / `notifications-zh-dark.png` |
| 通知开关已开启 | `notifications-on-en-light.png` |
| Language EN / ZH | `language-en-light.png` / `language-zh-dark.png` |
| Help EN / ZH | `help-en-light.png` / `help-zh-dark.png` |
| Memory 搜索 | `memory-search-en-light.png` |
| 最终 UI 日志 | `settings-ui-unified.log` |
| 通知单元测试日志 | `notification-unit.log` |
| 导出原始附件索引 | `export-manifest.json`（原 UUID 文件名对应临时导出目录；上表为保存后的友好命名） |
| 开关整行 AX 失败证据 | `historical-toggle-row-ax.txt` |
| 旧包隐私截图 / 再次覆盖失败日志 | `historical-stale-privacy-en.png` / `historical-preinstall-overwritten.log` |

执行配方：

```sh
xcodebuild test-without-building -project DiaryOne.xcodeproj -scheme DiaryOne \
  -configuration Debug \
  -destination 'platform=iOS Simulator,id=5533BC47-F129-4D4B-9187-8301DF2AEC4D' \
  -derivedDataPath /private/tmp/Nexleap038LaunchDerived \
  -resultBundlePath /private/tmp/Nexleap038Settings-UI-unified.xcresult \
  -parallel-testing-enabled NO -collect-test-diagnostics never \
  -only-testing:DiaryOneUITests/APP118SettingsUITests \
  CODE_SIGNING_ALLOWED=NO 'OTHER_SWIFT_FLAGS=$(inherited) -DNEXLEAP_FRONTEND_REVIEW'
```

## 未覆盖边界

仅本批 16 Pro 英文浅色/中文深色基线及指定交互，不代表所有屏宽、全部动态字号、完整 VoiceOver 顺序、系统通知送达或实体手机通过。无真实素材导入、上传、云调用、相册扫描或数据删除。
