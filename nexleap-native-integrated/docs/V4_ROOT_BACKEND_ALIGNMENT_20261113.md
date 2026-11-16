# 根目录 diary-one-version3--4 对齐回执

日期：2026-11-13

用户指定的根目录 `E:\AI耳机\diary-one-version3--4` 此前停留在 11 月 9 日，实际 R26 开发目录为 `E:\AI耳机\diary-one-version4.0\diary-one-version3--4`。同步前代码清单显示根目录缺少 182 个文件、58 个同路径文件内容落后、根目录独有代码文件 0。

本批先将根目录 934 个文件完整备份到 `_stage/diary-one-version3--4_pre_r26_sync_20261113`，随后只新增和覆盖，不删除根目录文件；`.env`、数据库文件、运行数据、缓存、依赖和私有目录均排除。同步实际新增或更新 898 个文件。

同步后对排除运行态内容的全部 1680 个源文件逐个计算 SHA-256：缺失 0、内容差异 0、目标独有 0。随后修正正式前端验证测试的工作区发现逻辑，使根目录后端和 version4.0 内后端均验证同一份 `nexleap-1029-main` 与 `nexleap-native-integrated`，不复制或修改前端。

根目录完整 BFF 回归 586 项通过，算法服务容量定向回归 5 项通过；最终前端 982/982 源文件、237/237 正式 UI 文件未变，`unexpected_changes` 为空，Xcode 工程未变。报告：`root-aligned-backend-full-20261113.xml`、`root-aligned-algorithm-targeted-20261113.xml`。

这证明两个后端/算法源码目录在本机源码范围一致，不等于云端部署、Mac/Xcode 编译、签名、真实模型、TestFlight 或真机验收已经完成。
