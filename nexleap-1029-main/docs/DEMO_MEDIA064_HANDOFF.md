# Demo 064 — 场景去重、旧内容优先与地点展示

日期：2026-10-30。起点：`78d22ec` / `nexleap-1029-media063b-20261030`。
目标：降低单章重复感，完成用户已提出的素材替换和时间轴信息调整。未更改真实算法、设备协议、购买流程或生产内容数量规则。

## 1. 本轮完整改动

| 位置 | 修改前的问题 | 本轮结果 |
|---|---|---|
| Life 内容次序 | 新素材占据最前面的日期 | Aug 16 保留 Citywalk、骑行、徒步；Aug 15 海钓；Aug 14 园艺；Aug 13 手工。每天仍按演示时间倒序呈现 |
| 海钓 Chapter | 卷线器近景重复，缺少环境与变化 | 换为出海环境、船灯、竿尖、水花、鱼的细节和入网过程；不再重复卷线器镜头 |
| 园艺 Chapter | 相似操作反复出现 | 分开呈现菜园全景、叶片照料、育苗、采摘、收获 |
| 手工 Chapter | 模型素材不符合后续方向 | 替换为桌面纸艺：折纸动作、桌边作品、花纸工具；新内容使用独立 ID `paper-craft` |
| 徒步 / Citywalk | Live 与 10 秒视频存在重叠取段 | 徒步第二 Live 改为另一段向前的林间路；Citywalk 第二 Live 改到手动视频结束后的区间 |
| Life 左栏 | Tag 覆盖在图片上；地点为泛称 | Tag 放在时间下面；具体地点前加小定位图标。正文 15/24 不变；Tag 12/18、地点 11/16 |
| 时间轴虚线 | 左栏文字换行后可能碰到虚线 | 以实际信息高度决定虚线起点；较大辅助字体使用已有纵向布局 |
| 本地资料兼容 | 移动日期可能改变补记引用；替换章可能清理旧记录 | 旧海钓/园艺保留原存储日期；旧模型补记与收藏留存，不转移给新手工章 |
| Figma | Demo 封面、标题与素材仍为旧内容 | 更新可编辑页面、素材填充、日期、地点、标签、日历记忆格和规范文字 |

用户允许 Demo 编造地点。本轮六个地点均为虚构：松岚山 / Pine Ridge、枫林环道 / Maple Loop、杉树街 / Cedar Street、蓝湾海域 / Bluewater Bay、柳庭小区 / Willow Court、柳枝工坊 / Willow Studio。它们不来自 GPS、EXIF 或用户定位。

## 2. 场景选择与精确取段

每章暂放 2 Live + 2 照片 + 1 个 10 秒视频，另有 2 秒 Hero。这仅是本轮 Demo 配置，不是产品最少/最多数量限制。

| Chapter / 来源 | Hero | 正文顺序：Live 1、照片 1、Live 2、照片 2、视频 |
|---|---|---|
| 海钓：[四季渔猎](https://www.bilibili.com/video/BV1yK9pY1EaN/) | 14.2–16.2 秒 | 38–41；23 秒帧；81–84；86 秒帧；70–80 |
| 园艺：[大侠的楼顶菜园](https://www.bilibili.com/video/BV1ALc5zYEpc/) | 118–120 秒 | 38–41；5 秒帧；164–167；151 秒帧；130–140 |
| 纸艺：[Yogendra Singh / Pexels](https://www.pexels.com/video/a-person-making-origami-6364305/) | 10–12 秒 | 1–4；0 秒左侧桌面；14–17；4 秒右侧花纸；20–30 |

海钓、园艺原片为竖幅，输出 720×1280。纸艺原片 1920×1080：动态素材截取 `x=750,y=120,w=540,h=960`，输出 540×960；两张照片分别截取左右桌面 `606×1078` 后缩到 540×960。没有将低分辨率内容放大并冒称高画质。

徒步第二 Live：Pexels 29142354 的 6–9 秒，使用已接受的上部向前取景。Citywalk 第二 Live：Pexels 28899417 的 12–15 秒。骑行本轮不改，正文三个动态区间原本互不重叠。

正文动态区间在同一来源内均不重叠；同章正文没有完全相同文件。Hero 可作为正文内容的简短预览，独立于正文去重。相似环境与持续动作仍然存在，不能把“时间区间不重叠”表述为“视觉零重复”。素材仍为外部参考，具体相机安装位置未核实，不能称为 Nexleap 硬件实拍。

海钓和园艺的 10 秒视频保留对应公开片源声音；纸艺源无音轨，明确 `hasAudio=false`，没有补造原声。Live/Hero 静音。来源、裁切、时间、哈希和许可证链接写在 manifest；此次没有购买素材或建立新的商业授权。

## 3. 代码与数据边界

- 单一内容源：`DiaryOneProductUI/Resources/NexleapDemoMedia1029.bundle/chapter-manifest.json`；Web `assets/catalog.js` 使用同一内容与哈希。
- 最终 manifest SHA256：`0b3ca3a13a34481a25d69a7d1e0b8cabfe38dde6680680b9bd6db0eb8213f16e`。
- 原生 `storageDay` 仅为 Demo 兼容适配字段。海钓显示 Aug 15、保留旧 Aug 19 引用；园艺显示 Aug 14、保留旧 Aug 18 引用。
- 演示存储 namespace 和 Web storage version 不变。旧 `model-making` 记录保留供回退；新 `paper-craft` 不继承旧补记或收藏。旧模型媒体从当前包移除，可从上一 Git 标签恢复。
- Aug 16 保留已有 30 秒 Recap；不为其余日期强行生成或复用这段视频。
- 不读取手机相册、不发起云端处理、不写真实内容档案；不在本轮安装真实 iPhone。
- `scripts/build_media_064.py` 记录本地来源和生成步骤，依赖未入库的原始参考视频及 `artifacts/media064/manifest-before.json`；原始 manifest 可从起点标签提取。代码库已包含可直接运行的最终衍生素材，复看/回滚不依赖重新下载片源。
- 补齐了旧 manifest 中 16 个缺失的 Figma 缩略图引用，仅新增缩略图文件，不重编码旧原视频。

## 4. Figma 同步与回看

文件：[Nexleap 1029](https://www.figma.com/design/wAN41az3LOhcp2Jb1peZqv)。Demo 页 `10034:2`。

| 内容 | 节点 |
|---|---|
| 原三章 Life EN light/dark、ZH light/dark | `10061:364 / 730 / 1096 / 1462` |
| 海钓 / 园艺 / 纸艺 Life | `10072:912 / 1079 / 1246` |
| 海钓 / 园艺 / 纸艺详情 | `10067:726 / 892 / 1058` |
| 首页规范 | `10003:24153` |

`docs/evidence-1029/FIGMA_064_*` 保存修改前属性、修改 ID、上传成功回执和修改后结构。15 个时间栏更新标签/地点；七个 Demo 首页的日历记忆日期更新为 13–16 日。原有 SF Pro、底栏、Account、Device 和未要求改动的页面不重做。

结构检查确认页面由 FRAME / INSTANCE / TEXT / VECTOR 等可编辑层组成；图片仅填入封面、正文素材或既有品牌标识，不用整屏截图代替设计。字体检查为 SF Pro。Figma 放的是素材预览帧；实际循环播放以 Web / 原生实现验收，不宣称 Figma 图片本身就是视频。

## 5. 验证记录

- `MEDIA064_INVENTORY.json`：36 个 Hero/正文媒体文件，校验哈希、尺寸、9:16、时长、完整解码、引用可读、同章动态取段不重叠。Recap 沿用原文件，另由原生测试校验。
- `MEDIA064_CONTACT.jpg`：六章逐项接触表，便于审查重复感与场景变化。
- `HOME064_LIVE_ACCEPTANCE.json`：20 项通过，覆盖旧三章优先、左栏标签/地点、循环、离屏暂停、日历暂停、减少动态、失败封面降级、旧补记/收藏与新章隔离。
- Web 整体既有流程复测 97 项通过：`artifacts/webdemo-qa064-rerun/result.json`。初次主题切换检查未通过，独立重现正常，完整重跑通过；不把第一次运行记录抹掉。最终补记兼容修改由上述20项专项复测覆盖。
- 原生媒体与日期：`artifacts/Native064Recovery.xcresult`，16 项 / 2 suites 通过。一次更新后的模拟器进程指向 Dead/temp 旧安装路径；重启模拟器后复测通过，没有为此改写产品路径逻辑。
- 原生首页到详情再返回：最终结果单独记录在 `NATIVE064_ACCEPTANCE.json`。
- 截图复核又发现详情曾显示旧存储日期 Aug 19，现改为读取显示日期 Aug 15；补记引用仍为旧身份。最终复测 `Native064DateUnit.xcresult` 16 项和 `Native064DateUI.xcresult` 1 项均通过，UI 明确断言 Aug 15 出现、Aug 19 不出现。最终收据和截图已替换为这次结果。
- 工程结构保护通过，`project.pbxproj` SHA256 仍为 `fb49828304491f1d3c1b01500593c731a1df017a4e681ca3f3fb97513e86dcce`。
- 离线 API 合同有限检查通过；未运行完整 JSON metaschema 验证，也没有真实后端/算法联调。

## 6. 交付与回滚

Web：[064 Demo](http://127.0.0.1:8280/WebDemo/index.html?skipSplash=1&revision=064-varied)。

本轮标签：`nexleap-1029-media064-20261030`。前版标签：`nexleap-1029-media063b-20261030`。回看建议独立 checkout/worktree；回退代码与素材不删除设备上的个人资料。Figma 修改前后回执与前版文件历史共同保留，不能用 Git 标签冒称完整 Figma 文件备份。
