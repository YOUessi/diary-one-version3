# X02 算法服务前置并发容量闸门

日期：2026-11-13

最终前端与 BFF 路由均不改变。审计发现 X02 HTTP 服务使用 ThreadingHTTPServer，但昂贵 preview 请求缺少算法服务自身的并发上限；worker 限流无法防止错误部署、重复 worker 集群或其他授权调用方同时创建大量解析线程和模型请求。

算法服务现在拥有独立 `BoundedSemaphore` 执行槽，默认全服务同时执行 1 个 preview，可通过 `DIARY_ONE_X02_MAX_CONCURRENT_RUNS` 或 `--max-concurrent-runs` 配置为 1–64。授权、路由、Content-Type 与 Content-Length 预检通过后，服务在读取 multipart、创建临时目录或调用模型前非阻塞取槽；满载立即返回 429 `algorithm_busy`、`Retry-After: 1`。所有成功与异常出口都释放槽。健康响应新增 `maxConcurrentRuns`，不改变既有契约字段。

本批新增 3 个容量测试场景；算法服务定向回归 5 项通过，worker/算法合同受影响 BFF 回归 53 项通过。完整算法回归 1168 项通过、26 项因可选依赖或 Windows 符号链接权限按条件跳过、158 个 subtest 通过，0 失败。报告：`algorithm-server-capacity-targeted-20261113.xml`、`algorithm-server-capacity-full-20261113.xml`、`backend-algorithm-capacity-targeted-20261113.xml`。

本批没有修改最终前端、正式 UI 或算法输出决策逻辑。BFF 完整回归沿用本日 R25 的 586 项通过结果，本批只改算法服务边界。尚未完成真实模型并发、供应商限流、内存峰值、云端反向代理和多主机容量压测；这些不能写成已完成。
