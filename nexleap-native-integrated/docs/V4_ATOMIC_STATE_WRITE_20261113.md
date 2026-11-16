# 多进程本地状态原子写入

日期：2026-11-13

Dev Lite 与单节点辅助状态原先使用固定的 `sessions.tmp`、`quota.tmp` 等文件执行替换。即使外围存在文件锁，Windows 扫描器、索引器或异常进程仍可能让共享临时文件在原子替换时出现短暂 `PermissionError`；本轮测试曾实际捕获一次 `sessions.tmp -> sessions.json` 的 `WinError 5`。

会话、账号作用域、OTP、每日额度、删除回执、任务元数据和 revision 索引现在统一使用同目录、进程唯一的临时文件。写入后执行 flush 与 `fsync`，再通过 `os.replace` 原子发布；Windows 短暂占用时仅对替换执行最多 6 次有限退避，终态成功或失败都会清理本进程的临时文件，不会复用或删除其他写入者的 staging 文件。原有跨进程状态锁和事务内重新加载继续保留。

验证结果：新增 2 个原子写入场景，覆盖暂时权限错误重试和终态失败清理；三进程共同写入 30 个会话与额度计数的压力测试连续 5/5 轮通过。相关定向回归 102 项通过；完整 BFF 回归 515 项通过，0 失败。报告：`backend-atomic-state-write-targeted-20261113.xml`、`backend-atomic-state-write-full-20261113.xml`。

本批没有修改最终前端、正式 UI 或算法模型。该机制用于 Dev Lite／单节点本地文件状态，不替代生产 PostgreSQL、Redis 或分布式事务；真实 Windows 杀进程恢复、云端部署、Mac/Xcode、签名、TestFlight 和真机尚未验收。
