# Nexleap-1029 最终实现 / 契约复核

复核日期：2026-10-29。范围：当前未提交原生实现与后端交接文档的静态对照、离线 JSON 契约检查。本记录不运行 Xcode、模拟器、网络接口或设备操作；真实构建/UI/安装结果由主任务独立归档。

## 1. 已核对的实现边界

| 核对点 | 当前实现证据 | 结论与限制 |
| --- | --- | --- |
| Lifestyle 示例与真实资料分开 | `Screens/MemoryHomeView.swift` 的 `if let demoLibrary`；演示分支调用 `DemoMemoryCollection`，真实分支使用注入的 `lifestyleSeries` | 示例未从真实 repository 读取或写入，不是算法推断。 |
| 示例图鉴明示 | `Screens/LifestyleAtlasViews.swift` 的 `DemoLifestyleFixtures` 设置 `isIllustrative=true`；range 为 Sample、指标为 sample outings / sample places；详情显示 “These illustrative statistics are not inferred from the demo clips.” | 6/7/8 次、3 个地点与六月—八月都是编写的设计样例，只用于页面说明，不是实际统计、形成门槛或健康数据。 |
| 真实 Lifestyle 不靠标签现场生成 | `Models/LifestyleSeriesVM.swift`；真实列表只接入具有可追溯引用的条目 | `hasTraceableEvidence` 是前端结构门槛，不证明跨日生活方式真实成立。次数/去重/形成/合并/撤回仍由算法与服务定义，不能将当前检查当算法验收。 |
| 顺序与数量 | `Components/DemoEditorialTimeline.swift` 保持 Chapter 原数组次序，`ForEach(chapters)`；`Screens/DemoMemoryDetailView.swift` 使用 `ForEach(detail.media)` | 未在这两条呈现链上发现按演示“五段”截断或凑数。Hero 独立，Aha 暂缓被过滤。此项是静态代码核对，不是任意长列表的滚动/性能证明。 |
| 选日失败恢复 | `Models/DiaryPresentationStore.swift` 使用 `selectionGeneration`；失败回到 `focusedDay?.id ?? todayID`；旧请求不能改变新选择或清掉新 loading | 补上从今天连点两天且最后失败时，不应恢复为 nil 的第7项用例。本次已回读Final2日志，7项均有passed记录；审计未重新运行，证据限于该二进制。 |
| 媒体统一页面与解耦 | `Screens/MemoryDetailView.swift` 从注入的 repository 取详情，交给同一正文布局；演示媒体与用户记录由不同身份及存储域隔离 | 当前本地模型不是网络 Codable 合同。ms/s、byte/GB、manual_video/video、scope 与独立 namespace 仍需显式适配。 |
| 本批手机构建入口 | `scripts/build_frontend_review_1029.sh` 默认1029.1，携带 `NEXLEAP_FRONTEND_REVIEW` | README 已更新到专用脚本；构建成功与签名/安装成功必须分别留收据。 |

## 2. 可重复的契约验证

执行命令（不安装依赖）：

```sh
python3 scripts/validate_api_contract_1029.py --output /absolute/path/to/new-contract-report.json
```

本次使用预装 runtime 的 Python **3.12.14**。其环境没有 `jsonschema`、`referencing` 或 `fastjsonschema`；因此运行的是 **LIMITED 零依赖关键字检查**。脚本保留未来已有 `jsonschema` 时自动调用 `Draft202012Validator.check_schema`、验证示例及 FormatChecker 的路径，当前没有执行完整元模式校验。

当前结果保存在 [CONTRACT_VALIDATION_1029.json](CONTRACT_VALIDATION_1029.json)，包含 schema 与场景文件 SHA256、执行时间、验证模式及逐项结果：

- 49 个定义、107 处本地引用可解析。
- 7 个原有正例接受。
- 3 个新增前端数量/顺序场景接受。
- 6 个负例拒绝：空补记、纯空白补记、删除带正文、删除缺版本、无效民用日期、未知 Wire 字段。
- `DayTimeline.chapters` 与 `Chapter.materials` 没有 `minItems/maxItems`。

有限检查覆盖当前 schema 使用的类型、required、额外字段、引用、组合条件、enum/const、字符串长度/模式、数值范围和基本格式。它会拒绝不认识的新验证关键字，避免新规则被静默忽略。URI 检查只验证基本绝对 URI 结构；日期时间检查不替代全部 RFC 边界。`x-invariants`、身份授权、设备 ACK、真实素材时长与跨字段语义必须在适配器及联调中另外验证。

## 3. 数量与顺序场景

夹具：[contract-fixtures-1029/order-and-counts.json](contract-fixtures-1029/order-and-counts.json)。全部是合成文本/空资源，不包含私人素材、真实活动记录或网络请求。

| 场景 | 输入 | 期望 |
| --- | --- | --- |
| 六章且每章不同素材数 | Chapter ID 次序为 `6,1,10,2,9,3`；对应正文数量 `7,1,0,2,9,6` | schema 全部接受；给定数组顺序保持，不能按 ID 的字典序重排、只取前五或凑足五段。 |
| 单章超过演示素材数 | 一章、七段正文，Hero 单独为空 | 接受；五段是媒体包组织方案，不是产品上限。 |
| 明确无内容 | `summaryState=no_content`、空 Chapter 数组 | 接受；不制造占位 Chapter 或编写虚假日记。 |

夹具中的空素材表达允许缺少可展示资源，**不是**要求算法形成空篇章。schema 接受及序列化保序不等于原生网络适配器已经实现；正式联调必须用同样的非字典序 ID、大于五的数组和分页快照验证最后一项可访问、来源返回正常、顺序没有漂移。

## 4. 本次追加的原生回归用例

`DiaryOneTests/Nexleap1029DiarySelectionTests.swift` 共7项，受控异步响应决定完成次序，不依赖 sleep：

1. 选日失败后保留原可读内容与滚动位置。
2. 重试时清除失败状态，成功后选择恢复的内容。
3. 旧成功响应迟到不能替换新选择。
4. 旧失败不能取消新请求的 loading。
5. 最新请求失败恢复最后可读日，而非另一尚未成功的请求。
6. 回到今天后，未完成旧日请求不能夺回选择。
7. 从今天连续选日且最后失败，恢复今天而非 nil；旧成功迟到仍被忽略。

本子任务先执行 `swiftc -parse`；随后只读回读主任务Final2日志，确认7项均有passed记录。审计没有运行Xcode测试，也不把语法检查当运行证据。

## 5. 仍需真实服务接入的部分

- account scope 必须贯穿 profile/notes/stars/search/jobs/media cache；当前四元组 `MemoryReference` 不能单独承担账号隔离。
- 真实来源、元数据空值、远程资源与有声轨都需服务/媒体适配器提供；相册导入不是 manual capture，也不是上传授权。
- Lifestyle 的形成和统计来源、Recap 资格、日界线/晚到素材规则没有在前端用示例冻结。
- Left Dial 的配置保存需真实设备 ACK；云存储购买需已验证权益；固件升级需真实进度与失败恢复。当前演示交互不能当已接通。
- 当前 Lifestyle 示例每项只有两个指标。未来服务返回更多指标时应保持可读布局；不得通过删掉有效指标来适配这组样例。
- 完整 Draft2020 元模式、真实接口、原生长列表/分页、真机及生产状态仍各需单独验收。


## 6. Final2 回读更新（不替代最终验收）

[READBACK](evidence-contract-review-1029/final2/READBACK.json) 保存原始摘要来源、复制文件SHA256、版本/设备、9条UI名称、7条选日passed行、警告及证据边界。79/79单元与9/9UI在iPhone16Pro/iOS18.3.1模拟器通过；运行摘要警告0，构建日志有AppIntents工具警告，二者不可混淆。

当前未确认定义清单仍有效：真实服务未接、设备与购买无真实ACK/权益、照片水印fallback false为本机暂定、真实有声音轨与系统导出未在这9条UI中跑完。Hero状态栏、Captured poster及透明水印的Final2后收尾，不自动继承旧截图/二进制的通过结论。具体Gate状态见 [DESIGN_TRACEABILITY_1029](DESIGN_TRACEABILITY_1029.md)。
