# APP116 — 1023 原生前端第一批验收与回退记录

日期：2026-10-23。结论：**第一批原生实现通过模拟器阶段验收；不是整套 1023 前端完成，不是真机／后端联调／商业发布验收。**

## 1. 输入与范围

- 正式工程：`/Users/gordonhsing/Projects/Nexleap/Diary-One-iOS`。
- 输入提交：`2c8561bab549723c877565288b0da610c4d820ef`；输入工作区干净。
- Figma：`Nexleap-1.1-1023` / `vPm5LsOkWxCNpeV93Qzyex`；冻结设计包 `UI-DEV-036_2026-10-23` 未修改。本轮仅读取 Figma，没有回写设计。
- 本批：语义浅深色、品牌资源、Device／本机设备设置、Account／本机偏好、Diary 固定页头及日历、内部版主动导入相册／文件及时间地点草案。
- 未包含：Chapter/Aha editorial 卡片完整迁移、正文播放调度、Memory 全部布局、真实分享导出、真实设备或云端连接。旧的内容展示模型与服务门禁未被放宽。
- Device 底部 `导入素材（测试）` 仅内部版注入；不把内部测试入口加入消费者版本。

## 2. 实际验收证据

目标：iPhone 16 Pro，UDID `5533BC47-F129-4D4B-9187-8301DF2AEC4D`，报告系统 iOS 18.3.1 / 22D8075。

| 检查 | 实际结果 | 边界 |
| --- | --- | --- |
| 单元测试 Unit6 | 435 项，0 失败、0 跳过 | 报告顶层计数；参数化扩展后的设备执行数 925，不重复计为 925 个独立测试 |
| UI 自动化 UI6 | 8 项，0 失败、0 跳过 | 下列指定流程，不是全 App 所有状态 |
| Debug | Internal 单元构建、Internal 安装至模拟器、消费者 UI 测试构建成功 | 未安装用户手机 |
| Release / DiaryOne | `generic/platform=iOS Simulator` 构建退出 0 | 不是签名真机包或 App Store 验收 |
| Release / DiaryOneInternal | 同上，退出 0 | 不等同后端接通 |
| 工程保护检查 | PASS | `project.pbxproj` 未改变 |
| 差异检查 | `git diff --check` PASS | 不等同视觉验收 |
| 截图读回 | 导入选择页、断开设备页、首页空态、中英深色外观弹层已实际查看 | 当前默认字号；小屏／大字另验 |

工程文件 SHA256：`1368c052d19bc3342b895368154975f7bfbbc6ff9e752f8dceadd49c2eb3933e`。

最终冻结源码由 Unit6、UI6 与随后两套 Release 构建顺序验证。此前 Unit4 为 432 项；独立审阅后移除修改／数字化时间兜底，Unit5 为 434 项；再补坐标系未知值契约回归，Unit6 为 435 项。各批次不是可累加的独立覆盖量。

持久证据：规划仓库 `04_App/design_handoffs/APP-ENG-116_2026-10-23/qa/` 保存最终 Unit6/UI6 原始测试摘要、先前 Unit4/UI5 历史摘要、选择的无用户素材界面截图和哈希清单；本工程忽略目录 `artifacts/APP116_2026-10-23/` 保存完整 Unit4/UI5/Unit6/UI6 结果。依照规划仓库资产规则，**文字、摘要、图片清单与哈希进入 Git；PNG 和完整结果二进制只在本机持久保存，不绕过忽略规则**。本轮未做异地备份，不把 Git 中的清单说成媒体本体已备份。首次运行目录 `/private/tmp/NexleapAPP116.R1q4KD/` 不是长期唯一依据。

## 3. 8 项 UI 流程

1. `APP116ImportUITests/testBottomDeviceImportOpensLocalOnlySourceChoices`：底部入口可达且不被 Tab 栏遮挡；相册／文件选项与本机说明；关闭返回。
2. `APP116ImportUITests/testSystemPickersCanOpenAndCancelWithoutImporting`：实际系统 Photos、Files 选择器打开与取消；取消不产生导入收据。没有选取用户素材。
3. `APP116AccountDisplayUITests/testAppearanceLanguagePersistAndDoNotChangeLocalProfile`：深色／中文保存，冷重启仍保留，资料原文不变，切回英文浅色；外观弹层阻断背景点击。
4. `Device1023UITests/testDisconnectedDeviceShowsRealSettingsAndNoFabricatedSync`：未连接实况、设置说明，不伪造连接、同步、容量／电量。
5. `Device1023UITests/testDeviceLocalNameCanCancelWithoutSaving`：设备本机名编辑取消，不保存草稿为正式名称。
6. `DiaryOneUITests/testFourRootTabsAndDisconnectedDeviceTruth`：四 Tab 与真实断开页。
7. `DiaryOneUITests/testDiarySearchEntersMemorySearch`：首页搜索进入既有本机搜索。
8. `DiaryOneUITests/testEmptyArchiveCalendarJumpDoesNotInventOrDuplicateContent`：日历展开、背景阻断、日期选择及返回；空档案不伪造内容。

## 4. 导入与元数据实际验证

- 本机 Files 导入、原字节复制及哈希去重、批次原子性、取消时序、失败不报成功、空／超量／目录／符号链接／远端 URL 拒绝、收据写入失败和旧来源兼容。
- 已存云端模式也不触发导入后自动生成；既有研究门禁仍拒绝新 `LOCAL_FILE_TEST` 来源。
- 合成 JPEG：拍摄时间、对应 UTC 偏移、经纬度方向、海平面下高度、缺失／非法元数据；没有读取真实用户相册来生成夹具。
- 合成 MOV：AVAssetWriter 生成真实文件，测试 QuickTime 字符串创建时间与地点解析、原件字节保持；另测时区／日期来源冲突。
- 草案编码：`nexleap.import-metadata.draft.v1`、`not_integrated`、真实来源、显式空值；导入时间不冒充拍摄时间，不暴露本地路径／相册内部 ID。
- 无时区照片可以保留原始当地墙上时间，但不能证明 UTC；无时区视频不猜原始墙上时间。相册调整时间不与不匹配文件偏移拼接。
- 位置只从交付文件读取，不使用 PHAsset GPS 回填用户可能移除的位置，不请求当前定位。
- 纬度／经度保留不变；现有位置记录未独立保留大地坐标基准，草案 `coordinate_system` 留 null，不一律断言 WGS84，不自动转坐标。已加入编码回归；正式地理使用前需核验原件／来源合同。

**不作以下推论：**测试通过不保证任意相册项目都带时间／地点；源文件没有或系统未交付时只能明确缺失。系统选择器打开取消不等于真机已选素材的元数据全链路验收。本机接收与处理能力不等于后端已接受契约。

## 5. 本轮发现的问题与修复原因

| 发现 | 处理 | 防再发 |
| --- | --- | --- |
| APP113 旧测试中宏展开编译不兼容 | 把 filter 闭包中间结果提取为局部变量，再做原 `isEmpty` 断言 | 不删除或弱化原断言 |
| 合成 JPEG 写入器把无效 GPS 规范化，导致夹具不再无效 | 明确读回纬度 91／非法日期；非法方向另用原始字典解析测试 | 验证夹具实际字节内容，生产校验不放宽 |
| 旧 EXIF 数字化／TIFF 修改时间兜底会污染拍摄排序 | 仅原始拍摄时间及其自身偏移作为文件证据；否则未知 | 两项真实 JPEG／字典回归；历史账本另行重新核验，不能追认 |
| 旧位置记录无独立坐标基准却可能统一标 WGS84 | 草案保留经纬度，坐标基准明确 null | 不猜测坐标转换；正式接入前补来源核验 |
| 外层 TabView safeAreaInset 未传递到底部内容，导入按钮与 Tab 栏重叠 | Root 改为真实内容区域 + 独立底栏布局 | UI 测试验证入口与底栏不相交 |
| 父视图辅助功能 ID 覆盖子控件定位 | 明确 children contain，稳定子控件 ID | 测试使用实际控件而非猜索引 |
| 消费者测试 scheme 不会重建另一个 bundle ID 的 Internal App | UI 测试前先明确构建并安装 Internal 到目标模拟器 | 新检查脚本固化顺序 |
| Form／外观弹层实际 AX 类型分别为 CollectionView／Alert | 依据新鲜测试层级修正选择器 | 不用错类型误判 UI 不存在 |
| 背景 UIKit 节点即便隐藏仍可被 XCTest 枚举 | 保留隐藏 AX 与禁止 hit testing；自动化验不可点击 | `.exists` 不作为 VoiceOver 焦点验收；人工 VoiceOver 待补 |
| List footer 多个同级说明只显示首项 | 说明显式 VStack | 最新截图确认三段均显示 |

早期 Unit / Unit2 与 UI1–UI4 的失败不能作为通过证据；最终结果为 Unit6 / UI6。一次早期测试已结束但系统诊断收集耗时，停止诊断等待后改用 `-collect-test-diagnostics never`，没有把中断运行记成全通过。

`scripts/check_app116_frontend.sh` 是上述已执行顺序的可复现配方，语法检查通过；该脚本文件本身尚未整段重跑，不声称多出一次独立验收。

## 6. 未完成项与下一批

1. 真机显式选取照片／视频：原始与用户调整时间、地点被移除、有限权限、无权限、iCloud-only、文件提供方、取消／磁盘不足／中断后恢复。
2. 全流程真实网络观测：本轮源码与离线测试证明新导入路径没有上传／生成调用，不替代用户真机网络抓包。
3. 小屏、大字、VoiceOver 焦点遍历、Reduce Motion 的实机体验；本轮默认 16 Pro 截图不代表这些已通过。
4. 1023 Chapter/Aha/Memory 及播放与分享的剩余迁移、所有旧深层页完整翻译、App 名称／启动页分发配置。当前没有声称全 App 双语完成。
5. 04/07/05 接口版本确认。排序、聚类、权重、生成和删除策略仍由相应责任方讨论；本批草案不得直接发送旧端点。

## 7. 保存与回退

- 保留输入提交与本批本地提交；不推 GitHub、不覆盖冻结设计、不安装用户手机、不向其他对话框自动发消息。
- **代码可回退不等于数据可以随便降级。** Files 导入引入来源枚举 `LOCAL_FILE_TEST`，旧二进制无法读新数据。回退界面必须保留 APP116 兼容的数据解码层。
- Files 提交前的兼容收据仅保存准确旧账本及哈希，不是素材全备份；不得用旧账本覆盖活跃账本。完整降级须另行经过保全当前素材的导出恢复验收。
- 主题／语言及本机 Memory Preferences 独立保存，未改既有头像昵称内容；不删除旧设置、素材或档案来实现回退。
- 本轮测试只有合成素材；没有在用户手机中创建这一新来源的数据。
