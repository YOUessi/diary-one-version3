# Daily Recap multipart 前置渲染门禁

日期：2026-11-13

`POST /v1/share/daily-recap/render` 现在会在调用 `request.form()`、解析最多 60 个图片／原声文件、解码图片及创建临时工作目录之前取得 FFmpeg 渲染槽。槽位最多等待 5 秒；饱和时生产 BFF 与 Dev Lite 均返回稳定的 429 `recap_render_busy` 和 `Retry-After: 5`，不会读取、解码或落盘本次用户素材。

取得槽位后，multipart 解析、时间线验证、图片解码、原声提取、FFmpeg 渲染、复用原声及成品读取处于同一个槽位生命周期。正常完成、multipart 异常、输入校验失败、FFmpeg 失败及请求取消均释放槽位；不可取消的渲染／音频线程仍先安全排空，再允许清理临时目录并释放槽位。独立调用内部渲染帮助函数的原有串行合同继续保留。

验证结果：新增 4 个前置门禁测试，覆盖生产与 Dev Lite 的“饱和时不调用 multipart 解析器”和“解析失败释放槽位”。相关定向回归 58 项通过；完整 BFF 回归 506 项通过，0 失败。报告：`backend-recap-preparse-gate-targeted-20261113.xml`、`backend-recap-preparse-gate-full-20261113.xml`。

本批没有修改最终前端、正式 UI 或算法模型。门禁仍是单 API 进程边界；反向代理连接限额、多副本全局 FFmpeg 调度、生产压力、云端部署、Mac/Xcode、签名、TestFlight 和真机尚未验收。
