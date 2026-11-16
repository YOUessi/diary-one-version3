# 拼图与插画 multipart 前置图像门禁

日期：2026-11-13

`POST /v1/share/collage/render` 与 `POST /v1/share/illustrated/render` 现在都会在调用 `request.form()`、解析上传图片或创建临时文件之前取得共享图像处理槽。单进程最多并发 2 路、队列最多等待 5 秒；饱和时返回稳定的 429 `share_compose_busy` 和 `Retry-After: 5`，不会读取、解码或落盘本次图片。

槽位覆盖 multipart 解析、字段与 JPEG 校验、Pillow 拼图／预处理、插画供应商调用、成品校验及临时输出写盘的完整请求生命周期。正常完成、multipart 异常、校验失败、供应商失败、写盘失败和请求取消均释放槽位；不可取消的 Pillow 线程仍安全排空后才释放。Dev Lite 两个公开路由继续直接复用生产实现。

验证结果：新增 4 个 endpoint 前置门禁场景，覆盖拼图与插画的“饱和时不调用 multipart 解析器”和“解析失败释放槽位”。相关定向回归 40 项通过；完整 BFF 回归 510 项通过，0 失败。报告：`backend-share-preparse-gate-targeted-20261113.xml`、`backend-share-preparse-gate-full-20261113.xml`。

本批没有修改最终前端、正式 UI 或算法模型。门禁仍是单 API 进程边界；多副本全局图像队列、真实付费插画、生产压力、云端部署、Mac/Xcode、签名、TestFlight 和真机尚未验收。
