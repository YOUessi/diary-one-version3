# 063 · 四天 Demo 素材与首页 Live 交接

**063B 更正：** 用户指出五六个词的短句过短；现在以原完整描述为参照，英文由32–47词缩至16–22词，中文由50–68字缩至27–36字，保留场景与感受。详见 `COPY063B_REVISION.json`。Live和详情原文不变；063检查点继续保留。

日期：2026-10-30。修改前代码：`d5fecc8`，分支 `codex/nexleap-1029`。
本文件补充、取代先前交接中“仅三个主题、四天未应用、首页静态”的当前状态描述；旧记录保留为历史。

## 1. 本批结果及授权范围

- 必需的船上海钓、园艺、桌面拼装模型已补齐；继续使用原有徒步、骑行、热闹 Citywalk。共六个 Chapter、四个展示日。
- 网页与 iOS 共用同一 bundle 清单和实际媒体文件。Figma 增加可编辑的三组详情、三组首页；原有三组及中英文、明暗主题示例保留。
- 用户最新决定：**首页 Chapter 主图改为 Live 自循环；首页 Demo 介绍缩短约一半**。复用现有两秒静音 Hero，保持卡片裁切、标题、标签、点击入口；详情保留完整故事。
- 用户之前允许竖裁至最低 540p。本批海钓 540×960，园艺/拼装 720×1280；原三组 1080×1920。没有通过放大冒充源分辨率。
- 未改硬件、账号服务、算法生成、支付、真实上传；未安装实体 iPhone。滑板与足球仍未包含，遛狗已依用户决定省略。

## 2. 四天编排

| 展示日 | 时间/地点（示意） | Chapter | 正文素材 |
|---|---|---|---|
| Aug 19 | 10:40 / Open sea | 海钓：A tug from the blue | 2 Live + 2 照片 + 1 十秒视频 |
| Aug 18 | 09:15 / Rooftop garden | 园艺：A handful of the season | 同上 |
| Aug 17 | 20:30 / At my desk | 模型：One piece at a time | 同上 |
| Aug 16 | 原时间及地点 | 徒步、骑行、Citywalk | 每个同上 |

Hero 单独两秒，不计入正文五个素材。上述数量只是 Demo 夹具，不是产品上下限；实际产品仍按接口返回的序列呈现。日期、时间、地点、标题和双语文字均为人工展示编排，不是素材 EXIF、真实 GPS、算法结果或用户活动统计。

旧三个 Chapter 的 ID、日期、revision namespace `demo1029-pov-061-v1` 保持不变，网页存储 key 也保持不变，因此此次素材扩充不清除原演示补记、收藏、资料或真实档案。仅 Aug 16 保留原 30 秒预制静音 Recap；不为新增日期强行拼出 Recap。

## 3. 新增素材来源与加工

来源均为公开参考片段，用于用户指定的内部展示。具体相机佩戴/安装方式未经证实，不宣称是 Nexleap One 实拍。没有购买素材，没有拿第三人称成品展示替代第一视角动作素材。原发布音轨可能含配乐/人声，不应解释为原始环境录音；来源水印和字幕未做擦除。

| 主题 | 来源 / 作者 | 源画幅 → 成品画幅 | 选用内容 |
|---|---|---|---|
| 海钓 | [外海暗排钓黄鸡](https://www.bilibili.com/video/BV1xA411F7Jt/) / 浩瀚创新-张超Albert | 1920×1080 → 裁606×1078 → 540×960 | 船上戴手套握竿、收线及手持鱼获；不是海边徒手抓鱼 |
| 园艺 | [摘菜捡鸡蛋，小鸡出壳了！](https://www.bilibili.com/video/BV1ALc5zYEpc/) / 大侠的楼顶菜园 | 1080×1920 → 720×1280 | 面向植物伸手采草莓、手中果实与篮子；排除第三人称种菜/鸡群段落 |
| 模型 | [第一视角拼装白雪姬](https://www.bilibili.com/video/BV1Jc6BBBEgQ/) / 年糕拼拼拼 | 1080×1920 → 720×1280 | 从视野下方伸手对齐、按合零件，以及手持完成部件 |

精确源时间（秒）：

| 主题 | Hero | Live 1 | Photo 1 | Live 2 | Photo 2 | 手动视频 |
|---|---|---|---|---|---|---|
| 海钓 | 350–352 | 60–63 | 100 | 350–353 | 460 | 60–70 |
| 园艺 | 130–132 | 130–133 | 134 | 147–150 | 184 | 139–149 |
| 模型 | 34–36 | 34–37 | 42 | 92–95 | 288 | 90–100 |

海钓 y=0，Hero/视频裁 x=1100，照片裁 x=450，裁窗606×1078；其余两组保留全竖幅。海钓第二张鱼获照片保留鱼头/眼睛及持鱼手，鱼身没有全部进入竖裁画面。未虚构鱼种、重量或精确海域。各输出文件 SHA256、大小、分辨率、源文件哈希、裁窗、音轨和出处在 [清单快照](evidence-1029/MEDIA063_INVENTORY.json) 及 bundle manifest 中。

全包约148.8 MiB、80个文件；只提交短片、照片、海报和清单。完整源长片保存在本地忽略目录 `artifacts/source-research-063/`，不推送；私人 Folder 1 资料没有加入本仓库。

## 4. 首页播放与文字规则

1. 首页与详情复用 `hero.src` 两秒静音循环，不增加生成任务或正文素材数量。首页保持现有3:4展示裁切，源文件仍为9:16。
2. 视野内至少过半可见时参与播放选择，同一页面选一个最可见的自动片段；离屏暂停。固定日期头部遮住的部分不算网页可见区域。
3. 打开日历/Recap等遮罩、进入其他页面、应用/标签页转后台时停止；回到可见页面可恢复。系统减少动态效果时暂停自动循环、保留画面。用户明确播放的正文视频仍按原策略处理。
4. 首页卡片点击依然进入 Chapter，没有新播放按钮，也没有额外放大层。预览资源缺失时保留海报，进入详情入口可用。首页不启用原声。
5. 首页采用独立 `teaser` / `previewText`，详情使用完整 `summary` / `narrative`。不通过截断详情文字来缩短首页。

| 主题 | 首页英文 | 首页中文 |
|---|---|---|
| hiking | The trail winds through trees and opens toward distant hills. A wooden bridge and shifting light make it worth slowing down. | 小路穿过树林，远山慢慢展开。木桥与树影，让人想多停留一会儿。 |
| cycling | Sunlight crosses the road as it bends through autumn trees. With no hurry to arrive, the ride becomes its own small pleasure. | 树影落在前方，转弯又是一片秋色。没有急着抵达的地方，只想再多骑一程。 |
| citywalk | Cafés, old façades and passing faces fill the street. Taking the long way leaves more to remember. | 人流、咖啡桌和老建筑，让街头始终热闹。不必找景点，路过的细节就值得留下。 |
| sea-fishing | The rod bends and the quiet wait turns into a catch. A small thrill to bring back from the water. | 竿尖一弯，等待变成专注。收线，把鱼带上船，这趟出海便有了小小的惊喜。 |
| gardening | Ripe strawberries fill a palm, then a basket. A little care comes back as something sweet. | 从绿叶间摘下红草莓，攒成一篮。平日的照料，换回一点甜。 |
| model-making | Align, press, turn, and check. Small parts take shape between both hands, making a quiet hour feel well spent. | 对齐、按下，小零件慢慢有了轮廓。桌前安静的时间，被花在了喜欢的事上。 |

字数为本次 Demo 编辑选择，不构成服务端强制字数限制。短句旨在保留画面信息和一点情绪，不增加未经素材支持的具体事实。

## 5. 前后端边界

- `Chapter.hero` 已有 `hero_loop` 角色，服务继续提供可播放资源、封面、时长、尺寸与资源状态。首页和详情共用，不要求额外输出。
- 接口草案增加**可选** `Chapter.previewText`（允许null）映射到 `ChapterSummaryVM.previewText`。完整 `narrative` 独立。没有新字段的旧结果仍可解析并回退既有文案。真实接口尚未接入，不能将本次本地素材测试当成云端播放验收。
- 素材下载、缓存、鉴权过期、低电量/流量策略需要真实适配器联调；不在这批演示中虚构成功回执。无新后台上传行为。
- [接口交接](BACKEND_ALGORITHM_HANDOFF_1029.md) 与 [JSON草案](API_CONTRACT_1029.json) 已同步。本地轻量校验通过；完整JSON Schema metaschema校验没有运行，见收据限制说明。

## 6. Figma 对应及回滚

文件：`wAN41az3LOhcp2Jb1peZqv`，页 `10034:2`（07 · Chapter demo materials）。

| 主题 | 可编辑详情 | 可编辑首页 |
|---|---|---|
| 海钓 | 10067:726 | 10072:912 |
| 园艺 | 10067:892 | 10072:1079 |
| 拼装 | 10067:1058 | 10072:1246 |

新增页面复用原详情/首页结构，替换实际海报、标题、日期、标签、文字和五个素材。首页卡片连接对应详情；日历高亮为各自展示日。原四个中英/明暗首页示例的三组短句同步缩短。标准页 `10003:24153` 已从“静态主图”修改为当前循环规范，材料说明 `10034:4` 同步。

Figma 当前展示可编辑海报和播放规范，**没有把视频上传成 Figma 内置可播放资源**。循环播放以网页及原生实现为验收对象。新增节点、图片上传、文字修改前后值分别见 `FIGMA_063_*` 收据；不把静态截图当成播放证明。

回滚代码：从 `d5fecc8` 新建回退分支，或对本批提交执行常规 revert；不重置/清空当前工作、不卸载手机。回滚图稿：移除上述六个新增顶层 frame；按 `FIGMA_063_LIVE_COPY_RECEIPT.json` 的 before 字段恢复标准说明、旧首页短句和日历边框。早先三章图稿和全部其它模块保持。

## 7. 验收记录与实际边界

063B 文案更正追加：12项首页/段落检查通过（`HOME063B_COPY_ACCEPTANCE.json`），原生素材读取测试通过（`NATIVE063B_COPY_ACCEPTANCE.json`）。Web 中英文与 Figma 段落截图已检查，原播放行为未改。下列063记录保留对应原检查点。

- 网页完整交互：97项通过，`WEB063_LIVE_ACCEPTANCE.json`。包括六组素材、四日历日期、播放、编辑、分享下载、设置、双语/主题/屏宽、首次使用/退出，未发外部请求。
- 首页补充：11项通过，`HOME063_LIVE_ACCEPTANCE.json`。实际视频时间回绕证明循环；滚动切换、静音、弹层暂停、减少动态效果、详情全文和断片降级可点击。
- iOS：16项素材/日期测试通过，`NATIVE063_LIVE_ACCEPTANCE.json`；1项模拟器UI点击测试通过，`NATIVE063_LIVE_UI_ACCEPTANCE.json`，验证首页播放状态→进入详情→返回，保留截图。不是实体手机或线上服务验收。
- 三组新增十秒片段均实际播放并读出正确画幅/时长，`MEDIA063_PLAYBACK.json`；不是用照片冒充视频。
- Figma 首页与详情截图已人工检查；工程目录保护检查通过，pbxproj哈希未变。
- 下一次手机安装仍由用户发起。本批没有更换手机二进制或清除本地资料。

版本归档标签：`nexleap-1029-media063b-20261030`（文案更正）；前一版 `nexleap-1029-media063-20261030` 保留（发布回执记录实际提交及远端核验）。
