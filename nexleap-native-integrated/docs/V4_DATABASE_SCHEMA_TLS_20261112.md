# 数据库 TLS 与显式 Schema 迁移

日期：2026-11-12

生产 BFF 与 worker 现在共享 `DATABASE_TLS_REQUIRED`。生产模式必须启用数据库 TLS；asyncpg 使用 TLS，psycopg 使用 `sslmode=require`，不再由代码无条件关闭加密。

数据库初始化保留新库建表，并为旧卷执行可重复的显式迁移：补齐 `owner_email` 和 `input_fingerprint`、账户查询索引、`day_revision_id` 唯一索引、删除回执过期索引及 schema 版本记录。日期任务唯一约束同时写入 ORM 新库定义，防止多副本或异常重试绕过应用层锁产生重复任务。

验证结果：定向回归 18 项通过；完整 BFF 回归 427 项通过，0 失败，0 警告。JUnit：`backend-schema-tls-full-20261112.xml`。

本批未连接真实 PostgreSQL 执行迁移，部署前仍须备份数据库，并在预发布副本核对是否存在历史重复 `day_revision_id`；若存在，唯一索引会安全失败而不是静默保留歧义数据。
