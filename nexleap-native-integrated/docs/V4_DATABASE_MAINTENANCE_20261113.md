# 生产 PostgreSQL 临时状态保留与维护

日期：2026-11-13

本批不增加或改变任何前端接口。代码审计确认生产表中的过期 bearer 会话、删除回执和历史日额度此前没有统一维护任务；OTP challenge 与全局资源租约也主要依赖对应业务请求顺带清理，长时间运行可能积累无效行。

生产 BFF 现在在完成 Schema 初始化后、对外服务前执行一次严格数据库维护，任何 SQL 或提交失败都会阻止不完整实例启动。启动成功后每 6 小时再执行一次；周期性失败只输出不含数据库细节的固定日志，并在下一周期重试。服务关停会取消并等待后台任务，不遗留悬挂协程。

单次维护使用一个事务清理：已到期 `AuthSession`、已到期 `AccountDeletionReceipt`、超过 32 天的 `DailyQuotaUsage`、所有活动时间均超过 24 小时的 `OtpChallenge`，以及已到期 `ServiceAdmissionLease`。不会删除 CloudJob、AccountScope、OTP 全局反滥用计数或仍在有效期内的状态。

本批新增 4 个测试场景，覆盖清理表边界、保留条件 SQL、事务提交与 Session 关闭、取消传播，以及 BFF lifespan 的启动/关停顺序。数据库维护、Schema、运行门禁与 worker 健康定向回归 33 项通过；完整 BFF 回归 582 项通过，0 失败。报告：`backend-database-maintenance-targeted-20261113.xml`、`backend-database-maintenance-full-20261113.xml`。

本批沿用 Schema 版本 7，没有新增表；没有修改最终前端、正式 UI 或算法模型。尚未完成真实 PostgreSQL 大表执行计划、锁等待、主从切换、长期运行观测、云端部署、Mac/Xcode、签名或真机验收；这些不能写成已完成。
